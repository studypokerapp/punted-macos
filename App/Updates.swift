import Foundation
import Observation
import Sparkle

/// Checks GitHub for a newer release and installs it. Only released copies do this.
@MainActor @Observable
final class Updates {
    private let controller: SPUStandardUpdaterController?
    var automatic = false {
        didSet { controller?.updater.automaticallyChecksForUpdates = automatic }
    }
    var available: Bool { controller != nil }

    static var version: String { info("CFBundleShortVersionString") }
    private static func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }

    init() {
        let released = Self.info("PuntedUpdates") == "YES" && !Self.info("SUPublicEDKey").isEmpty
        controller = released ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil) : nil
        automatic = controller?.updater.automaticallyChecksForUpdates ?? false
    }

    func check() { controller?.checkForUpdates(nil) }
}
