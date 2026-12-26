//
//  MainController.swift
//  SecurityManager
//
//  Created by Dmitriy Virych on 3/2/18.
//  Copyright © 2018 Requestum. All rights reserved.
//

import Foundation
import UIKit
import ObjectMapper
import Sentry

fileprivate let SETTINGS_URL = URL(string: "\(CloudVeilConstant.baseUrl)/api/v1/messenger/settings")!

public class UserBlacklist {
    private var cache: [Int64] = []
    private let key = "userBlacklist"
    
    fileprivate init() {
        cache = UserDefaults.standard.array(forKey: key)?.compactMap { $0 as? Int64 } ?? []
    }
    
    fileprivate func clear() {
        cache = []
        UserDefaults.standard.set(cache, forKey: key)
    }
    
    fileprivate func contains(_ id: Int64) -> Bool {
        return cache.contains(id)
    }
    
    fileprivate func remove(_ id: Int64) {
        cache.removeAll(where: { $0 == id })
        UserDefaults.standard.set(cache, forKey: key)
    }
    
    fileprivate func blacklist(_ id: Int64) {
        cache.append(id)
        UserDefaults.standard.set(cache, forKey: key)
    }
}

open class CloudVeilSecurityController: NSObject {
    private let SUPPORT_BOT_ID = 689684671
    private let TAG = "CloudVeilSecurityController"

    private func log(_ what: String) {
        #if DEBUG
        print("[\(self.TAG)] \(what)")
        #endif
    }
    
    public struct SecurityStaticSettings {
        public static let disableGlobalSearch = true
        public static let disableYoutubeVideoEmbedding = true
        public static let disableInAppBrowser = true
        public static let disableAutoPlayGifs = true
        public static let disablePayments = true
        public static let disableBots = false
        public static let disableInlineBots = true
        public static let disableGifs = true
    }
    
    public static let shared = CloudVeilSecurityController()
    
    private let mapper = Mapper<TGSettingsResponse>()
    
    private let kWasFirstLoaded = "wasFirstLoaded"
    private var wasFirstLoaded: Bool {
        get { return UserDefaults.standard.bool(forKey: kWasFirstLoaded) }
        set { UserDefaults.standard.set(newValue, forKey: kWasFirstLoaded) }
    }
    
    // Serial queue to protect access to settingsCache
    private let accessQueue = DispatchQueue(label: "TGSettingsResponseAccess")
    private var settingsCache: TGSettingsResponse?

    // Thread-safe accessor - use this instead of accessing settings directly
    // WARNING: Do not call this from code already running inside accessQueue.sync or you'll deadlock
    private func withSettings<T>(_ block: (TGSettingsResponse?) -> T) -> T {
        return self.accessQueue.sync {
            return block(settings)
        }
    }

    // Make sure access this computed property only inside accessQueue.sync
    private var settings: TGSettingsResponse? {
        var resp: TGSettingsResponse?
        var userId = 0
        var orgId = 0
        var isCacheValid = true
        
        // Should access TGUserController with lock
        TGUserController.withLock { tg in
            userId = tg.getUserID()
            orgId = tg.getOrgID()
            isCacheValid = !TGUserController.didChangedUserID && !TGUserController.didChangedOrgID
            let cacheKey = "\(userId)_\(orgId)"
            
            if settingsCache != nil && isCacheValid {
                resp = settingsCache
            } else {
                // Reading from disk inside the lock ensures the User ID and Org ID cannot change
                // while we are loading the file.
                
                settingsCache = DataSource<TGSettingsResponse>.value(forKey: cacheKey, mapper: mapper)
                resp = settingsCache
                if settingsCache != nil {
                    // Update the flag directly on the instance (no nested lock)
                    tg.setCacheHasBeenUpdated()
                    self.log("[SETTINGS] Settings loaded from disk cache for user \(userId) org \(orgId)")
                }
            }
        }
        self.log("[SETTINGS] Settings accessed for user \(userId) org \(orgId), isCacheValid=\(isCacheValid ? "true" : "false")")
        return resp
    }
    
    public var needOrganizationChange: Bool {
        return withSettings { $0?.organization?.needChange ?? false }
    }

    public var disableStories: Bool {
        return withSettings { $0?.disableStories ?? false }
    }
    
    public var disableStickers: Bool {
        return withSettings { $0?.disableStickers ?? false }
    }

    public var disableBio: Bool {
        return withSettings { $0?.disableBio ?? false }
    }

    public var disableBioChange: Bool {
        return withSettings { $0?.disableBioChange ?? false }
    }

    public var disableProfilePhoto: Bool {
        return withSettings { $0?.disableProfilePhoto ?? false }
    }

