/// In-app support and engagement for Flutter subscription apps: a thin wrapper around the native Snag iOS and
/// Android SDKs, so the messenger, help center, cancel flow and in-app messages are the native screens.
///
/// ```dart
/// await Snag.configure('pk_live_…');
/// await Snag.identify(user.id, userHash: user.snagHash, traits: SnagTraits(email: user.email));
/// Snag.track('session_completed', {'minutes': 10});
/// Snag.presentMessenger();
/// ```
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;

import 'src/messages.g.dart';
import 'src/models.dart';

export 'src/models.dart';

/// Every method is static. Calls that talk to Snag's servers return a Future that completes with an error
/// ([PlatformException]) when they fail; fire-and-forget calls ([track], [presentMessenger], …) never throw.
abstract final class Snag {
  static SnagHostApi _host = SnagHostApi();
  static final _Receiver _receiver = _Receiver();
  static bool _receiverSetUp = false;

  static final StreamController<SnagUser> _userChanges = StreamController.broadcast();
  static final StreamController<int> _unreadChanges = StreamController.broadcast();

  /// The native listener is registered only while this stream has listeners.
  static final StreamController<Map<String, Object?>> _flagsChanges = StreamController.broadcast(
    onListen: () {
      _ensureReceiver();
      _quiet(_host.setFlagsListening(true));
    },
    onCancel: () => _quiet(_host.setFlagsListening(false)),
  );

  static void Function(String url)? _onDeepLink;
  static void Function(String? placement)? _onPaywallRequested;
  static void Function(SnagNotification notification)? _onNotificationOpened;
  static Future<bool> Function(SnagOfferPurchase purchase)? _purchaseHandler;
  static FutureOr<bool> Function(SnagReferralReward reward)? _onCustomReward;

  /// Referrals: the user's invite link and code, invite codes from friends, and rewards.
  static const SnagReferrals referrals = SnagReferrals._();

  /// Replaces the native bridge (tests).
  @visibleForTesting
  static void debugSetHostApi(SnagHostApi api) => _host = api;

  /// Clears handlers and the bridge (tests).
  @visibleForTesting
  static void debugReset() {
    _host = SnagHostApi();
    _onDeepLink = null;
    _onPaywallRequested = null;
    _onNotificationOpened = null;
    _purchaseHandler = null;
    _onCustomReward = null;
  }

  static void _ensureReceiver() {
    if (_receiverSetUp) return;
    _receiverSetUp = true;
    SnagFlutterApi.setUp(_receiver);
  }

  // --- setup --------------------------------------------------------------------------------------------------

  /// Starts the SDK and opens a session for the current (anonymous or remembered) user. Call once, early, with
  /// your public SDK key (Settings → SDK keys). Never ship a secret key (`sk_…`).
  static Future<void> configure(String appKey, {SnagOptions options = const SnagOptions()}) async {
    if (!appKey.startsWith('pk_')) {
      throw ArgumentError.value(appKey.length > 6 ? '${appKey.substring(0, 6)}…' : appKey, 'appKey',
          'Snag.configure needs a public SDK key (pk_…). Never ship a secret key (sk_…) in an app.');
    }
    _ensureReceiver();
    await _host.configure(appKey, options.toData());
    await _syncHandlers();
  }

  static Future<bool> get isConfigured => _host.isConfigured();

  /// Version of the native SDK this app runs (iOS or Android).
  static Future<String> get nativeSdkVersion => _host.nativeSdkVersion();

  // --- identity -----------------------------------------------------------------------------------------------

  /// Links this device to your user. `userHash` is HMAC-SHA256(identity secret, userId), computed on your server.
  static Future<SnagUser> identify(String userId, {String? userHash, SnagTraits? traits}) async =>
      SnagUser.fromData(await _host.identify(userId, userHash, traits?.toData()));

  static Future<SnagUser> setTraits(SnagTraits traits) async => SnagUser.fromData(await _host.setTraits(traits.toData()));

  /// Sets custom attributes. A null value deletes the attribute.
  static Future<SnagUser> setAttributes(Map<String, Object?> attributes) =>
      setTraits(SnagTraits(attributes: attributes));

