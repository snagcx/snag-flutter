import Flutter
import Snag
import StoreKit
import SwiftUI
import UIKit
import UserNotifications

/// Bridges the Dart `Snag` API to the native iOS SDK.
public final class SnagFlutterPlugin: NSObject, FlutterPlugin, SnagHostApi {
    private let flutterApi: SnagFlutterApi

    init(messenger: FlutterBinaryMessenger) {
        flutterApi = SnagFlutterApi(binaryMessenger: messenger)
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = SnagFlutterPlugin(messenger: registrar.messenger())
        SnagHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: instance)
        registrar.addApplicationDelegate(instance)
        SnagNotificationTaps.start()
    }

    /// A notification tap, when the app delegate is the notification center's delegate (see SnagNotificationTaps).
    public func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                       withCompletionHandler completionHandler: @escaping () -> Void) {
        // Flutter hands the same completion handler to every plugin. Like firebase_messaging, answer only for
        // our own notifications, and only once.
        guard SnagNotificationTaps.claim(response) else { return }
        if SnagNotificationTaps.tapped(response) { completionHandler() }
    }

    // MARK: Setup

    func configure(appKey: String, options: OptionsData) throws {
        guard let url = URL(string: options.apiUrl) else {
            throw PigeonError(code: "invalid_api_url", message: "Invalid apiUrl '\(options.apiUrl)'", details: nil)
        }
        Snag.configure(appKey: appKey, options: SnagOptions(
            apiURL: url,
            flushInterval: options.flushIntervalSeconds,
            flushAt: Int(options.flushAt),
            maxQueuedEvents: Int(options.maxQueuedEvents),
            apnsSandbox: options.apnsSandbox,
            logLevel: SnagLogLevel(rawValue: options.logLevel.rawValue) ?? .warning,
            observePurchases: options.observePurchases,
            collectAppleAdsAttribution: options.collectAppleAdsAttribution,
            autoCapture: options.autoCapture,
            conversionValues: options.conversionValues,
            analyticsEnabled: options.analyticsEnabled
        ))
        // These live on the configured instance, so set them after configure.
        let api = flutterApi
        Snag.onUserChange = { user in Task { try? await api.onUserChange(user: user.data) } }
        Snag.onUnreadCountChange = { n in Task { try? await api.onUnreadCountChange(count: Int64(n)) } }
        applyHandlers()
    }

    func isConfigured() throws -> Bool { Snag.isConfigured }

    func nativeSdkVersion() throws -> String { Snag.sdkVersion }

    // MARK: Identity

    func identify(userId: String, userHash: String?, traits: TraitsData?) async throws -> UserData {
        let t = traits?.native
        return try await awaitNative { done in Snag.identify(userId: userId, userHash: userHash, traits: t, completion: done) }.data
    }

    func setTraits(traits: TraitsData) async throws -> UserData {
        let t = traits.native
        return try await awaitNative { done in Snag.setTraits(t, completion: done) }.data
    }

    func logout() async throws {
        try await awaitNative { done in Snag.logout(completion: done) }
    }

    func deleteUser() async throws {
        try await awaitNative { done in Snag.deleteUser(completion: done) }
    }

    func currentUser() throws -> UserData? { Snag.currentUser?.data }

    func appAccountToken() throws -> String? { Snag.appAccountToken?.uuidString.lowercased() }

    func setAnalyticsEnabled(enabled: Bool) throws { Snag.setAnalyticsEnabled(enabled) }

    func isAnalyticsEnabled() throws -> Bool { Snag.isAnalyticsEnabled }

    func track(name: String, properties: [String: Any?]) throws {
        Snag.track(name, properties: properties.json)
    }

    func flush() async throws {
        try await awaitNative { done in Snag.flush(completion: done) }
    }

    // MARK: Product analytics

    func screen(name: String, properties: [String: Any?]) throws {
        Snag.screen(name, properties: properties.json)
    }

    func onboardingStep(step: String, index: Int64) throws {
        Snag.onboardingStep(step, index: Int(index))
    }

    func onboardingCompleted() throws { Snag.onboardingCompleted() }

    func paywallViewed(paywall: String, placement: String?) throws {
        Snag.paywallViewed(paywall, placement: placement)
    }

    func paywallClosed(paywall: String, outcome: PaywallOutcomeData, productId: String?, placement: String?) throws {
        let o: SnagPaywallOutcome = switch outcome {
        case .purchased: .purchased
        case .dismissed: .dismissed
        case .restored: .restored
        }
        Snag.paywallClosed(paywall, outcome: o, productId: productId, placement: placement)
    }

    func purchaseRestored(productId: String?) throws {
        Snag.purchaseRestored(productId: productId)
    }

    // MARK: Games

    func levelStarted(level: Int64) throws { Snag.levelStarted(Int(level)) }
    func levelCompleted(level: Int64, score: Int64?) throws { Snag.levelCompleted(Int(level), score: score.map(Int.init)) }
    func levelFailed(level: Int64, reason: String?) throws { Snag.levelFailed(Int(level), reason: reason) }
    func levelQuit(level: Int64) throws { Snag.levelQuit(Int(level)) }
    func levelPaused() throws { Snag.levelPaused() }
    func levelResumed() throws { Snag.levelResumed() }
    func tutorialCompleted(seconds: Double?) throws { Snag.tutorialCompleted(seconds: seconds) }

    // MARK: Attribution

    /// Dart already made `data` channel-safe; the native SDK dedupes, persists and retries.
    func setAttribution(data: [String: Any?], provider: String) throws {
        guard let p = SnagAttributionProvider(rawValue: provider) else {
            throw PigeonError(code: "invalid_provider",
                              message: "Unknown attribution provider '\(provider)': use appsflyer, adjust, branch or custom",
                              details: nil)
        }
        var payload: [AnyHashable: Any] = [:]
        for (k, v) in data { payload[k] = JSONValue.fromFlutter(v).attributionValue }
        Snag.setAttribution(payload, provider: p)
    }

    // MARK: Ad revenue

    func trackAdRevenue(value: String, currency: String, precision: String, network: String, format: String,
                        adUnitId: String?, placement: String?) throws {
        guard let amount = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) else {
            throw PigeonError(code: "invalid_value", message: "Couldn't read ad revenue value '\(value)'", details: nil)
        }
        let p: AdRevenuePrecision
        switch precision {
        case "estimated": p = .estimated
        case "publisher_provided": p = .publisherProvided
        case "precise": p = .precise
        default: p = .unknown
        }
        Snag.trackAdRevenue(value: amount, currency: currency, precision: p, network: network, format: format,
                            adUnitId: adUnitId, placement: placement)
    }

    // MARK: Push

    func setPushToken(token: String) throws {
        guard let data = Data(hex: token) else {
            throw PigeonError(code: "invalid_token", message: "Expected the APNs device token as hex", details: nil)
        }
        Snag.setPushToken(data)
    }

    func isSnagNotification(data: [String: Any?]) throws -> Bool { Snag.isSnagNotification(Self.userInfo(data)) }

    func handleNotification(data: [String: Any?]) throws -> Bool { SnagNotificationTaps.tapped(Self.userInfo(data)) }

    /// iOS shows notifications through your UNUserNotificationCenter delegate; this only reports whether it's Snag's.
    func handleRemoteMessage(data: [String: Any?], title: String?, body: String?, imageUrl: String?) throws -> Bool {
        Snag.isSnagNotification(Self.userInfo(data))
    }

    func setOpensMessengerForReplies(value: Bool) throws { Snag.opensMessengerForReplies = value }

    /// The native SDK reads `userInfo["snag"]` as a dictionary; FCM data messages carry it as a JSON string.
    static func userInfo(_ data: [String: Any?]) -> [AnyHashable: Any] {
        var out: [AnyHashable: Any] = [:]
        for (k, v) in data { if let v { out[k] = v } }
        if let s = out["snag"] as? String, let d = s.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            out["snag"] = obj
        }
        return out
    }

    // MARK: Messenger

    func unreadCount() throws -> Int64 { Int64(Snag.unreadCount) }

    func setTheme(theme: AppearanceData) throws {
        Snag.theme = SnagTheme(
            primary: theme.primary.map(Color.init(argb:)),
            onPrimary: Color(argb: theme.onPrimary),
            cornerRadius: theme.cornerRadius,
            colorScheme: theme.colorScheme == "dark" ? .dark : theme.colorScheme == "light" ? .light : nil
        )
    }

    func presentMessenger(conversationId: String?, startNewConversation: Bool) throws {
        MainActor.assumeIsolated { Snag.presentMessenger(conversationId: conversationId, startNewConversation: startNewConversation) }
    }

    func presentHelpCenter() throws {
        MainActor.assumeIsolated { Snag.presentHelpCenter() }
    }

    func presentArticle(id: String) throws {
        MainActor.assumeIsolated { Snag.presentArticle(id: id) }
    }

    @MainActor
    func presentCancelFlow() async throws -> CancelFlowResultData {
        let result = await withCheckedContinuation { cont in
            Snag.presentCancelFlow { cont.resume(returning: $0) }
        }
        switch result {
        case .saved: return .saved
        case .paused: return .paused
        case .chatting: return .chatting
        case .proceededToCancel: return .proceededToCancel
        case .dismissed: return .dismissed
        }
    }

    // MARK: In-app messages

    func setInAppMessagesPaused(paused: Bool) throws { MainActor.assumeIsolated { Snag.inAppMessagesPaused = paused } }

    func checkForInAppMessages() throws { MainActor.assumeIsolated { Snag.checkForInAppMessages() } }

    private var handlers = (deepLink: false, paywall: false, notificationOpened: false, purchase: false, customReward: false)

    func setHandlers(deepLink: Bool, paywall: Bool, notificationOpened: Bool, purchase: Bool, customReward: Bool) throws {
        handlers = (deepLink, paywall, notificationOpened, purchase, customReward)
        applyHandlers()
        SnagNotificationTaps.dartIsReady()
    }

    /// Some of these are stored on the configured instance, so this runs again after configure.
    private func applyHandlers() {
        let api = flutterApi
        if handlers.deepLink {
            Snag.onDeepLink = { (url: URL) -> Bool in
                let s = url.absoluteString
                Task { @MainActor in try? await api.onDeepLink(url: s) }
                return true
            }
        } else {
            Snag.onDeepLink = nil
        }
        if handlers.paywall {
            Snag.onPaywallRequested = { (placement: String?) in
                Task { @MainActor in try? await api.onPaywallRequested(placement: placement) }
            }
        } else {
            Snag.onPaywallRequested = nil
        }
        if handlers.notificationOpened {
            Snag.onNotificationOpened = { (n: SnagNotification) in
                let data = n.data
                Task { @MainActor in try? await api.onNotificationOpened(notification: data) }
            }
        } else {
            Snag.onNotificationOpened = nil
        }
        if handlers.purchase {
            Snag.purchaseHandler = { (p: SnagOfferPurchase) async throws -> Bool in
                let data = p.data
                return try await api.purchase(purchase: data)
            }
        } else {
            Snag.purchaseHandler = nil
        }
        if handlers.customReward {
            // The native handler is synchronous and Dart's answer is async, so a reward Dart already granted is let
            // through (and reported as redeemed); any other (the sheet's Redeem button) is passed to Dart, then
            // redeemed again once Dart grants it.
            let granted = grantedRewards
            Snag.referrals.onCustomReward = { @MainActor (reward: SnagReferralReward) -> Bool in
                if granted.take(reward.id) { return true }
                let data = reward.data
                Task { @MainActor in
                    guard (try? await api.onCustomReward(reward: data)) == true else { return }
                    granted.insert(reward.id)
                    _ = try? await Snag.referrals.redeem(reward)
                    _ = granted.take(reward.id)
                }
                return false
            }
        } else {
            Snag.referrals.onCustomReward = nil
        }
    }

    /// Custom rewards Dart has granted, waiting for the native redeem to report them.
    private let grantedRewards = GrantedRewards()

    // MARK: Retention

    func redeemOffer(idOrKey: String) async throws -> Bool {
        try await awaitNative { done in Snag.redeemOffer(idOrKey, completion: done) }
    }

    func syncPurchases() async throws {
        try await awaitNative { done in Snag.syncPurchases(completion: done) }
    }

    // The purchase token and order id are Google Play's; the App Store's latest transaction for the product is the
    // purchase the app just made.
    func reportPurchase(productId: String, purchaseToken: String?, orderId: String?) async throws {
        guard let transaction = await StoreKit.Transaction.latest(for: productId) else {
            throw PigeonError(code: "no_transaction", message: "The App Store has no purchase of '\(productId)' on this device", details: nil)
        }
        try await awaitNative { done in Snag.report(transaction: transaction, completion: done) }
    }

    // MARK: Referrals

    func referralInfo() async throws -> ReferralInfoData {
        do { return try await Snag.referrals.info().data } catch { throw pigeonError(error) }
    }

    func claimReferral(code: String, source: ReferralSourceData) async throws -> ReferralClaimResultData {
        let s: SnagReferralClaimSource = switch source {
        case .manual: .manual
        case .link: .link
        case .installReferrer: .installReferrer
        }
        do { return try await Snag.referrals.claim(code: code, source: s).data } catch { throw pigeonError(error) }
    }

    func handleReferralLink(url: String) throws -> Bool {
        guard let u = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return MainActor.assumeIsolated { Snag.referrals.handle(url: u) }
    }

    func shareReferral() throws {
        MainActor.assumeIsolated { Snag.referrals.share() }
    }

    @MainActor
    func redeemReferralReward(reward: ReferralRewardData) async throws -> Bool {
        let r = try reward.native
        guard r.isRedeemable else { return false }
        if r.kind == "custom" && handlers.customReward {
            // Ask Dart first; the native handler then lets this id through and Snag reports it as redeemed.
            guard try await flutterApi.onCustomReward(reward: reward) else { return false }
            grantedRewards.insert(r.id)
            defer { _ = grantedRewards.take(r.id) }
            do { return try await Snag.referrals.redeem(r) } catch { throw pigeonError(error) }
        }
        do { return try await Snag.referrals.redeem(r) } catch { throw pigeonError(error) }
    }

    func markReferralRewardShown(reward: ReferralRewardData) throws {
        Snag.referrals.markShown(try reward.native)
    }

    func presentReferralSheet() throws {
        MainActor.assumeIsolated { Snag.referrals.presentSheet() }
    }

    // MARK: Feature flags and remote config

    func flag(key: String, defaultValue: Bool) throws -> Bool { Snag.flag(key, default: defaultValue) }

    func configString(key: String, defaultValue: String) throws -> String { Snag.config(key, default: defaultValue) }

    func configInt(key: String, defaultValue: Int64) throws -> Int64 {
        Int64(Snag.config(key, default: Int(defaultValue)))
    }

    func configDouble(key: String, defaultValue: Double) throws -> Double { Snag.config(key, default: defaultValue) }

    /// Objects and arrays only, as on Android (`Snag.configJson`), so Dart gets the same answer on both platforms.
    /// The type is checked through `Snag.flags` (no exposure) first, so a value Dart never gets records no exposure.
    func configJson(key: String) throws -> Any? {
        guard Snag.flags[key]?.isContainer == true else { return nil }
        guard let v = Snag.config(key), v.isContainer else { return nil }
        return v.plain
    }

    func flagVariant(key: String) throws -> String? { Snag.flagVariant(key) }

    func flags() throws -> [String: Any?] { Snag.flags.mapValues(\.plain) }

    func refreshFlags() async throws -> [String: Any?] {
        try await awaitNative { done in Snag.refreshFlags(completion: done) }.mapValues(\.plain)
    }

    /// One native listener, registered while Dart's `Snag.flagsChanged` has listeners.
    private var flagsListener: SnagFlagsListener?

    func setFlagsListening(listening: Bool) throws {
        if listening {
            guard flagsListener == nil else { return }
            let api = flutterApi
            flagsListener = Snag.onFlagsChanged { flags in
                Task { @MainActor in try? await api.onFlagsChanged(flags: flags.mapValues(\.plain)) }
            }
        } else {
            flagsListener?.cancel()
            flagsListener = nil
        }
    }
}

