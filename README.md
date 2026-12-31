# Snag Flutter SDK

In-app support and engagement for subscription apps, for Flutter. It's a thin bridge over the native
[iOS](https://github.com/snagcx/snag-ios) and [Android](https://github.com/snagcx/snag-android) SDKs, so the messenger, help center, in-app messages and cancel
flow are the same native screens.

iOS 15+ (Swift Package Manager) · Android 8.0+ (minSdk 26).

## Install

```yaml
# pubspec.yaml
dependencies:
  snag_flutter:
    git:
      url: https://github.com/snagcx/snag-flutter.git
      ref: 0.2.20
```

- **Android:** set `minSdk = 26` in `android/app/build.gradle.kts`. The native SDK ships inside the plugin, so you
  don't need any extra repositories.
- **iOS:** the plugin needs Swift Package Manager (`flutter config --enable-swift-package-manager`). It has no podspec,
  so Flutter reports an error in apps that use CocoaPods.

## Quickstart

```dart
import 'package:snag_flutter/snag_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Snag.configure('pk_live_…');   // public SDK key from Settings → API keys
  runApp(const MyApp());
}

// After your user logs in
await Snag.identify(user.id,
    userHash: user.snagHash,           // HMAC-SHA256(identity secret, user.id), computed on your server
    traits: SnagTraits(email: user.email, name: user.name, attributes: {'plan': 'annual'}));

// Track what matters for segments and workflows (fire-and-forget)
Snag.track('session_completed', {'minutes': 10});

// On logout
await Snag.logout();
```

Calls that talk to Snag's servers return a `Future` that throws a `PlatformException` when they fail. The error
`code` is one of `not_configured`, `network`, `invalid_event_name`, `decoding`, or the API's own error code.
Fire-and-forget calls (`track`, `present…`, `checkForInAppMessages`) never throw; failures are logged instead.

### Messenger

```dart
Snag.presentMessenger();                       // or (conversationId: 'cv_…') / (startNewConversation: true)
Snag.presentHelpCenter();
Snag.presentArticle('ar_…');

// Unread badge
Snag.unreadCountChanges.listen((n) => setState(() => unread = n));

// Appearance (defaults come from the dashboard)
await Snag.setTheme(const SnagTheme(primary: Color(0xFF4F46E5)));
```

### Feedback

One screen where users suggest features and vote on them, see known issues and report a problem. Switch it on in
the dashboard (Feedback); while it is off the call does nothing but log.

```dart
Snag.presentFeedback();
```

The messenger home shows a "Feedback" row too. Problem reports become conversations, so replies arrive in the
messenger.

### In-app messages, offers and cancel flow

In-app messages from workflows and broadcasts show automatically.

```dart
Snag.onPaywallRequested = (placement) => showPaywall(placement ?? 'default');
Snag.onDeepLink = (url) => router.go(url);
await Snag.setInAppMessagesPaused(true);       // e.g. during onboarding

// "Cancel subscription" button: survey → offer / pause / chat / article → store subscription settings
final result = await Snag.presentCancelFlow(); // saved, paused, chatting, proceededToCancel, dismissed
```

By default, offers are bought with StoreKit or Google Play Billing directly. If you buy through RevenueCat or your
own purchase code, set a handler, buy the offer, and return whether it went through:

```dart
Snag.purchaseHandler = (p) async {
  // p.offer.productId, p.offer.iosOfferId / androidBasePlanId / androidOfferId,
  // p.accountToken (StoreKit appAccountToken / Play obfuscatedAccountId), p.signature (iOS promo offers)
  return await myStore.buy(p);
};
```

If your app sells with its own store code (`in_app_purchase`, …), report each completed purchase so Snag links it
to the current user right away instead of at the next session start:

```dart
await Snag.reportPurchase(
  productId: purchase.productID,
  purchaseToken: googlePlayPurchaseToken, // Android (Google Play); not needed on iOS
  orderId: googlePlayOrderId,             // Android, optional
);
```

On iOS Snag reads the App Store's latest transaction for the product. Snag never finishes, acknowledges or consumes
a purchase: your app does. The call throws if the purchase couldn't be reported yet; the next sync tries again.

### Referrals

Each user gets an invite code and link (`https://snag.cx/r/{code}`); friends who join with it, and the user when
they qualify, get the rewards you set in the dashboard (Acquire → Referrals).

```dart
// Native sheet: link and code with Share/Copy, both rewards, invite counts, "Have an invite code?", Redeem buttons
Snag.referrals.presentSheet();

// Or build your own screen
final info = await Snag.referrals.info();       // enabled, code, url, shareText, invited, qualified, rewards
Snag.referrals.share();                          // system share sheet with the share text (or the link)
final res = await Snag.referrals.claim('k7xq2mpa'); // trimmed + uppercased; res.isRejected / rejectReason / reward
if (res.reward case final r?) await Snag.referrals.redeem(r);
for (final r in info.rewards.where((r) => r.isRedeemable)) {
  Snag.referrals.markShown(r);                   // the native sheet does this itself
}
await Snag.referrals.redeem(reward);             // offer_code → store redeem page; offer → store purchase; custom → below

// `custom` rewards are yours to grant. Return true (or a Future of true) when granted; Snag reports it as redeemed.
Snag.referrals.onCustomReward = (reward) async => await grantCoins(int.parse(reward.value ?? '0'));
```

**Links.** Pass every incoming link to `Snag.referrals.handle`, which takes a `Uri` or a `String` and completes with
true when it was a Snag referral link (`https://snag.cx/r/{code}`, any URL with `snag_ref={code}`,
`snag://referrals?code={code}` claim the code in the background; `snag://referrals` opens the sheet). With
[`app_links`](https://pub.dev/packages/app_links):

```dart
final appLinks = AppLinks();
appLinks.uriLinkStream.listen((uri) async {     // includes the link that launched the app
  if (await Snag.referrals.handle(uri)) return;
  router.go(uri.toString());                     // your own links
});
```

`uni_links` (`uriLinkStream`, `getInitialUri()`) or a `MethodChannel` from your `AppDelegate`'s `application(_:open:)`
/ `MainActivity`'s `onNewIntent` work the same way. In-app message buttons linking to `snag://referrals…` are handled
by the native SDKs before `onDeepLink`.

**iOS** has no deferred deep link: invitees install, then open the link again or type the code. Register a URL
scheme (`CFBundleURLTypes` in `Info.plist`) and set the program's "Open in app" link (`ios_open_url`) to
`myapp://referral?snag_ref={code}`, so the landing page's "Already have the app? Open it" reaches `handle`.

**Android** reads the code from the Play Install Referrer on the first launch and claims it once, automatically. Add
the library to your app (`android/app/build.gradle.kts`); without it the step is skipped:

```kotlin
dependencies { implementation("com.android.installreferrer:installreferrer:2.2") }
```

### Product analytics

Screens, onboarding and paywalls, for the dashboard's funnels, retention and paywall reports. Each call is an event
with a fixed name, so it also works in segments and workflow triggers. All of them are fire-and-forget.

```dart
Snag.screen('Home');                                           // screen_viewed
Snag.onboardingStep('pick_goal', index: 2);                    // onboarding_step (1 = first step)
Snag.onboardingCompleted();                                    // onboarding_completed
Snag.paywallViewed('main', placement: 'onboarding');           // paywall_viewed
Snag.paywallClosed('main', SnagPaywallOutcome.purchased, productId: 'pro_annual'); // paywall_closed, with seconds on it
Snag.purchaseRestored(productId: 'pro_annual');                // purchase_restored

await Snag.configure('pk_live_…', options: const SnagOptions(autoCapture: false)); // no app_opened
```

Each session start (launch, or return after 30+ minutes) records `app_opened` with `first_open` on a new install.
Every event, `track()` included, carries the app version (without the build number) and a session id. Purchases
themselves come from the App Store and Google Play, not from these calls.

### Feature flags and remote config

Create flags in the dashboard (a `bool` flag is a feature flag; `string`, `number` and `json` flags are remote config)
and read them anywhere. Reads come from values cached on the device, so they never wait for the network and never
throw: before the first fetch, for unknown keys, and when the type doesn't match the default's, you get the default.

```dart
if (await Snag.flag('new_onboarding', defaultValue: false)) showNewOnboarding();

final title = await Snag.config('paywall_copy', 'Start your free trial'); // String, int, double or bool
final freeLessons = await Snag.config('free_lessons', 3);                 // integral numbers only; use 3.0 for any
final plans = await Snag.configJson('paywall_plans') as Map<String, Object?>?;
final variant = await Snag.flagVariant('paywall_copy');                   // 'v2', 'override', … or null

final sub = Snag.flagsChanged.listen((flags) => setState(() {}));         // after a fetch changes any value
```

Snag fetches when a session opens, after `identify` and `logout` (one user's values never reach another), and on
foreground once the server's refresh interval has passed; `await Snag.refreshFlags()` fetches now. The first read of
each key per session records `snag_flag_exposed` with the variant, so experiments can group by it. `Snag.flags()`
returns every value without recording exposures.

### Games: levels

For the dashboard's game reports (Settings → Game reports). Say what happened; the SDK counts attempts and measures the
time:

```dart
Snag.levelStarted(3); // each retry too
Snag.levelCompleted(3, score: 1200); // or levelFailed(3, reason: 'time_up'), or levelQuit(3)
Snag.levelPaused(); // your pause menu, or while an ad plays
Snag.levelResumed();
Snag.tutorialCompleted(seconds: 41);
```

- **Attempts** go up each time the same level is started, and survive a relaunch.
- Each start gets **at most one ending**. An ending without a matching start is ignored, with a warning in the log.
- **Duration** leaves out time in the background and time between `levelPaused()` and `levelResumed()`.
- Going to the background isn't a quit. If the app is killed mid-level, `level_quit` is sent on the next launch.

[Game analytics guide](https://docs.snag.cx/guides/game-analytics)

### Ad revenue (AdMob)

Report what each ad impression earned, so the dashboard shows ad revenue next to subscriptions and in-app purchases
(total and daily revenue, per-user value, and revenue by acquisition source). First turn on impression-level ad
revenue in AdMob (**Settings → Impression-level ad revenue**), or AdMob never calls `onPaidEvent`. Then forward it
from [google_mobile_ads](https://pub.dev/packages/google_mobile_ads):

```dart
RewardedAd.load(
  adUnitId: rewardedId,
  request: const AdRequest(),
  rewardedAdLoadCallback: RewardedAdLoadCallback(
    onAdLoaded: (ad) {
      ad.onPaidEvent = (ad, valueMicros, precision, currencyCode) => Snag.trackAdRevenueMicros(
          valueMicros: valueMicros, currency: currencyCode, precision: precision,
          format: 'rewarded', adUnitId: ad.adUnitId, placement: 'extra_life');
      _rewarded = ad;
    },
    onAdFailedToLoad: (error) {},
  ),
);
```

The micros are converted exactly (1234 micros is sent as `0.001234`), and Snag converts the currency to USD.
`precision` takes google_mobile_ads' `PrecisionType` as is, a `SnagAdRevenuePrecision`, or AdMob's number. `format` is
`rewarded`, `interstitial`, `banner`, `app_open`, `native`, `rewarded_interstitial` or your own; `network` defaults to
`admob`. From another ad network, pass the amount in major units: `Snag.trackAdRevenue(value: 0.0021, currency:
'USD', network: 'applovin', format: 'interstitial')`. Calls with a value of zero or less, or no currency, are ignored.

### Attribution from AppsFlyer, Adjust or Branch

Pass your attribution provider's result to Snag so the dashboard can show which ad network and campaign brought
each user (Apple Ads is collected on iOS without this). Pass the payload as is, from the provider's callback; it can
be called before the session opens. Each distinct payload is sent once per install (AppsFlyer and Adjust call back
on every launch), kept for a later launch if the network fails, and dropped if it's over 16 KB.

```dart
// appsflyer_sdk
appsflyerSdk.onInstallConversionData((res) => Snag.setAttribution(
    Map<String, dynamic>.from(res['payload'] ?? {}), provider: SnagAttributionProvider.appsFlyer));

// adjust_sdk
adjustConfig.attributionCallback = (a) => Snag.setAttribution({'network': a.network, 'campaign': a.campaign,
    'adgroup': a.adgroup, 'creative': a.creative, 'tracker_name': a.trackerName}, provider: SnagAttributionProvider.adjust);

// flutter_branch_sdk
FlutterBranchSdk.listSession().listen((params) =>
    Snag.setAttribution(Map<String, dynamic>.from(params), provider: SnagAttributionProvider.branch));

// Your own attribution: `network` is required
Snag.setAttribution({'network': 'tiktok', 'campaign_id': '1789'}, provider: SnagAttributionProvider.custom);
```

### Push notifications (with `firebase_messaging`)

Upload your APNs key and FCM service account in the dashboard (Settings → Push).

```dart
final fm = FirebaseMessaging.instance;

// Token: APNs on iOS (hex), FCM on Android
final token = Platform.isIOS ? await fm.getAPNSToken() : await fm.getToken();
if (token != null) Snag.setPushToken(token);
fm.onTokenRefresh.listen((t) { if (Platform.isAndroid) Snag.setPushToken(t); });

// Foreground messages: Android shows Snag's notification, iOS reports whether it's Snag's
FirebaseMessaging.onMessage.listen((m) async {
  final handled = await Snag.handleRemoteMessage(m.data,
      title: m.notification?.title, body: m.notification?.body);
  if (!handled) { /* your own notifications */ }
});

// Taps (needed on Android; iOS taps reach Snag on their own, see below)
FirebaseMessaging.onMessageOpenedApp.listen((m) => Snag.handleNotification(m.data));
final initial = await fm.getInitialMessage();
if (initial != null) Snag.handleNotification(initial.data);
```

To route taps yourself, set the handler **before** `Snag.configure`, so it also gets the tap that launched the app:

```dart
Snag.onNotificationOpened = (n) { /* route n.link yourself; otherwise reply pushes open the messenger */ };
await Snag.configure('pk_live_…');
```

On iOS the plugin picks up taps on Snag's notifications itself. Snag sends them straight to APNs, and
`firebase_messaging` only reports taps on notifications that came through FCM, so `onMessageOpenedApp` and
`getInitialMessage` never fire for them. Nothing to add: it works with `firebase_messaging`, with
`flutter_local_notifications` (where AppDelegate is the notification center's delegate) and with neither. If your
own native code replaces `UNUserNotificationCenter.current().delegate` after launch without passing calls on, call
`Snag.handleNotification` from it.

On Android, the plugin also picks up a Snag notification tap from the launch intent, including one that arrives
before `configure` runs. Passing the same tap to `handleNotification` as well is fine: it is counted and routed once.

### Consent

For a consent screen, one switch turns analytics and ads data on or off for the user. The choice is remembered
across launches.

```dart
// Collect nothing until the user agrees:
await Snag.configure('pk_live_...', options: const SnagOptions(analyticsEnabled: false));
await Snag.setAnalyticsEnabled(true);   // they agreed
await Snag.setAnalyticsEnabled(false);  // they declined, or changed their mind later
final on = await Snag.isAnalyticsEnabled;
```

Off stops events (`track`, screens, onboarding, paywalls, levels, `app_opened`), ad revenue, attribution, iOS
conversion values and the `snag_flutter_ads` ad context, and deletes events still waiting to be sent. Support chat,
in-app messages, offers, the cancel flow, referrals, feature flags, push and purchase status keep working, so a
session with the device details is still opened. It doesn't delete what Snag already has: `Snag.deleteUser()` does
that. Without `analyticsEnabled: false`, data is collected until you call `setAnalyticsEnabled(false)`.

### Conversion values (iOS)

Snag sets SKAdNetwork and AdAttributionKit conversion values from the schema in your dashboard. If another SDK
already sets them (an attribution provider, or the Meta or TikTok SDK), turn Snag's off so they don't overwrite
each other:

```dart
await Snag.configure('pk_live_…', options: const SnagOptions(conversionValues: false));
```

## Platform differences

| | iOS | Android |
|---|---|---|
| `conversionValues`, `collectAppleAdsAttribution` options | ✓ | ignored |
| `setPushToken` | APNs token as hex | FCM token |
| `handleRemoteMessage` | reports only; show it via your notification delegate | shows the notification |
| `apnsSandbox` option | ✓ | ignored |
| Referral install attribution | link or typed code (no deferred deep link) | Play Install Referrer, automatic |

`shouldShowInAppMessage` from the native SDKs isn't bridged: the native SDKs need an immediate answer, and a
call into Dart can't give one. Use `setInAppMessagesPaused` instead.

`Snag.referrals.onCustomReward` runs after the native SDK has reserved the reward on Snag's servers, for `redeem()`
and for the native sheet's Redeem button alike, so a reward is granted once however often Redeem is tapped and on
however many of the user's devices. If your handler returns false or throws, the reservation is given back; if the
app is killed in the middle of a grant the reward can be tried again about two minutes later, so key what you grant
on `reward.id`.

## Example app

```bash
cd example
flutter run --dart-define=SNAG_APP_KEY=pk_… --dart-define=SNAG_API_URL=http://localhost:8010   # iOS simulator
flutter run --dart-define=SNAG_APP_KEY=pk_… --dart-define=SNAG_API_URL=http://10.0.2.2:8010    # Android emulator
```

`lib/smoke.dart` runs the calls without anyone tapping and prints `SMOKE <step>: <result>`. It's useful on a simulator you
can't tap: `flutter run -t lib/smoke.dart --dart-define=SNAG_APP_KEY=pk_… --dart-define=SMOKE_SCREEN=cancel`.

## Develop

```bash
flutter test && flutter analyze lib test

# After editing pigeon/messages.dart
dart run pigeon --input pigeon/messages.dart

# After changing the Android SDK: refresh the copy bundled in android/maven
(cd ../android-sdk && ./gradlew :snag:publishReleasePublicationToFlutterPluginRepository)
```

The iOS side depends on [snag-ios](https://github.com/snagcx/snag-ios) (`ios/snag_flutter/Package.swift`). To build
against a local checkout, set `SNAG_IOS_PATH` to its absolute path.

On Apple Silicon, use an arm64 Flutter. An Intel (Rosetta) install hangs on `flutter test` and `dart run`.

## License

MIT. See [LICENSE](LICENSE). Docs: [docs.snag.cx](https://docs.snag.cx). Help: hi@snag.cx.
