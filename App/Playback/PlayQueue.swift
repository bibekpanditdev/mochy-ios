import Foundation

enum RepeatMode: String, CaseIterable {
    case off, all, one
    var next: RepeatMode { self == .off ? .all : self == .all ? .one : .off }
}

struct QueueItem: Identifiable, Hashable {
    let id = UUID()
    var track: Track
    /// Queued by hand, so it plays before the rest of the list.
    var manual = false
    /// Its place before shuffling.
    var order: Double = 0
}

/// The order songs play in. Pure logic, so it can be tested without a player.
struct PlayQueue {
    private(set) var items: [QueueItem] = []
    private(set) var index = 0
    private(set) var shuffled = false
    var repeatMode = RepeatMode.off
    /// Where the songs came from: "From Late drive".
    private(set) var title = ""

    var current: QueueItem? { items.indices.contains(index) ? items[index] : nil }
    var history: ArraySlice<QueueItem> { items.prefix(index) }
    var upcoming: ArraySlice<QueueItem> { items.dropFirst(index + 1) }

    mutating func start(_ tracks: [Track], at start: Int, title: String) {
        items = tracks.enumerated().map { QueueItem(track: $1, order: Double($0)) }
        index = items.isEmpty ? 0 : min(max(start, 0), items.count - 1)
        self.title = title
        if shuffled { shuffle() }
    }

    /// Puts another version of the current song in its place.
    mutating func replaceCurrent(with track: Track) {
        if items.indices.contains(index) { items[index].track = track }
    }

    /// Moves on. `ended` is true when the song finished by itself, which is when repeat-one counts.
    /// Returns false at the end of the list.
    mutating func advance(ended: Bool) -> Bool {
        guard !items.isEmpty else { return false }
        if ended && repeatMode == .one { return true }
        if index + 1 < items.count { index += 1; return true }
        if repeatMode != .off { index = 0; return true }
        return false
    }

    /// Returns false on the first song.
    mutating func back() -> Bool {
        guard index > 0 else { return false }
        index -= 1
        return true
    }

    mutating func jump(to id: UUID) {
        if let i = items.firstIndex(where: { $0.id == id }) { index = i }
    }

    private func manualItem(_ track: Track) -> QueueItem {
        QueueItem(track: track, manual: true, order: (current?.order ?? 0) + 0.5)
    }

    mutating func playNext(_ track: Track) {
        items.insert(manualItem(track), at: items.isEmpty ? 0 : index + 1)
    }

    /// Goes after the songs already queued by hand.
    mutating func enqueue(_ track: Track) {
        let place = upcoming.firstIndex { !$0.manual } ?? items.endIndex
        items.insert(manualItem(track), at: place)
    }

    mutating func playNext(id: UUID) {
        guard let from = items.firstIndex(where: { $0.id == id }), from != index else { return }
        var item = items.remove(at: from)
        if from < index { index -= 1 }
        item.manual = true
        items.insert(item, at: index + 1)
    }

    mutating func remove(id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), i != index else { return }
        items.remove(at: i)
        if i < index { index -= 1 }
    }

    /// Drops every other entry of a song deleted from the library.
    mutating func removeAll(trackID: String) {
        for item in items where item.track.id == trackID { remove(id: item.id) }
    }

    /// Puts other songs after the one that is playing.
    mutating func follow(with tracks: [Track], title: String) {
        let from = (current?.order ?? 0) + 1
        items = Array(items.prefix(index + 1)) + tracks.enumerated().map { QueueItem(track: $1, order: from + Double($0)) }
        self.title = title
    }

    /// Replaces the auto-generated radio tail while preserving any songs the user queued manually via Play Next / Add to Queue.
    mutating func followPreservingManual(with tracks: [Track], title: String) {
        let manual = Array(upcoming.filter(\.manual))
        let manualIDs = Set(manual.map(\.track.id))
        let filtered = tracks.filter { !manualIDs.contains($0.id) }
        let baseOrder = (manual.last?.order ?? current?.order ?? 0) + 1
        items = Array(items.prefix(index + 1)) + manual + filtered.enumerated().map {
            QueueItem(track: $1, order: baseOrder + Double($0))
        }
        self.title = title
    }

    /// Appends continuation radio tracks to the end of the queue without disturbing the current index or upcoming manual items.
    mutating func appendToTail(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        let existing = Set(items.map(\.track.id))
        let fresh = tracks.filter { !existing.contains($0.id) }
        guard !fresh.isEmpty else { return }
        let baseOrder = (items.map(\.order).max() ?? 0) + 1
        items.append(contentsOf: fresh.enumerated().map { QueueItem(track: $1, order: baseOrder + Double($0)) })
    }

    mutating func update(_ track: Track) {
        for i in items.indices where items[i].track.id == track.id { items[i].track = track }
    }

    mutating func clearHistory() {
        items.removeFirst(index)
        index = 0
    }

    /// Reorders the songs still to come. Offsets count from the next song.
    mutating func moveUpcoming(from: IndexSet, to: Int) {
        var rest = Array(upcoming)
        let moved = from.map { rest[$0] }
        let place = to - from.filter { $0 < to }.count
        for i in from.sorted(by: >) { rest.remove(at: i) }
        rest.insert(contentsOf: moved, at: place)
        items = Array(items.prefix(index + 1)) + rest
    }

    mutating func toggleShuffle() {
        shuffled.toggle()
        shuffled ? shuffle() : unshuffle()
    }

    private mutating func shuffle() {
        guard let current else { return }
        let manual = upcoming.filter(\.manual)
        let rest = (Array(history) + upcoming.filter { !$0.manual }).shuffled()
        items = [current] + manual + rest
        index = 0
    }

    private mutating func unshuffle() {
        guard let current else { return }
        let manual = upcoming.filter(\.manual)
        let rest = (Array(history) + upcoming.filter { !$0.manual }).sorted { $0.order < $1.order }
        let before = rest.filter { $0.order < current.order }
        items = before + [current] + manual + rest.filter { $0.order >= current.order }
        index = before.count
    }
}