/// Reward ids Dart granted (main thread only in practice; locked anyway).
private final class GrantedRewards: @unchecked Sendable {
    private let lock = NSLock()
    private var ids = Set<String>()
    func insert(_ id: String) { lock.lock(); ids.insert(id); lock.unlock() }
    /// Removes `id`; true when it was there.
    func take(_ id: String) -> Bool { lock.lock(); defer { lock.unlock() }; return ids.remove(id) != nil }
}

/// Awaits a native completion handler; native errors become `PigeonError`s with a stable code.
private func awaitNative<T: Sendable>(
    _ call: (@escaping @MainActor @Sendable (Result<T, Error>) -> Void) -> Void
) async throws -> T {
    try await withCheckedThrowingContinuation { cont in
        call { result in cont.resume(with: result.mapError(pigeonError)) }
    }
}

private func pigeonError(_ error: Error) -> Error {
    guard let e = error as? SnagError else { return error }
    switch e {
    case .notConfigured: return PigeonError(code: "not_configured", message: e.localizedDescription, details: nil)
    case .invalidEventName: return PigeonError(code: "invalid_event_name", message: e.localizedDescription, details: nil)
    case .api(let status, let code, let message): return PigeonError(code: code, message: message, details: status)
    case .network(let m): return PigeonError(code: "network", message: m, details: nil)
    case .decoding(let m): return PigeonError(code: "decoding", message: m, details: nil)
    }
}