    public var disableProfilePhotoChange: Bool {
        return withSettings { $0?.disableProfilePhotoChange ?? false }
    }

    public var isSecretChatAvailable: Bool {
        return withSettings { $0?.secretChat ?? false }
    }

    public var disableProfileVideo: Bool {
        return withSettings { $0?.disableProfileVideo ?? false }
    }

    public var disableProfileVideoChange: Bool {
        return withSettings { $0?.disableProfileVideoChange ?? false }
    }

    public var isInChatVideoRecordingEnabled: Bool {
        return withSettings { $0?.inputToggleVoiceVideo ?? false }
    }
    
    public var disableEmojiStatus: Bool {
        return withSettings { $0?.disableEmojiStatus ?? false }
    }

    public var disableMusicStatus: Bool {
        return withSettings { $0?.disableMusicStatus ?? true }
    }

    public var disableStars: Bool {
        return withSettings { $0?.disableStars ?? true }
    }

    public var disableMiniApps: Bool {
        return withSettings { $0?.disableMiniApps ?? true }
    }

    public var manageUsers: Bool {
        return withSettings { $0?.manageUsers ?? false }
    }

    public var profilePhotoLimit: Int {
        var v = 1
        self.accessQueue.sync {
            v = Int(settings?.profilePhotoLimit ?? "-1")!
            if v < 0 {
                v = Int.max
            } else if v == 0 {
                v = 1
            }
        }
        return v
    }
    
    public var organizationId: Int? {
        var res: Int?
        self.accessQueue.sync {
            res = settings?.organization?.id
        }
        return res
    }

    public var organizationAboutUrl: String? {
        return withSettings {
            let value = $0?.organization?.aboutUrl ?? ""
            return value.isEmpty ? nil : value
        }
    }

    public var organizationPolicyUrl: String? {
        return withSettings {
            if let url = $0?.organization?.policyUrl, !url.isEmpty {
                return url
            }
            return $0?.organization?.id.map { "\(CloudVeilConstant.baseUrl)/organization/policy/\($0)" }
        }
    }
    
    public var secretChatMinimumLength: NSInteger {
        var res = -1
        self.accessQueue.sync {
            if let lenghtStr = settings?.secretChatMinimumLength {
                res = Int(lenghtStr) ?? -1
            }
        }
        
        return res
    }
    
    
    // MARK - Networking
    private let netQueue = DispatchQueue(label: "CloudVeilNetwork")
    private var nextRequest: TGSettingsRequest? = nil
    private var lastRequestTime: TimeInterval = 0.0
    private let UPDATE_INTERVAL = 10*60.0 //10min
    
    // Blacklist of Telegram users who we shouldn't sent settings requests for.
    private let userBlacklist = UserBlacklist()
    
    public func clearUserBlacklist() {
        self.netQueue.async {
            self.userBlacklist.clear()
        }
    }
    
    // temporary: for use by web ui account delete only
    public func blacklistUser(_ userId: Int64) {
        self.netQueue.sync {
            self.userBlacklist.blacklist(userId)
        }
    }
    
    // temporary: for use by web ui account delete only
    public func withDeleteAccountUrl(_ userId: Int64, completion: @escaping (URL) -> Void) {
        let req = TGSettingsRequest(userId: userId)
        let task = self.sendSettingsRequest(req, ignoreBlacklist: true) { resp in
            if let resp = resp, let str = resp.removeAccountUrl, let url = URL(string: str) {
                completion(url)
            }
        }
        task?.resume()
    }
    
    private var getSettingsTask: URLSessionTask? = nil
    
    public func deleteAccount(_ tgUserID: Int64, onSucceed: @escaping () -> Void, onFail: @escaping () -> Void) {
        self.netQueue.async {
            self.userBlacklist.blacklist(tgUserID)
            let req = TGSettingsRequest(userId: tgUserID)
            let task = self.sendSettingsRequest(req, ignoreBlacklist: true) { resp in
                guard let resp = resp, let str = resp.removeAccountUrl, let url = URL(string: str) else {
                    self.netQueue.async { self.userBlacklist.remove(tgUserID) }
                    onFail()
                    return
                }
                var req = URLRequest(url: url)
                req.httpMethod = "GET"
                let task = URLSession.shared.dataTask(with: req) { data, response, error in
                    guard let resp = response, let resp = resp as? HTTPURLResponse else {
                        self.netQueue.async { self.userBlacklist.remove(tgUserID) }
                        onFail()
                        return
                    }
                    if resp.statusCode < 200 || resp.statusCode >= 300 {
                        self.netQueue.async { self.userBlacklist.remove(tgUserID) }
                        onFail()
                        return
                    }
                    onSucceed()
                }
                task.resume()
            }
            task?.resume()
        }
    }
    
