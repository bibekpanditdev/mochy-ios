import ActivityKit
import Foundation

/// What the Dynamic Island and the lock screen show while a song plays. The app fills it in and the extension in Island/ draws it.
struct SungLine: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        /// Empty between the lines. The title stands there then.
        var line: String
        /// The part of the line being sung, short enough for the small island.
        var piece: String
        /// A tiny picture. The system takes no more than 4 KB for everything here.
        var cover: Data?
        /// Lock screen Live Activity look ("Flagship" or "Turntable").
        var style: String = "Flagship"
    }
}