  /// Signs out: flushes events, stops push for this user and starts a fresh anonymous session.
  static Future<void> logout() => _host.logout();

  /// Erases this user's data in Snag (GDPR) and drops their queued events, then starts a fresh anonymous session.
  /// Throws, changing nothing, if Snag can't be reached; call it again.
  static Future<void> deleteUser() => _host.deleteUser();

  static Future<SnagUser?> get currentUser async {
    final d = await _host.currentUser();
    return d == null ? null : SnagUser.fromData(d);
  }

  /// The current user's store account token (null until a session opens). See [SnagUser.appAccountToken].
  static Future<String?> get appAccountToken => _host.appAccountToken();

  /// Emits when the session's user changes (identify, logout, profile updates from the server).
  static Stream<SnagUser> get userChanges {
    _ensureReceiver();
    return _userChanges.stream;
  }

  // --- consent ------------------------------------------------------------------------------------------------

  /// Turns analytics and ads data on or off for this user, for your consent screen. The choice is remembered across
  /// launches (per install; logout doesn't reset it).
  ///
  /// Off stops events (`track`, screens, onboarding, paywalls, levels, `app_opened`), ad revenue, attribution,
  /// iOS conversion values and the `snag_flutter_ads` ad context, and deletes events still waiting to be sent.
  /// Support chat, in-app messages, offers, referrals, feature flags, push and purchase status keep working. It
  /// doesn't delete what Snag already has: use [deleteUser] for that.
  ///
  /// To collect nothing until the user agrees, configure with `SnagOptions(analyticsEnabled: false)` and call
  /// `setAnalyticsEnabled(true)` when they do.
  static Future<void> setAnalyticsEnabled(bool enabled) => _host.setAnalyticsEnabled(enabled);

  /// Whether analytics and ads data is being collected. False before [configure].
  static Future<bool> get isAnalyticsEnabled => _host.isAnalyticsEnabled();

  // --- events -------------------------------------------------------------------------------------------------

  /// Records an event for segments and workflows. Queued on disk and sent in batches.
  static void track(String name, [Map<String, Object?> properties = const {}]) =>
      _quiet(_host.track(name, properties));

  /// Sends queued events now.
  static Future<void> flush() => _host.flush();

  // --- product analytics --------------------------------------------------------------------------------------
  // Screens, onboarding and paywalls, for the dashboard's funnels, retention and paywall reports. Each call is an
  // event with a fixed name, so it also works in segments and workflow triggers.

  /// Records a screen view (`screen_viewed`).
  static void screen(String name, [Map<String, Object?> properties = const {}]) =>
      _quiet(_host.screen(name, properties));

  /// Records reaching an onboarding step (`onboarding_step`). [index] orders the steps in reports (1 = first).
  static void onboardingStep(String step, {required int index}) => _quiet(_host.onboardingStep(step, index));

  /// Records finishing onboarding (`onboarding_completed`). The funnel's "onboarding done" step.
  static void onboardingCompleted() => _quiet(_host.onboardingCompleted());

  /// Records a paywall being shown (`paywall_viewed`). [paywall] names the design, [placement] where it was shown.
  static void paywallViewed(String paywall, {String? placement}) => _quiet(_host.paywallViewed(paywall, placement));

  /// Records a paywall closing (`paywall_closed`), with the seconds since [paywallViewed] for the same paywall
  /// (measured natively).
  static void paywallClosed(String paywall, SnagPaywallOutcome outcome, {String? productId, String? placement}) =>
      _quiet(_host.paywallClosed(paywall, PaywallOutcomeData.values[outcome.index], productId, placement));

  /// Records a successful "Restore purchases" (`purchase_restored`). Purchases themselves come from the stores.
  static void purchaseRestored({String? productId}) => _quiet(_host.purchaseRestored(productId));

