// CloudVeil added this entire file
import Foundation
import UIKit

import Sentry
import CloudVeilSecurityManager

@objc(CVAppDelegate) class CVAppDelegate: AppDelegate {
    // Old builds with shiplogs wrote logs here and only deleted them after an upload that can no longer succeed.
    private static func removeLegacyShiplogsFolder() {
        guard let bundleId = Bundle.main.bundleIdentifier,
              let groupUrl = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.\(bundleId)") else {
            return
        }
        let folder = groupUrl
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("CVLogs", isDirectory: true)
        // Silent, like Telegram's own legacy log cleanup: this can run before Logger.shared is set up. If it fails, the next launch tries again.
        let _ = try? FileManager.default.removeItem(at: folder)
    }

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOpts: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        AppDelegate.shared = self
        SentrySDK.start { options in
            options.dsn = "https://18449652be1c40099b14b44e1b44904e@o1077369.ingest.sentry.io/6080242"
            options.debug = false // Helpful to see what's going on
        }
        CloudVeilSecurityController.shared.clearUserBlacklist()
        DispatchQueue.global(qos: .background).async {
            CVAppDelegate.removeLegacyShiplogsFolder()
        }
        return super.application(application, didFinishLaunchingWithOptions: launchOpts)
    }
}
