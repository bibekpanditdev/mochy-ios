import AVFoundation
import Foundation
import UniformTypeIdentifiers

/// Fetches YouTube (`googlevideo.com`) streams in 1 MB byte-range chunks with automatic per-chunk retry
/// and feeds them to `AVPlayer` as one continuous stream.
/// Ported from `ChunkedStreamDataSource.kt` + `StreamRangeReader.kt` in `realidkroo/Mochy-Music`
/// and `IosPlaybackCapture` in `NatuneGroup-Mochy`.
final class ChunkedAudioLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "mochy-chunked"
    static let chunkSize: Int64 = 1024 * 1024 // 1 MiB per range request, matching upstream Mochy CHUNK_LENGTH
    private static let maxCachedChunks = 8    // 8 MiB bounded LRU cache per active deck
    private static let maxChunkAttempts = 3

    private let sourceURL: URL
    private let headers: [String: String]
    private let contentType: String
    private let loaderQueue = DispatchQueue(label: "dev.mochyios.chunked-audio", qos: .userInitiated)
    private let session: URLSession

    private let stateLock = NSLock()
    private var totalLength: Int64?
    private var chunkCache: [Int64: Data] = [:]
    private var chunkOrder: [Int64] = []
    private var inFlightChunks: [Int64: Task<Data, Error>] = [:]
    private var activeRequests: [ObjectIdentifier: Task<Void, Never>] = [:]
    private var cancelled = false

    init(url: URL, headers: [String: String] = [:], contentLength: Int64? = nil, mimeType: String? = nil) {
        self.sourceURL = url
        self.headers = headers
        self.totalLength = Self.parseClen(from: url) ?? contentLength.flatMap { $0 > 0 ? $0 : nil }
        if let mimeType, mimeType.localizedCaseInsensitiveContains("mpeg") {
            self.contentType = UTType.mp3.identifier
        } else {
            self.contentType = UTType.mpeg4Audio.identifier
        }
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 60
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg)
        super.init()
    }

    /// Creates an `AVURLAsset` wired through this chunked loader. Caller must retain this loader for the item's lifetime.
    func makeAsset() -> AVURLAsset {
        let proxyURL = URL(string: "\(Self.scheme)://stream/\(UUID().uuidString).m4a")!
        let asset = AVURLAsset(url: proxyURL)
        asset.resourceLoader.setDelegate(self, queue: loaderQueue)
        return asset
    }

    func cancel() {
        let (reqTasks, chunkTasks): ([Task<Void, Never>], [Task<Data, Error>]) = stateLock.withLock {
            cancelled = true
            let r = Array(activeRequests.values)
            activeRequests.removeAll()
            let c = Array(inFlightChunks.values)
            inFlightChunks.removeAll()
            chunkCache.removeAll()
            chunkOrder.removeAll()
            return (r, c)
        }

        reqTasks.forEach { $0.cancel() }
        chunkTasks.forEach { $0.cancel() }
        session.invalidateAndCancel()
    }

    // MARK: AVAssetResourceLoaderDelegate

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        let key = ObjectIdentifier(loadingRequest)
        let task = Task { [weak self] in
            guard let self else { return }
            await self.handle(loadingRequest)
            self.stateLock.withLock {
                _ = self.activeRequests.removeValue(forKey: key)
            }
        }
        let accepted = stateLock.withLock { () -> Bool in
            if cancelled { return false }
            activeRequests[key] = task
            return true
        }
        if !accepted {
            task.cancel()
            return false
        }
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        let key = ObjectIdentifier(loadingRequest)
        let task = stateLock.withLock { activeRequests.removeValue(forKey: key) }
        task?.cancel()
    }

    // MARK: Request fulfillment

    private func handle(_ request: AVAssetResourceLoadingRequest) async {
        do {
            let total = try await resolveTotalLength()
            guard !Task.isCancelled, !isCancelled else { return }

            if let info = request.contentInformationRequest {
                info.contentType = contentType
                info.isByteRangeAccessSupported = true
                info.contentLength = total
            }

            guard let dataReq = request.dataRequest else {
                loaderQueue.async {
                    if !request.isFinished, !request.isCancelled { request.finishLoading() }
                }
                return
            }

            var currentOffset = dataReq.currentOffset
            let endOffset: Int64
            if dataReq.requestsAllDataToEndOfResource {
                endOffset = total
            } else {
                endOffset = min(dataReq.requestedOffset + Int64(dataReq.requestedLength), total)
            }

            while currentOffset < endOffset {
                guard !Task.isCancelled, !isCancelled, !request.isCancelled else { return }
                let chunkStart = (currentOffset / Self.chunkSize) * Self.chunkSize
                let chunk = try await fetchChunk(at: chunkStart, total: total)
                guard !Task.isCancelled, !isCancelled, !request.isCancelled else { return }

                let localStart = Int(currentOffset - chunkStart)
                guard localStart >= 0, localStart < chunk.count else {
                    throw URLError(.cannotDecodeRawData)
                }
                let wanted = Int(min(endOffset - currentOffset, Int64(chunk.count - localStart)))
                guard wanted > 0 else { break }

                let slice = chunk.subdata(in: localStart..<(localStart + wanted))
                currentOffset += Int64(slice.count)
                loaderQueue.sync {
                    if !request.isCancelled && !request.isFinished {
                        dataReq.respond(with: slice)
                    }
                }
            }

            loaderQueue.async {
                if !request.isFinished && !request.isCancelled {
                    request.finishLoading()
                }
            }
        } catch {
            guard !Task.isCancelled, !isCancelled else { return }
            loaderQueue.async {
                if !request.isFinished && !request.isCancelled {
                    request.finishLoading(with: error)
                }
            }
        }
    }

    private var isCancelled: Bool {
        stateLock.withLock { cancelled }
    }

    private func resolveTotalLength() async throws -> Int64 {
        if let known = stateLock.withLock({ totalLength }), known > 0 {
            return known
        }

        // Fetch first chunk (0...chunkSize-1) which both primes cache and returns Content-Range total.
        let (firstData, total) = try await downloadRange(start: 0, end: Self.chunkSize - 1, expectedLength: nil)
        guard let total, total > 0 else { throw URLError(.badServerResponse) }
        let expectedFirst = Int(min(Self.chunkSize, total))
        stateLock.withLock {
            totalLength = total
            if !cancelled && firstData.count == expectedFirst {
                chunkCache[0] = firstData
                if !chunkOrder.contains(0) { chunkOrder.append(0) }
            }
        }
        return total
    }

    private func fetchChunk(at start: Int64, total: Int64) async throws -> Data {
        enum Lookup { case cached(Data), existing(Task<Data, Error>), created(Task<Data, Error>) }
        let end = min(start + Self.chunkSize - 1, total - 1)
        let expected = Int(end - start + 1)

        let outcome: Lookup = stateLock.withLock {
            if let cached = chunkCache[start] {
                if let idx = chunkOrder.firstIndex(of: start) { chunkOrder.remove(at: idx) }
                chunkOrder.append(start)
                return .cached(cached)
            }
            if let existing = inFlightChunks[start] {
                return .existing(existing)
            }
            let task = Task<Data, Error> { [weak self] in
                guard let self else { throw CancellationError() }
                var lastError: Error = URLError(.cannotLoadFromNetwork)
                for attempt in 0..<Self.maxChunkAttempts {
                    guard !Task.isCancelled else { throw CancellationError() }
                    do {
                        let (data, _) = try await self.downloadRange(start: start, end: end, expectedLength: expected)
                        return data
                    } catch let urlErr as URLError where urlErr.code == .noPermissionsToReadFile || urlErr.code == .fileDoesNotExist {
                        // HTTP 403 / 404 / 410 won't succeed on immediate retry; hand straight back to StreamSource fallback.
                        throw urlErr
                    } catch {
                        lastError = error
                        if attempt < Self.maxChunkAttempts - 1 {
                            try? await Task.sleep(for: .milliseconds(250 * (attempt + 1)))
                        }
                    }
                }
                throw lastError
            }
            inFlightChunks[start] = task
            return .created(task)
        }

        switch outcome {
        case .cached(let data):
            return data
        case .existing(let task):
            return try await task.value
        case .created(let task):
            do {
                let data = try await task.value
                stateLock.withLock {
                    inFlightChunks.removeValue(forKey: start)
                    if !cancelled {
                        chunkCache[start] = data
                        if let idx = chunkOrder.firstIndex(of: start) { chunkOrder.remove(at: idx) }
                        chunkOrder.append(start)
                        while chunkOrder.count > Self.maxCachedChunks {
                            let evicted = chunkOrder.removeFirst()
                            chunkCache.removeValue(forKey: evicted)
                        }
                    }
                }
                return data
            } catch {
                stateLock.withLock {
                    _ = inFlightChunks.removeValue(forKey: start)
                }
                throw error
            }
        }
    }

    private func downloadRange(start: Int64, end: Int64, expectedLength: Int?) async throws -> (Data, Int64?) {
        var req = URLRequest(url: sourceURL, timeoutInterval: 15)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        let (data, response) = try await session.data(for: req)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        if status == 403 || status == 401 {
            throw URLError(.noPermissionsToReadFile)
        }
        if status == 404 || status == 410 {
            throw URLError(.fileDoesNotExist)
        }
        guard status == 206 || status == 200 else {
            throw URLError(.badServerResponse)
        }
        let parsedTotal = Self.parseTotalLength(from: http, fallbackDataCount: Int64(data.count), status: status)
        if status == 206, let expectedLength, data.count < expectedLength {
            // Truncated mid-chunk body (common googlevideo drop) -> retry cleanly.
            throw URLError(.networkConnectionLost)
        }
        if status == 200, start > 0 {
            // Server ignored Range header and sent the whole body.
            let sliceStart = Int(start)
            let sliceEnd = min(Int(end) + 1, data.count)
            guard sliceStart < sliceEnd else { throw URLError(.cannotDecodeRawData) }
            return (data.subdata(in: sliceStart..<sliceEnd), Int64(data.count))
        }
        return (data, parsedTotal)
    }

    // MARK: Pure helpers (unit-testable)

    static func parseClen(from url: URL) -> Int64? {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let raw = comps.queryItems?.first(where: { $0.name == "clen" })?.value,
              let len = Int64(raw), len > 0 else { return nil }
        return len
    }

    static func parseContentRangeTotal(_ header: String?) -> Int64? {
        guard let header, let slash = header.lastIndex(of: "/") else { return nil }
        let tail = header[header.index(after: slash)...].trimmingCharacters(in: .whitespaces)
        guard let total = Int64(tail), total > 0 else { return nil }
        return total
    }

    private static func parseTotalLength(from response: HTTPURLResponse?, fallbackDataCount: Int64, status: Int) -> Int64? {
        if let cr = response?.value(forHTTPHeaderField: "Content-Range"), let total = parseContentRangeTotal(cr) {
            return total
        }
        if status == 200 {
            if let cl = response?.value(forHTTPHeaderField: "Content-Length"), let n = Int64(cl), n > 0 { return n }
            return fallbackDataCount > 0 ? fallbackDataCount : nil
        }
        return nil
    }

    static func shouldUseChunked(for url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return host == "googlevideo.com" || host.hasSuffix(".googlevideo.com")
    }
}