  // --- games --------------------------------------------------------------------------------------------------
  // Levels and the tutorial, for the dashboard's game reports. The native SDK counts the attempts and measures the
  // time, so a game only says what happened: `attempt` goes up each time the same level is started and survives a
  // relaunch; each start gets at most one ending; `duration_s` leaves out the background and time between
  // [levelPaused] and [levelResumed]. Going to the background isn't a quit: if the app is killed mid-level,
  // `level_quit` is sent on the next launch. Levels are numbered from 1.

  /// Records starting a level (`level_started`). Call it again for each retry.
  static void levelStarted(int level) => _quiet(_host.levelStarted(level));

  /// Records finishing the level (`level_completed`). Ignored, with a warning, unless that level was started.
  static void levelCompleted(int level, {int? score}) => _quiet(_host.levelCompleted(level, score));

  /// Records losing the level (`level_failed`). [reason] is a short name such as `time_up`.
  static void levelFailed(int level, {String? reason}) => _quiet(_host.levelFailed(level, reason));

  /// Records leaving the level before it ended (`level_quit`), for example from a pause menu.
  static void levelQuit(int level) => _quiet(_host.levelQuit(level));

  /// Stops the level's clock (a pause menu, an ad). Backgrounding the app does this on its own.
  static void levelPaused() => _quiet(_host.levelPaused());

  /// Starts the level's clock again.
  static void levelResumed() => _quiet(_host.levelResumed());

  /// Records finishing the tutorial (`tutorial_completed`), with how long it took if you measured it.
  static void tutorialCompleted({double? seconds}) => _quiet(_host.tutorialCompleted(seconds));

  // --- attribution ------------------------------------------------------------------------------------------

  /// Passes your attribution provider's result (AppsFlyer, Adjust, Branch, or your own
  /// [SnagAttributionProvider.custom] keys) to Snag, so the dashboard can show which ad network and campaign brought
  /// each user. Call it from the provider's callback with the payload as is, before or after [configure] opens a
  /// session.
  ///
  /// The native SDK sends each distinct payload once per install (AppsFlyer and Adjust call back on every launch;
  /// repeats are skipped), keeps it for a later launch if the network fails, and drops payloads over 16 KB.
  /// [DateTime]s become ISO 8601 strings and other values that aren't JSON become strings. Fire-and-forget: never
  /// throws.
  static void setAttribution(Map<String, dynamic> data, {required SnagAttributionProvider provider}) {
    final Map<String, Object?> payload;
    try {
      payload = {for (final e in data.entries) e.key: _jsonSafe(e.value, 0)};
    } catch (e) {
      _log(e);
      return;
    }
    _quiet(_host.setAttribution(payload, provider.wireValue));
  }

  /// Channel- and JSON-safe copy of an attribution value.
  static Object? _jsonSafe(Object? v, int depth) {
    if (v == null || v is bool || v is String || v is int) return v;
    if (v is double) return v.isFinite ? v : null;
    if (v is DateTime) return v.toUtc().toIso8601String();
    if (depth > 20) return v.toString();
    if (v is Map) return {for (final e in v.entries) e.key.toString(): _jsonSafe(e.value, depth + 1)};
    if (v is Iterable) return [for (final x in v) _jsonSafe(x, depth + 1)];
    return v.toString();
  }

  // --- ad revenue -------------------------------------------------------------------------------------------

  /// Records what one ad impression earned (reserved event `snag_ad_revenue`), so the dashboard shows ad revenue
  /// next to subscriptions and in-app purchases. Call it from your ad SDK's paid event; for google_mobile_ads'
  /// `onPaidEvent` (which gives micros) use [trackAdRevenueMicros].
  ///
  /// [value] is a [num] or a decimal [String] in major units of [currency] (e.g. `0.000123` USD); it's sent as a plain
  /// decimal string (numbers rounded to 10 decimal places). [precision] is a [SnagAdRevenuePrecision], google_mobile_ads'
  /// `PrecisionType`, or AdMob's number (0 unknown, 1 estimated, 2 publisher provided, 3 precise); default unknown.
  /// [format] is `rewarded`, `interstitial`, `banner`, `app_open`, `native`, `rewarded_interstitial` or your own.
  /// Ignored, with a log line, unless value > 0 and [currency] is set. Fire-and-forget: never throws.
  static void trackAdRevenue({
    required Object value,
    required String currency,
    Object? precision,
    String network = 'admob',
    required String format,
    String? adUnitId,
    String? placement,
  }) {
    final amount = adRevenueValue(value);
    if (amount == null) {
      _log('trackAdRevenue: value must be a number > 0 in major currency units (got $value); ignored');
      return;
    }
    _sendAdRevenue(amount, currency, precision, network, format, adUnitId, placement);
  }

