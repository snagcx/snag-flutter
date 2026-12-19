## 0.1.0

* First release. Bridges the native Snag iOS (0.1.0) and Android (0.1.0) SDKs: configure, identify, traits,
  events, push, messenger, help center, theme, in-app messages, deep link and paywall hooks, cancel flow,
  offers with a custom purchase handler, and purchase sync.
* Referrals: `Snag.referrals.info()`, `claim(code, source:)`, `handle(Uri|String)` for your link handler,
  `share()`, `redeem(reward)`, `markShown(reward)`, `presentSheet()` (the native referral sheet) and
  `onCustomReward` for `custom` rewards (sync or async; return true when granted). Models `SnagReferralInfo`,
  `SnagReferralReward`, `SnagReferralRewardSummary`, `SnagReferralClaimResult`, `SnagReferralSource`. Android claims
  the code in the Play Install Referrer on the first launch when the app includes
  `com.android.installreferrer:installreferrer`. Bundles the updated native Android SDK.
* Attribution: `Snag.setAttribution(data, provider: ...)` passes AppsFlyer, Adjust, Branch or custom attribution
  to Snag (`SnagAttributionProvider`). The native SDKs send each distinct payload once per install and retry after
  network errors.
* Product analytics: `Snag.screen`, `onboardingStep`, `onboardingCompleted`, `paywallViewed`, `paywallClosed`
  (with the seconds spent on the paywall, `SnagPaywallOutcome`) and `purchaseRestored`. The native SDKs record
  `app_opened` at each session start (turn off with `SnagOptions(autoCapture: false)`) and attach the app version
  and a session id to every event. Bundles the updated native Android SDK.
