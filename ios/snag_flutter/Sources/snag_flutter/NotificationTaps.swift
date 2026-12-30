import Flutter
import Snag
import UIKit
import UserNotifications

/// Sends taps on Snag's notifications to the native SDK.
///
/// Snag's pushes go straight to APNs, so they carry no `gcm.message_id`, and `firebase_messaging` only reports
/// taps on notifications that do: its `onMessageOpenedApp` and `getInitialMessage` never see Snag's. The plugin
/// therefore listens for taps itself, in whichever of the two ways iOS and Flutter offer applies:
///
/// - The app delegate is the notification center's delegate (`UNUserNotificationCenter.current().delegate = self`
///   in AppDelegate, as `flutter_local_notifications` asks for): Flutter forwards taps to plugins registered with
///   `addApplicationDelegate`, which reach `SnagFlutterPlugin.userNotificationCenter(_:didReceive:…)`.
/// - Anything else: `proxy` becomes the delegate and passes every call on to the one it replaced, the same
///   arrangement `firebase_messaging` uses. Either plugin may wrap the other.
///
/// Everything here runs on the main thread.
enum SnagNotificationTaps {
    static let proxy = Proxy()
    private static var started = false
    /// A tap from before Dart configured Snag and registered its handlers (the tap that launched the app).
    private static var pending: [AnyHashable: Any]?
    private static var ready = false
    /// Taps already passed on (key to time), so one reported twice counts once.
    private static var handled: [String: Date] = [:]
    private static var lastResponse: (id: String, at: Date)?

    /// Called when the plugin registers. If the app's own launch code sets a delegate after this, that one simply
    /// takes over: Flutter's app delegate forwards taps to the plugin, and a wrapping plugin passes them on here.
    static func start() {
        guard !started else { return }
        started = true
        let center = UNUserNotificationCenter.current()
        let current = center.delegate
        // Flutter's app delegate already forwards taps to the plugin; replacing it would break that chain.
        if let current, current is FlutterAppLifeCycleProvider { return }
        proxy.original = current
        center.delegate = proxy
    }

    /// True the first time a response is seen. The first to see it answers iOS (the completion handler must be
    /// called exactly once); a second path reaching the same response does nothing.
    static func claim(_ response: UNNotificationResponse) -> Bool {
        let id = response.notification.request.identifier
        let now = Date()
        if let last = lastResponse, last.id == id, now.timeIntervalSince(last.at) < 5 { return false }
        lastResponse = (id, now)
        return true
    }

    @discardableResult
    static func tapped(_ response: UNNotificationResponse) -> Bool {
        if response.actionIdentifier == UNNotificationDismissActionIdentifier { return false }
        return tapped(response.notification.request.content.userInfo)
    }

    /// Passes a tap to Snag, once. Returns false for notifications that aren't Snag's.
    @discardableResult
    static func tapped(_ userInfo: [AnyHashable: Any]) -> Bool {
        guard let n = SnagNotification(userInfo: userInfo) else { return false }
        let key = n.deliveryId ?? "\(n.kind.rawValue):\(n.conversationId ?? ""):\(n.link?.absoluteString ?? "")"
        let now = Date()
        if let before = handled[key], n.deliveryId != nil || now.timeIntervalSince(before) < 5 { return true }
        if handled.count > 200 { handled.removeAll() }
        handled[key] = now
        if ready && Snag.isConfigured { Snag.handleNotification(userInfo) } else { pending = userInfo }
        return true
    }

    /// Dart has configured Snag and sent its handlers: a tap that came earlier can go through now, so
    /// `Snag.onNotificationOpened` set before `configure` receives the tap that launched the app.
    static func dartIsReady() {
        guard Snag.isConfigured else { return }
        ready = true
        if let p = pending { pending = nil; Snag.handleNotification(p) }
    }

    final class Proxy: NSObject, UNUserNotificationCenterDelegate {
        /// The delegate this one replaced. Weak, like the notification center's own reference to it.
        weak var original: UNUserNotificationCenterDelegate?

        private static let didReceive =
            #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:didReceive:withCompletionHandler:))

        // Only taps are of interest here. For every other delegate method, answer exactly as the replaced
        // delegate would, so showing notifications in the foreground and the rest behave as before.
        override func responds(to aSelector: Selector!) -> Bool {
            if aSelector == Self.didReceive { return true }
            if super.responds(to: aSelector) { return true }
            return original?.responds(to: aSelector) ?? false
        }

        override func forwardingTarget(for aSelector: Selector!) -> Any? {
            if let original, original.responds(to: aSelector) { return original }
            return super.forwardingTarget(for: aSelector)
        }

        func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                    withCompletionHandler completionHandler: @escaping () -> Void) {
            if SnagNotificationTaps.claim(response) { SnagNotificationTaps.tapped(response) }
            if let original, original.responds(to: Self.didReceive) {
                original.userNotificationCenter?(center, didReceive: response, withCompletionHandler: completionHandler)
            } else {
                completionHandler()
            }
        }
    }
}