  /// [trackAdRevenue] from a value in micros, as google_mobile_ads' `onPaidEvent` gives it:
  ///
  /// ```dart
  /// onPaidEvent: (ad, valueMicros, precision, currencyCode) => Snag.trackAdRevenueMicros(
  ///     valueMicros: valueMicros, currency: currencyCode, precision: precision, format: 'rewarded',
  ///     adUnitId: ad.adUnitId),
  /// ```
  ///
  /// The micros are converted exactly (1234 micros is sent as `0.001234`).
  static void trackAdRevenueMicros({
    required num valueMicros,
    required String currency,
    Object? precision,
    String network = 'admob',
    required String format,
    String? adUnitId,
    String? placement,
  }) {
    final amount = adRevenueValueFromMicros(valueMicros);
    if (amount == null) {
      _log('trackAdRevenueMicros: valueMicros must be > 0 (got $valueMicros); ignored');
      return;
    }
    _sendAdRevenue(amount, currency, precision, network, format, adUnitId, placement);
  }

  static void _sendAdRevenue(String amount, String currency, Object? precision, String network, String format,
      String? adUnitId, String? placement) {
    final cur = currency.trim().toUpperCase();
    if (cur.isEmpty) {
      _log('trackAdRevenue: currency is blank; ignored');
      return;
    }
    final net = network.trim().isEmpty ? 'admob' : network.trim();
    final unit = adUnitId?.trim() ?? '';
    final place = placement?.trim() ?? '';
    _quiet(_host.trackAdRevenue(amount, cur, _adRevenuePrecision(precision).wireValue, net, format.trim(),
        unit.isEmpty ? null : unit, place.isEmpty ? null : place));
  }

  static SnagAdRevenuePrecision _adRevenuePrecision(Object? p) {
    if (p is SnagAdRevenuePrecision) return p;
    if (p is Enum) {
      for (final v in SnagAdRevenuePrecision.values) {
        if (v.name == p.name) return v;
      }
    }
    if (p is int) {
      const byAdMob = [
        SnagAdRevenuePrecision.unknown,
        SnagAdRevenuePrecision.estimated,
        SnagAdRevenuePrecision.publisherProvided,
        SnagAdRevenuePrecision.precise,
      ];
      if (p >= 0 && p < byAdMob.length) return byAdMob[p];
    }
    if (p is String) {
      for (final v in SnagAdRevenuePrecision.values) {
        if (v.wireValue == p) return v;
      }
    }
    return SnagAdRevenuePrecision.unknown;
  }