// MARK: - Conversions

extension TraitsData {
    var native: SnagTraits {
        SnagTraits(email: email, name: name, phone: phone, avatarUrl: avatarUrl, attributes: attributes?.json)
    }
}

extension SnagUser {
    var data: UserData {
        UserData(id: id, userId: userId, anonymous: anonymous, email: email, name: name, avatarUrl: avatarUrl,
                 attributes: attributes.mapValues { $0.plain }, appAccountToken: appAccountToken?.uuidString.lowercased())
    }
}

extension SnagNotification {
    var data: NotificationData {
        let k: NotificationKindData
        switch kind {
        case .reply: k = .reply
        case .workflow: k = .workflow
        case .broadcast: k = .broadcast
        case .test: k = .test
        case .unknown: k = .unknown
        }
        return NotificationData(kind: k, deliveryId: deliveryId, conversationId: conversationId, messageId: messageId,
                                link: link?.absoluteString, sourceId: sourceId)
    }
}

extension SnagOfferPurchase {
    var data: OfferPurchaseData {
        let o = offer
        return OfferPurchaseData(
            offer: OfferData(id: o.id, key: o.key, title: o.title, body: o.body, cta: o.cta, price: o.price, was: o.was,
                             productId: o.productId, iosOfferId: o.iosOfferId, androidOfferId: "", androidBasePlanId: "",
                             offerType: o.offerType),
            accountToken: appAccountToken?.uuidString.lowercased(),
            signature: signature.map {
                OfferSignatureData(keyId: $0.keyId, nonce: $0.nonce.uuidString.lowercased(), timestamp: Int64($0.timestamp),
                                   signature: $0.signature, offerId: $0.offerId, productId: $0.productId)
            }
        )
    }
}

