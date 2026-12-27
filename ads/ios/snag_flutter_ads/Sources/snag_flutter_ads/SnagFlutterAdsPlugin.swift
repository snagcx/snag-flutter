import Flutter
import Snag
import SnagAds

/// `cx.snag.flutter/ads` → SnagAds (backend docs/AD_ATTRIBUTION.md §9.4).
public final class SnagFlutterAdsPlugin: NSObject, FlutterPlugin {
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "cx.snag.flutter/ads", binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(SnagFlutterAdsPlugin(), channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "enable":
            SnagAds.enable()
            result(nil)
        case "setTrackingAllowed":
            guard let allowed = (call.arguments as? [String: Any])?["allowed"] as? Bool else {
                result(FlutterError(code: "bad_args", message: "setTrackingAllowed needs a bool", details: nil))
                return
            }
            SnagAds.setTrackingAllowed(allowed)
            result(nil)
        case "isTrackingAllowed":
            result(SnagAds.isTrackingAllowed)
        case "trackingAuthorizationDidChange":
            Snag.trackingAuthorizationDidChange()
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }
}