  /// An ad revenue amount as a plain decimal string (`0.000123`, never exponent notation), or null unless it's a
  /// finite number > 0. Numbers are rounded to 10 decimal places; strings must be plain decimals.
  @visibleForTesting
  static String? adRevenueValue(Object value) {
    String s;
    if (value is num) {
      if (!value.isFinite || value <= 0 || value >= 1e15) return null;
      s = value.toDouble().toStringAsFixed(10);
    } else if (value is String) {
      s = value.trim();
      if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(s)) return null;
    } else {
      return null;
    }
    return _trimDecimal(s);
  }

  /// Micros → major units, exactly: the decimal point moves six places left in the digits, not in floating point.
  @visibleForTesting
  static String? adRevenueValueFromMicros(num valueMicros) {
    if (!valueMicros.isFinite || valueMicros <= 0 || valueMicros >= 1e18) return null;
    // Whole micros as an exact integer string; a fraction of a micro (rare) keeps 4 more digits.
    final micros = valueMicros == valueMicros.roundToDouble()
        ? valueMicros.round().toString()
        : valueMicros.toDouble().toStringAsFixed(4);
    final dot = micros.indexOf('.');
    final whole = dot < 0 ? micros : micros.substring(0, dot);
    final frac = dot < 0 ? '' : micros.substring(dot + 1);
    final padded = whole.padLeft(7, '0');
    final cut = padded.length - 6;
    return _trimDecimal('${padded.substring(0, cut)}.${padded.substring(cut)}$frac');
  }

  static String? _trimDecimal(String s) {
    var t = s.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (t.contains('.')) t = t.replaceFirst(RegExp(r'\.?0+$'), '');
    return RegExp(r'[1-9]').hasMatch(t) ? t : null;
  }

  // --- feature flags and remote config ----------------------------------------------------------------------
  // Values come from the native SDK's on-device cache (the last fetch, kept across launches), so reads never wait for
  // the network and never throw: before the first fetch ever completes, for unknown keys, and when the cached value's
  // type doesn't match the default's, they return the default. Snag fetches when a session opens, after identify and
  // logout (one user's values never reach another), and on foreground once the server's refresh interval has passed.
  // The first read of each key per session that returns a cached value records `snag_flag_exposed`
  // ({flag, variant}), so experiments can group by variant.

  /// A feature flag (a `bool` flag): the cached value, or [defaultValue].
  ///
  /// ```dart
  /// if (await Snag.flag('new_onboarding', defaultValue: false)) showNewOnboarding();
  /// ```
  static Future<bool> flag(String key, {required bool defaultValue}) =>
      _readFlag(_host.flag(key, defaultValue), defaultValue);

  /// A remote config value: the cached value when its type matches [defaultValue]'s, else [defaultValue]. [T] is
  /// `String`, `int`, `double` or `bool` (others throw an [ArgumentError]). Integral numbers match an `int` default;
  /// any number matches a `double` default, so pass `3.0` when the value may have a fraction.
  ///
  /// ```dart
  /// final title = await Snag.config('paywall_copy', 'Start your free trial');
  /// final freeLessons = await Snag.config('free_lessons', 3);
  /// ```
  static Future<T> config<T>(String key, T defaultValue) async {
    final Future<Object?> value = switch (defaultValue) {
      final bool d => _host.flag(key, d),
      final int d => _host.configInt(key, d),
      final double d => _host.configDouble(key, d),
      final String d => _host.configString(key, d),
      _ => throw ArgumentError.value(defaultValue, 'defaultValue',
          'Snag.config takes a String, int, double or bool default; use configJson for JSON values'),
    };
    return _readFlag(value.then((v) => v as T), defaultValue);
  }

  /// A `json` remote config value: a `Map<String, Object?>` or `List<Object?>` (nested values are JSON types), or
  /// null when the key isn't cached or isn't a JSON object or array.
  ///
  /// ```dart
  /// final plans = await Snag.configJson('paywall_plans') as Map<String, Object?>?;
  /// ```
  static Future<Object?> configJson(String key) async {
    try {
      return _jsonValue(await _host.configJson(key));
    } catch (e) {
      _log(e);
      return null;
    }
  }

  /// The variant the user was served for [key] (`on`, `off`, `v2`, `override`, `default`, …), or null when it isn't
  /// cached.
  static Future<String?> flagVariant(String key) => _readFlag(_host.flagVariant(key), null);

  /// Every cached flag and config value by key. Doesn't record exposures. Empty before the first fetch.
  static Future<Map<String, Object?>> flags() async {
    try {
      return _jsonMap(await _host.flags());
    } catch (e) {
      _log(e);
      return {};
    }
  }

  /// Fetches flags now and completes with every value. Fails with a [PlatformException] when the fetch fails (the
  /// cached values stay in place). Snag also fetches on its own; call this only when you need fresh values right away.
  static Future<Map<String, Object?>> refreshFlags() async => _jsonMap(await _host.refreshFlags());

  /// Emits every value whenever a fetch changes them (including the first fetch after install or a user change).
  /// Not emitted for the values loaded from the device at launch. The native listener is registered while this
  /// stream has listeners.
  ///
  /// ```dart
  /// _flagsSub = Snag.flagsChanged.listen((flags) => setState(() {}));
  /// ```
  static Stream<Map<String, Object?>> get flagsChanged => _flagsChanges.stream;

  static Future<T> _readFlag<T>(Future<T> read, T defaultValue) async {
    try {
      return await read;
    } catch (e) {
      _log(e);
      return defaultValue;
    }
  }

  /// The codec decodes nested maps as `Map<Object?, Object?>`; JSON values get `Map<String, Object?>` all the way down.
  static Object? _jsonValue(Object? v) => switch (v) {
        final Map<Object?, Object?> m => _jsonMap(m),
        final List<Object?> l => [for (final x in l) _jsonValue(x)],
        _ => v,
      };

  static Map<String, Object?> _jsonMap(Map<Object?, Object?> m) =>
      {for (final e in m.entries) e.key.toString(): _jsonValue(e.value)};

  // --- push ---------------------------------------------------------------------------------------------------

  /// Android: the FCM registration token. iOS: the APNs device token as hex (e.g. `FirebaseMessaging.instance.getAPNSToken()`).
  static void setPushToken(String token) => _quiet(_host.setPushToken(token));

  /// True if a push payload (the `data` of a FirebaseMessaging `RemoteMessage`, or APNs `userInfo`) is Snag's.
  static bool isSnagNotification(Map<String, Object?> data) => data.containsKey('snag');

  /// Call when the user taps a notification (e.g. `FirebaseMessaging.onMessageOpenedApp`). Records the open and
  /// routes it: the messenger for replies, the deep link, or [onNotificationOpened]. Returns false for
  /// notifications that aren't Snag's. On Android, taps on Snag's own notifications are handled automatically.
  static Future<bool> handleNotification(Map<String, Object?> data) async {
    if (!isSnagNotification(data)) return false;
    return _host.handleNotification(data);
  }

  /// Android: call from `FirebaseMessaging.onMessage` to show a Snag notification while the app is open (the system
  /// shows it in the background). iOS: returns whether it's Snag's; present it from your notification delegate.
  static Future<bool> handleRemoteMessage(Map<String, Object?> data, {String? title, String? body, String? imageUrl}) async {
    if (!isSnagNotification(data)) return false;
    return _host.handleRemoteMessage(data, title, body, imageUrl);
  }

  /// Route opened Snag notifications yourself. While set, Snag doesn't open the messenger or deep links for them.
  static set onNotificationOpened(void Function(SnagNotification notification)? handler) {
    _onNotificationOpened = handler;
    unawaited(_syncHandlers());
  }

  /// When true (default), tapping a reply notification opens the messenger at that conversation.
  static Future<void> setOpensMessengerForReplies(bool value) => _host.setOpensMessengerForReplies(value);

  // --- messenger ----------------------------------------------------------------------------------------------

  static Future<int> get unreadCount => _host.unreadCount();

  /// Emits the unread message count whenever it changes. Use it for a badge.
  static Stream<int> get unreadCountChanges {
    _ensureReceiver();
    return _unreadChanges.stream;
  }

  /// Messenger appearance; overrides the colors set in the dashboard.
  static Future<void> setTheme(SnagTheme theme) => _host.setTheme(theme.toData());

  static void presentMessenger({String? conversationId, bool startNewConversation = false}) =>
      _quiet(_host.presentMessenger(conversationId, startNewConversation));

  static void presentHelpCenter() => _quiet(_host.presentHelpCenter());

  static void presentArticle(String id) => _quiet(_host.presentArticle(id));

  /// Opens the Feedback screen, where users post ideas and vote on them. Does nothing (and logs) when Feedback is
  /// off for the app.
  static void presentFeedback() => _quiet(_host.presentFeedback());

  // --- in-app messages ----------------------------------------------------------------------------------------

  /// Hold in-app messages (e.g. during onboarding or checkout). Waiting messages show once you resume.
  static Future<void> setInAppMessagesPaused(bool paused) => _host.setInAppMessagesPaused(paused);

  /// Fetch in-app messages now (they're also fetched on launch, on foreground and live while the app is open).
  static void checkForInAppMessages() => _quiet(_host.checkForInAppMessages());

  /// Handle links from in-app messages and notifications yourself (e.g. with go_router). While set, Snag never
  /// opens links on its own.
  static set onDeepLink(void Function(String url)? handler) {
    _onDeepLink = handler;
    unawaited(_syncHandlers());
  }

  /// Open your paywall (Superwall, RevenueCat Paywalls, your own) for the dashboard's placement.
  static set onPaywallRequested(void Function(String? placement)? handler) {
    _onPaywallRequested = handler;
    unawaited(_syncHandlers());
  }

  // --- retention ----------------------------------------------------------------------------------------------

  /// The cancel-intent flow for your "Cancel subscription" button: survey, then offer, pause, chat or article,
  /// then the store's subscription settings.
  static Future<SnagCancelFlowResult> presentCancelFlow() async =>
      SnagCancelFlowResult.values[(await _host.presentCancelFlow()).index];

  /// Redeems an offer by id or key: StoreKit 2 / Google Play Billing by default, or [purchaseHandler]. Completes
  /// with true if the user bought it, false if they cancelled.
  static Future<bool> redeemOffer(String idOrKey) => _host.redeemOffer(idOrKey);

  /// Reports this user's current store purchases to Snag now (already-reported ones are skipped).
  static Future<void> syncPurchases() => _host.syncPurchases();

  /// Reports a purchase your app just made with its own store code, so Snag links it to the current user right away
  /// instead of at the next session start. Call it once the purchase has completed (not while it is pending).
  ///
  /// On iOS [productId] is enough: Snag reads the App Store's latest transaction for that product. On Android also
  /// pass the Google Play [purchaseToken] (and [orderId] if you have it).
  ///
  /// Snag never finishes, acknowledges or consumes the purchase: your app does. Throws if it couldn't be reported
  /// yet; the next sync tries again.
  static Future<void> reportPurchase({required String productId, String? purchaseToken, String? orderId}) =>
      _host.reportPurchase(productId, purchaseToken, orderId);

  /// Buy offers through your own stack (RevenueCat, …) instead of Snag's store call. Return true when the purchase
  /// completed.
  static set purchaseHandler(Future<bool> Function(SnagOfferPurchase purchase)? handler) {
    _purchaseHandler = handler;
    unawaited(_syncHandlers());
  }

  // --- internals ----------------------------------------------------------------------------------------------

  static Future<void> _syncHandlers() async {
    try {
      await _host.setHandlers(
        _onDeepLink != null,
        _onPaywallRequested != null,
        _onNotificationOpened != null,
        _purchaseHandler != null,
        _onCustomReward != null,
      );
    } catch (e) {
      _log(e);
    }
  }

  static void _log(Object e) => debugPrint('[Snag] $e');

  /// Fire-and-forget: errors are logged, never thrown.
  static void _quiet(Future<void> f) => unawaited(f.then<void>((_) {}, onError: (Object e) => _log(e)));
}