    // Must only be called from code running on netQueue
    private func sendSettingsRequest(_ body: TGSettingsRequest) {
        if let state = self.getSettingsTask?.state, state != .completed && state != .canceling {
            return
        }
        let task = self.sendSettingsRequest(body) { response in
            self.saveSettings(response, forUserId: body.id ?? 0, orgId: body.orgId ?? 0)
            self.netQueue.async {
                if let nextReq = self.nextRequest, nextReq != body {
                    self.sendSettingsRequest(nextReq)
                    self.nextRequest = nil
                }
            }
        }
        if let task = task {
            task.resume()
            self.getSettingsTask = task
        }
    }
    
    private func sendSettingsRequest(_ body: TGSettingsRequest, ignoreBlacklist: Bool = false, _ callback: @escaping (TGSettingsResponse?) -> Void) -> URLSessionTask? {
        if let id = body.id, self.userBlacklist.contains(Int64(id)) && !ignoreBlacklist {
            return nil
        }
        var req = URLRequest(url: SETTINGS_URL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body.toJSONString(prettyPrint: false)!.data(using: .utf8)!
        return URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error {
                SentrySDK.capture(error: error)
                self.log("Error: \(error)")
                callback(nil)
                return
            }
            
            guard let httpResponse = response as? HTTPURLResponse else {
                let networkError = NSError(
                    domain: self.TAG,
                    code: 101,
                    userInfo: ["error": "Invalid HTTP response"]
                )
                SentrySDK.capture(error: networkError)
                self.log("Invalid HTTP response")
                callback(nil)
                return
            }
            
            // Validate HTTP response status code
            guard (200...299).contains(httpResponse.statusCode) else {
                let errorDetails: String
                if let data = data, let errorString = String(data: data, encoding: .utf8) {
                    errorDetails = "Request failed with status \(httpResponse.statusCode): \(errorString)"
                } else {
                    errorDetails = "Request failed with status \(httpResponse.statusCode) and no parsable response"
                }
                
                let requestError = NSError(
                    domain: self.TAG,
                    code: 102,
                    userInfo: ["error": errorDetails]
                )
                SentrySDK.capture(error: requestError)
                self.log(errorDetails)
                callback(nil)
                return
            }
            
            // Parse Response
            if let data = data, let responseString = String(data: data, encoding: .utf8),
               let settingsResponse = TGSettingsResponse(JSONString: responseString) {
                callback(settingsResponse)
            } else {
                let errorDetails = "Successful request but failed to parse response"
                let parsingError = NSError(
                    domain: self.TAG,
                    code: 103,
                    userInfo: ["error": errorDetails]
                )
                SentrySDK.capture(error: parsingError)
                self.log(errorDetails)
                callback(nil)
            }
        }
    }
    
    open func getSettings(groups: inout [TGRow], bots: inout [TGRow], channels: inout [TGRow], stickers: inout [TGRow], users: inout [TGRow]) {
        let request = TGSettingsRequest(
            sessionId: self.nextRequest?.clientSessionId,
            groups: groups, bots: bots, channels: channels, stickers: stickers, users: users)
        
        if let nextReq = self.nextRequest,  nextReq == request {
            let now = Date().timeIntervalSince1970
            if now - self.lastRequestTime < self.UPDATE_INTERVAL {
                return
            }
        }
        
        self.netQueue.async {
            self.lastRequestTime = Date().timeIntervalSince1970
            self.nextRequest = request
            self.sendSettingsRequest(request)
        }
    }
    
    public func replayRequestWith(group: TGRow? = nil, channel: TGRow? = nil, bot: TGRow? = nil, user: TGRow? = nil) {
        self.netQueue.async {
            let nextReq = self.nextRequest ?? TGSettingsRequest(
                sessionId: self.nextRequest?.clientSessionId,
                groups: [], bots: [], channels: [], stickers: [], users: [])
            
            var send = false
            if let g = group, !nextReq.groups.contains(g) {
                nextReq.groups.append(g)
                send = true
            }
            if let c = channel, !nextReq.channels.contains(c) {
                nextReq.channels.append(c)
                send = true
            }
            if let b = bot, !nextReq.bots.contains(b) {
                nextReq.bots.append(b)
                send = true
            }
            if let u = user, !nextReq.users.contains(u) {
                nextReq.users.append(u)
                send = true
            }
            
            if send {
                self.nextRequest = nextReq
                self.sendSettingsRequest(nextReq)
            }
        }
    }
    