extension SnagReferralReward {
    var data: ReferralRewardData {
        ReferralRewardData(id: id, role: role, kind: kind, label: label, status: status, code: code,
                           redeemUrl: redeemURL?.absoluteString, offerId: offerId, value: value,
                           createdAtMillis: Int64((createdAt.timeIntervalSince1970 * 1000).rounded()))
    }
}

extension ReferralRewardData {
    /// The native model only decodes from the API's JSON, so it's rebuilt from that shape.
    var native: SnagReferralReward {
        get throws {
            var payload: [String: Any] = [:]
            if let code { payload["code"] = code }
            if let redeemUrl { payload["redeem_url"] = redeemUrl }
            if let offerId { payload["offer_id"] = offerId }
            if let value { payload["value"] = value }
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let json: [String: Any] = [
                "id": id, "role": role, "kind": kind, "label": label, "status": status, "payload": payload,
                "created_at": f.string(from: Date(timeIntervalSince1970: Double(createdAtMillis) / 1000)),
            ]
            do {
                return try JSONDecoder().decode(SnagReferralReward.self, from: JSONSerialization.data(withJSONObject: json))
            } catch {
                throw PigeonError(code: "invalid_reward", message: "Couldn't read the referral reward: \(error)", details: nil)
            }
        }
    }
}