/// Referrals, reached through [Snag.referrals] (dashboard: Acquire → Referrals).
///
/// ```dart
/// final info = await Snag.referrals.info();          // link, code, counts, rewards
/// Snag.referrals.presentSheet();                     // native sheet: Share/Copy, rewards, "Have an invite code?"
/// appLinks.uriLinkStream.listen(Snag.referrals.handle); // https://snag.cx/r/CODE, ?snag_ref=CODE, snag://referrals
/// Snag.referrals.onCustomReward = (reward) async => grantPremium(reward.value);
/// ```
final class SnagReferrals {
  const SnagReferrals._();

  /// The user's link, counts and rewards. Snag creates the user's code the first time this is called while the
  /// program is on.
  Future<SnagReferralInfo> info() async => SnagReferralInfo.fromData(await Snag._host.referralInfo());

  /// Claims an invite code for the current user. The code is trimmed and uppercased; an empty code fails with
  /// `invalid_code`. A rejected claim is a result ([SnagReferralClaimResult.isRejected]), not an error. A result
  /// with a reward shows nothing by itself: call [redeem].
  Future<SnagReferralClaimResult> claim(String code, {SnagReferralSource source = SnagReferralSource.manual}) async =>
      SnagReferralClaimResult.fromData(
          await Snag._host.claimReferral(code, ReferralSourceData.values[source.index]));