    open func replayRequestWithGroup(group: TGRow) {
        self.replayRequestWith(group: group)
    }
    
    open func replayRequestWithChannel(channel: TGRow) {
        self.replayRequestWith(channel: channel)
    }
    
    open func replayRequestWithBot(bot: TGRow) {
        self.replayRequestWith(bot: bot)
    }

    open func replayRequestWithUser(user: TGRow) {
        self.replayRequestWith(user: user)
    }
    
    private func saveSettings(_ settings: TGSettingsResponse?, forUserId: Int64 = 0, orgId: NSInteger = 0) {
        self.log("[SETTINGS] Save settings called")
        self.accessQueue.sync {
            if let settings = settings {
                // Update org ID if present in settings
                let userId = forUserId
                var targetOrgId = orgId
                
                if let orgId = settings.organization?.id, targetOrgId != orgId {
                    // ORG ID has changed
                    TGUserController.withLock { tg in
                        tg.set(orgID: orgId)
                    }
                    targetOrgId = orgId
                }
                let cacheKey = "\(userId)_\(targetOrgId)"
                // Current disk cache for this specific user+org combo
                let cache = DataSource<TGSettingsResponse>.value(forKey: cacheKey, mapper: mapper)
                
                // if last response's org is this response's org,
                // keep old allowed peers around even when this response doesn't have them
                // discard old blocked peers
                
                // Merge with disk cache (not in-memory cache) to preserve allowed peers
                // for the same org across network requests
                if settings.organization?.id == cache?.organization?.id {
                    settings.access = settings.access ?? AccessObject()
                    
                    settings.access?.groups = settings.access?.groups ?? [:]
                    settings.access?.groups?.merge(
                        cache?.access?.groups?.filter { $0.value } ?? [:],
                        uniquingKeysWith: { x, _ in x })
                    
                    settings.access?.channels = settings.access?.channels ?? [:]
                    settings.access?.channels?.merge(
                        cache?.access?.channels?.filter { $0.value } ?? [:],
                        uniquingKeysWith: { x, _ in x })
                    
                    settings.access?.bots = settings.access?.bots ?? [:]
                    settings.access?.bots?.merge(
                        cache?.access?.bots?.filter { $0.value } ?? [:],
                        uniquingKeysWith: { x, _ in x })
                    
                    settings.access?.stickers = settings.access?.stickers ?? [:]
                    settings.access?.stickers?.merge(
                        cache?.access?.stickers?.filter { $0.value } ?? [:],
                        uniquingKeysWith: { x, _ in x })
                    
                    settings.access?.users = settings.access?.users ?? [:]
                    settings.access?.users?.merge(
                        cache?.access?.users?.filter { $0.value } ?? [:],
                        uniquingKeysWith: { x, _ in x })
                }
                
                // Save with cache key
                DataSource<TGSettingsResponse>.set(settings, forKey: cacheKey)
                // Force update of in-memory cache if user Id and org ID match
                TGUserController.withLock { tg in
                    if tg.getUserID() == Int(userId) && tg.getOrgID() == targetOrgId {
                        settingsCache = settings
                        self.log("[SETTINGS] Settings cache updated in memory for user \(Int(userId)) org \(targetOrgId)")
                    } else {
                        self.log("[SETTINGS] Settings cache NOT updated in memory due to user/org mismatch")
                        self.log("[SETTINGS] details: current user \(tg.getUserID()) org \(tg.getOrgID()), settings user \(Int(userId)) org \(targetOrgId)")
                    }
                }

                self.checkDeprecationAlert(settings.deprecation)
            }
        }
    }
    
    open func isUrlWhitelisted(_ url: String) -> Bool {
        let parsedUrl = URL(string: url)
        if let host = parsedUrl?.host {
            if host.contains("telegram.org") || host.contains("cloudveil.org") {
                return true
            }
        }
        return false
    }
    
    open func isAvailable(groupID: NSInteger) -> Bool? {
        var res: Bool?
        self.accessQueue.sync {
            res = settings?.access?.groups?["\(groupID)"]
        }
        return res
    }
    
    open func isAvailable(channelID: NSInteger) -> Bool? {
        var res: Bool?
        self.accessQueue.sync {
            res = settings?.access?.channels?["\(channelID)"]
        }
        return res
    }
    
    open func isAvailable(botID: NSInteger) -> Bool? {
        if SecurityStaticSettings.disableBots {
            return false
        }
        if botID == self.SUPPORT_BOT_ID {
            return true
        }
        var res: Bool?
        self.accessQueue.sync {
            res = settings?.access?.bots?["\(botID)"]
        }
        return res
    }
    