extension SnagReferralRewardSummary {
    var data: ReferralRewardSummaryData { ReferralRewardSummaryData(kind: kind, label: label) }
}

extension SnagReferralInfo {
    var data: ReferralInfoData {
        ReferralInfoData(enabled: enabled, code: code, url: url?.absoluteString, shareText: shareText,
                         inviteeReward: inviteeReward.data, referrerReward: referrerReward.data,
                         invited: Int64(invited), qualified: Int64(qualified), referredBy: referredBy,
                         rewards: rewards.map(\.data))
    }
}

extension SnagReferralClaimResult {
    var data: ReferralClaimResultData {
        ReferralClaimResultData(status: status, rejectReason: rejectReason, reward: reward?.data)
    }
}

extension Dictionary where Key == String, Value == Any? {
    var json: [String: JSONValue] { compactMapValues { $0 }.mapValues(JSONValue.fromFlutter) }
}

extension Dictionary where Key == String?, Value == Any? {
    var json: [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        for (k, v) in self { if let k { out[k] = JSONValue.fromFlutter(v) } }
        return out
    }
}

extension JSONValue {
    /// Flutter's codec delivers numbers and booleans as NSNumber, where `as? Bool` also matches 0 and 1.
    static func fromFlutter(_ value: Any?) -> JSONValue {
        switch value {
        case nil, is NSNull: return .null
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return .bool(n.boolValue) }
            if CFNumberIsFloatType(n) { return .number(n.doubleValue) }
            return .int(n.intValue)
        case let s as String: return .string(s)
        case let a as [Any?]: return .array(a.map(fromFlutter))
        case let d as [AnyHashable: Any?]:
            var o: [String: JSONValue] = [:]
            for (k, v) in d { o[String(describing: k)] = fromFlutter(v) }
            return .object(o)
        default: return JSONValue(any: value)
        }
    }

    /// Foundation values for `Snag.setAttribution` (`[AnyHashable: Any]`): JSON null as `NSNull`, so nothing is an
    /// `Optional` hidden inside `Any`.
    var attributionValue: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .int(let i): return i
        case .number(let d): return d
        case .string(let s): return s
        case .array(let a): return a.map(\.attributionValue)
        case .object(let o): return o.mapValues(\.attributionValue)
        }
    }

    var isContainer: Bool {
        switch self {
        case .array, .object: return true
        default: return false
        }
    }

    var plain: Any? {
        switch self {
        case .null: return nil
        case .bool(let b): return b
        case .int(let i): return i
        case .number(let d): return d
        case .string(let s): return s
        case .array(let a): return a.map(\.plain)
        case .object(let o): return o.mapValues(\.plain)
        }
    }
}

extension Color {
    init(argb: Int64) {
        let v = UInt32(truncatingIfNeeded: argb)
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255, opacity: Double((v >> 24) & 0xFF) / 255)
    }
}

extension Data {
    init?(hex: String) {
        let chars = Array(hex.utf8)
        guard chars.count % 2 == 0, !chars.isEmpty else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(chars.count / 2)
        var i = 0
        while i < chars.count {
            guard let b = UInt8(String(decoding: chars[i..<i + 2], as: UTF8.self), radix: 16) else { return nil }
            bytes.append(b)
            i += 2
        }
        self.init(bytes)
    }
}
