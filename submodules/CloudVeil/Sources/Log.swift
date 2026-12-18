import Foundation
import os

public final class CVLog {
    @available(iOS 14, *)
    private static let tglogs = Logger(
        subsystem: "com.cloudveil.CloudVeilMessenger",
        category: "tglogs"
    )

    public static func log(_ tag: String, _ what: String) {
        guard #available(iOS 14, *) else {
            return
        }
        #if DEBUG
        Self.tglogs.log("CloudVeilMessenger: [\(tag, privacy: .public)] \(what, privacy: .public)")
        #endif
    }
}