  /// Call from your link handler with a [Uri] or [String]. Completes with true when it's a Snag referral link, and
  /// then claims its code in the background (`https://snag.cx/r/{code}`, any URL with `snag_ref={code}`,
  /// `snag://referrals?code={code}`) or opens the referral sheet (`snag://referrals`). Claim failures are logged,
  /// not thrown. Completes with false for other links (and when the native call fails).
  Future<bool> handle(Object link) async {
    final String url;
    if (link is Uri) {
      url = link.toString();
    } else if (link is String) {
      url = link;
    } else {
      throw ArgumentError.value(link, 'link', 'Expected a Uri or a String');
    }
    try {
      return await Snag._host.handleReferralLink(url);
    } catch (e) {
      Snag._log(e);
      return false;
    }
  }

  /// Opens the system share sheet with the program's share text (or the link). Does nothing, with a log line, when
  /// the program is off. Never throws.
  void share() => Snag._quiet(Snag._host.shareReferral());

  /// Hands [reward] over and reports it as redeemed: `offer_code` opens the store's redeem page with the code
  /// filled in, `offer` runs the offer purchase (as [Snag.redeemOffer]), `custom` calls [onCustomReward]. Completes
  /// with true when it was handed over; false for rewards that aren't redeemable (still waiting for a code, already
  /// redeemed). Fails with a [PlatformException] when the offer purchase fails.
  Future<bool> redeem(SnagReferralReward reward) => Snag._host.redeemReferralReward(reward.toData());