    open func isAvailable(userID: NSInteger) -> Bool? {
        var res: Bool?
        self.accessQueue.sync {
            res = settings?.access?.users?["\(userID)"]
        }
        if res == false {
            // manually blocked users are always blocked, despite the manageUsers setting
            return false
        }
        if !self.manageUsers {
            return true
        }
        return res
    }

    open func isAvailable(stickerId: NSInteger) -> Bool? {
        if disableStickers {
            return false
        }
        
        var res: Bool?
        self.accessQueue.sync {
            res = settings?.access?.stickers?["\(stickerId)"]
        }
        return res
    }
    
    open func isNonblockableBot(_ botID: Int64) -> Bool {
        let bots: [Int64] = withSettings { settings in
            if let ids = settings?.nonblockableBots {
                return ids.map { Int64($0) }
            }
            return [Int64(self.SUPPORT_BOT_ID)]
        }
        return bots.contains(botID)
    }

    open func isBotAvailable(botID: NSInteger) -> Bool {
        return isAvailable(botID: botID) ?? false
    }

    open func isUserAvailable(userID: NSInteger) -> Bool {
        return isAvailable(userID: userID) ?? false
    }
    
    open func isStickerAvailable(stickerId: NSInteger) -> Bool {
        return isAvailable(stickerId: stickerId) ?? false
    }
    
    open func isConversationAvailable(conversationId: NSInteger) -> Bool? {
        var res: Bool?
        if let avail = isAvailable(botID: conversationId) {
            res = (res ?? false) || avail
        }
        if let avail = isAvailable(channelID: -conversationId) {
            res = (res ?? false) || avail
        }
        if let avail = isAvailable(groupID: -conversationId) {
            res = (res ?? false) || avail
        }
        if let avail = isAvailable(userID: conversationId) {
            res = (res ?? false) || avail
        }
        
        return res
    }
    
    open func isConversationCheckedOnServer(conversationId: NSInteger, channelId: NSInteger) -> Bool {
        var res = false
        self.accessQueue.sync {
            guard let settings = settings else {
                res = true
                return
            }
            
            guard let access = settings.access else {
                return
            }
            
            let haveGroup = access.groups?["\(channelId)"] != nil
            let haveChannel = access.channels?["\(channelId)"] != nil
            let haveBot = access.bots?["\(conversationId)"] != nil
            let haveUser = access.users?["\(conversationId)"] != nil

            res = haveGroup || haveChannel || haveBot || haveUser
        }
        return res
    }
    
    open func showFirstRunPopup(_ viewController: UIViewController) {
        if !wasFirstLoaded {
            wasFirstLoaded = true
            
            let alert = UIAlertController(title: "CloudVeil!", message: "CloudVeil Messenger uses a server based system to control access to Bots, Channels, and Groups and other policy rules. This is used to block unacceptable content. Your Telegram id and list of channels, bots, and groups will be sent to our system to allow this to work. We do not have access to your messages themselves.", preferredStyle: .alert)
            alert.addAction(.init(title: "OK", style: .default, handler: nil))
            
            viewController.present(alert, animated: false)
        }
    }
    
    open func showContentDisableWarningPopup(_ viewController: UIViewController) {
        let alert = UIAlertController(title: "CloudVeil!", message: "Blocked", preferredStyle: .alert)
        alert.addAction(.init(title: "OK", style: .default, handler: nil))
        viewController.present(alert, animated: false)
    }

    private static let kDeprecationAlertShownTime = "deprecationAlertShownTime"
    private static let appStoreURL = URL(string: "itms-apps://itunes.apple.com/app/id1293233612")

    private func checkDeprecationAlert(_ deprecation: Deprecation?) {
        guard let deprecation, deprecation.deprecated == true else {
            return
        }

        let now = Date().timeIntervalSince1970
        let lastShownTime = UserDefaults.standard.double(forKey: Self.kDeprecationAlertShownTime)
        if let reminder = deprecation.reminder, reminder > 0, now - lastShownTime < Double(reminder) {
            return
        }
        UserDefaults.standard.set(now, forKey: Self.kDeprecationAlertShownTime)

        let message = deprecation.message ?? ""
        DispatchQueue.main.async {
            guard let viewController = Self.topViewController() else {
                return
            }
            let alert = UIAlertController(title: "Warning", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .cancel, handler: nil))
            alert.addAction(UIAlertAction(title: "Update", style: .default, handler: { _ in
                if let url = Self.appStoreURL {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            }))
            viewController.present(alert, animated: true)
        }
    }

    private static func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        var viewController = window?.rootViewController
        while let presented = viewController?.presentedViewController {
            viewController = presented
        }
        return viewController
    }
}
