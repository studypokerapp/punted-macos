import Foundation
import Sentry

/// Crash reports, sent to Sentry only when turned on in Settings. Off unless the person says so, and only in released copies.
/// A report says where the app crashed and on which Mac, macOS and app version. Never hands, files, notes or names.
@MainActor
enum Reports {
    static let key = "sendCrashReports"

    private static func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
    private static var dsn: String { info("PuntedSentryDSN") }
    static var available: Bool { info("PuntedUpdates") == "YES" && !dsn.isEmpty }

    /// At launch, and whenever the setting changes.
    static func apply(_ on: Bool = UserDefaults.standard.bool(forKey: key)) {
        guard available else { return }
        if !on {
            if SentrySDK.isEnabled { SentrySDK.close() }
            return
        }
        guard !SentrySDK.isEnabled else { return }
        let dsn = dsn
        SentrySDK.start { options in
            options.dsn = dsn
            options.sendDefaultPii = false
            options.enableUncaughtNSExceptionReporting = true
            // crashes only: nothing about how the app is used, which files it opens or what it fetches
            options.enableAutoSessionTracking = false
            options.enableAutoPerformanceTracing = false
            options.enableAutoBreadcrumbTracking = false
            options.enableNetworkBreadcrumbs = false
            options.enableNetworkTracking = false
            options.enableCaptureFailedRequests = false
            options.enableFileIOTracing = false
            options.enableCoreDataTracing = false
            options.enableAppHangTracking = false
            options.enableSwizzling = false
            options.tracesSampleRate = 0
            options.beforeSend = { event in
                event.user = nil
                event.serverName = nil
                event.breadcrumbs = nil
                // an error message can quote a path, and a path names the person
                for exception in event.exceptions ?? [] { exception.value = nil }
                return event
            }
        }
    }
}
