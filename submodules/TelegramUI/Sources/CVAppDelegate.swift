// CloudVeil added this entire file
import Foundation
import UIKit

// for hexString
import TelegramCore

import Sentry
import CloudVeil
import CloudVeilSecurityManager

@objc(CVAppDelegate) class CVAppDelegate: AppDelegate {
    override init (){
        super.init()
        CVLog.log("CVApp \(self.episodeId)", "CVAppDelegate()")
    }

    // Old builds with shiplogs wrote logs here and only deleted them after an upload that can no longer succeed.
    private static func removeLegacyShiplogsFolder() {
        guard let bundleId = Bundle.main.bundleIdentifier,
              let groupUrl = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.\(bundleId)") else {
            return
        }
        let folder = groupUrl
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("CVLogs", isDirectory: true)
        guard FileManager.default.fileExists(atPath: folder.path) else {
            return
        }
        do {
            try FileManager.default.removeItem(at: folder)
            Logger.shared.log("CVApp", "removed legacy log folder")
        } catch {
            // No retry: the next launch tries again.
            Logger.shared.log("CVApp", "removing legacy log folder failed: \(error)")
        }
    }

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOpts: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        CVLog.log("CVApp \(self.episodeId)", """
            application(didFinishLaunchingWithOptions:\(String(describing: launchOpts)))
            """)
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

    override func application(
        _ app: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data
    ) {
        CVLog.log("CVApp \(self.episodeId)", """
            application(didRegisterForRemoteNotificationsWithDeviceToken:\(hexString(token)))
            """)
        super.application(app, didRegisterForRemoteNotificationsWithDeviceToken: token)
    }

    override func application(
        _ app: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        CVLog.log("CVApp \(self.episodeId)", """
            application(didFailToRegisterForRemoteNotificationsWithError:\(error))
            """)
        super.application(app, didFailToRegisterForRemoteNotificationsWithError: error)
    }
}
