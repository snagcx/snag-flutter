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

  /// Erases this user's data in Snag (GDPR), then starts a fresh anonymous session. Android only for now; on iOS
  /// this throws a [PlatformException] with code `unsupported`.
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
  /// Snag then reports the reward as redeemed. Called for [redeem] and for the sheet's Redeem button.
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
