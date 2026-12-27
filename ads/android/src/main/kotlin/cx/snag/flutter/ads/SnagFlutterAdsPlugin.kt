package cx.snag.flutter.ads

import android.content.Context
import cx.snag.ads.SnagAds
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** `cx.snag.flutter/ads` → cx.snag:snag-ads (backend docs/AD_ATTRIBUTION.md §9.4). */
class SnagFlutterAdsPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "cx.snag.flutter/ads").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "enable" -> {
                val ctx = context ?: return result.error("no_context", "The plugin isn't attached", null)
                SnagAds.enable(ctx)
                result.success(null)
            }
            "setTrackingAllowed" -> {
                val allowed = call.argument<Boolean>("allowed")
                    ?: return result.error("bad_args", "setTrackingAllowed needs a bool", null)
                SnagAds.setTrackingAllowed(allowed)
                result.success(null)
            }
            "isTrackingAllowed" -> result.success(SnagAds.isTrackingAllowed)
            "trackingAuthorizationDidChange" -> result.success(null) // iOS only
            else -> result.notImplemented()
        }
    }
}