  /// Reports that the user saw [reward] (the native sheet does this itself). Only `ready` rewards are reported.
  void markShown(SnagReferralReward reward) => Snag._quiet(Snag._host.markReferralRewardShown(reward.toData()));

  /// Presents the native referral sheet: the user's link and code with Share and Copy, both rewards, invite counts,
  /// a "Have an invite code?" field and the user's rewards with Redeem buttons.
  void presentSheet() => Snag._quiet(Snag._host.presentReferralSheet());

  /// Grants `custom` rewards (the dashboard's value is in [SnagReferralReward.value]). Return true when granted;
  /// Snag then reports the reward as redeemed. Called for [redeem] and for the sheet's Redeem button, after the
  /// reward is reserved on Snag's servers, so once per reward; key what you grant on the reward's id all the same.
  set onCustomReward(FutureOr<bool> Function(SnagReferralReward reward)? handler) {
    Snag._onCustomReward = handler;
    Snag._ensureReceiver();
    unawaited(Snag._syncHandlers());
  }

  FutureOr<bool> Function(SnagReferralReward reward)? get onCustomReward => Snag._onCustomReward;
}

class _Receiver implements SnagFlutterApi {
  @override
  void onUserChange(UserData user) => Snag._userChanges.add(SnagUser.fromData(user));

  @override
  void onUnreadCountChange(int count) => Snag._unreadChanges.add(count);

  @override
  void onNotificationOpened(NotificationData notification) =>
      Snag._onNotificationOpened?.call(SnagNotification.fromData(notification));

  @override
  void onFlagsChanged(Map<String, Object?> flags) => Snag._flagsChanges.add(Snag._jsonMap(flags));

  @override
  void onDeepLink(String url) => Snag._onDeepLink?.call(url);

  @override
  void onPaywallRequested(String? placement) => Snag._onPaywallRequested?.call(placement);

  @override
  Future<bool> purchase(OfferPurchaseData purchase) async {
    final handler = Snag._purchaseHandler;
    if (handler == null) return false;
    return handler(SnagOfferPurchase.fromData(purchase));
  }

  @override
  Future<bool> onCustomReward(ReferralRewardData reward) async {
    final handler = Snag._onCustomReward;
    if (handler == null) return false;
    try {
      return await handler(SnagReferralReward.fromData(reward));
    } catch (e) {
      Snag._log('onCustomReward threw: $e');
      return false;
    }
  }
}
