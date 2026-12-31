import SwiftUI

/// The page behind each entry of Settings.
struct PlacePage: View {
    let place: Place
    var body: some View {
        switch place {
        case .audioLab: AudioLabView()
        case .equalizer: EqualizerView()
        case .audioFX: AudioFXView()
        case .stageRoom: StageRoomView()
        case .soundMixer: MixerView()
        case .transition: TransitionView()
        case .audioPass: AudioPassView()
        case .audioQuality: AudioQualityView()
        case .customise: CustomiseView()
        case .appManager: AppManagerView()
        case .integrations: IntegrationsView()
        case .modules: ModulesView()
        case .sources: SourcesView()
        case .storage: StorageView()
        case .stats: StatsPage()
        case .socials: SocialsView()
        case .logs: LogsView()
        case .playground: PlaygroundView()
        case .imports: ImportsView()
        case .playback, .nowPlaying, .appBehaviour, .security: RowsPlace(place: place)
        case .store, .support, .contributors, .devices: EmptyView()
        }
    }
}

extension Place {
    /// These slide up over the page that asked for them.
    var isSheet: Bool { [.store, .support, .contributors, .devices].contains(self) }
}

struct PlaceSheet: View {
    let place: Place
    var body: some View {
        switch place {
        case .support: SupportSheet()
        case .contributors: ContributorsSheet()
        case .devices: DevicesSheet()
        default: StoreSheet()
        }
    }
}

struct SleepSheet: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 30.0

    var body: some View {
        SheetFrame(title: "Sleep timer") {
            if let end = player.sleepAt {
                Text(timerInterval: Date()...max(end, Date()), countsDown: true).font(AppFont.font(.heading, 44, .bold)).monospacedDigit().foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 18)
                WideButton(title: "Turn off", dark: true, red: true) { player.sleep(after: nil); dismiss() }
            } else {
                Text("\(Int(minutes)) minutes").type(32, .bold).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 12)
                MochySlider(value: $minutes, range: 5...120, step: 5).padding(.bottom, 20).accessibilityLabel("Minutes")
                WideButton(title: "Start") { player.sleep(after: Int(minutes)); dismiss() }.accessibilityIdentifier("sleep-start")
            }
        }
    }
}
