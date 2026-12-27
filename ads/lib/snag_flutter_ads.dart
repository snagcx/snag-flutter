/// SnagAds for Flutter (backend docs/AD_ATTRIBUTION.md §9.4).
///
/// A separate package from `snag_flutter` because it collects advertising identifiers: on iOS it adds SnagAds'
/// privacy manifest (tracking), on Android the `AD_ID` permission. Add it only if you forward events to Meta.
library;

import 'package:flutter/services.dart';

/// Sends the device's ad context so Snag can forward installs, trials and purchases to Meta from its servers.
///
/// Call [enable] after `Snag.configure`. Snag never shows the iOS tracking prompt: show it yourself, then call
/// [trackingAuthorizationDidChange]. Only people who allow ad tracking are forwarded.
class SnagAds {
  SnagAds._();

  static const MethodChannel _channel = MethodChannel('cx.snag.flutter/ads');

  /// Starts sending the ad context after each session opens. Idempotent.
  static Future<void> enable() => _channel.invokeMethod<void>('enable');

  /// Your in-app "don't track me" setting. Persisted; default true.
  static Future<void> setTrackingAllowed(bool allowed) =>
      _channel.invokeMethod<void>('setTrackingAllowed', {'allowed': allowed});

  /// The value set with [setTrackingAllowed] (default true).
  static Future<bool> get isTrackingAllowed async =>
      await _channel.invokeMethod<bool>('isTrackingAllowed') ?? true;

  /// iOS: call after your app showed the App Tracking Transparency prompt and the user answered. Does nothing on
  /// Android.
  static Future<void> trackingAuthorizationDidChange() =>
      _channel.invokeMethod<void>('trackingAuthorizationDidChange');
}
