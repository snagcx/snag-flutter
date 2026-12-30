# snag_flutter_ads

SnagAds for Flutter. With it, Snag forwards installs, trials and purchases to Meta from its servers, so you don't
need the Facebook SDK. Use it together with [`snag_flutter`](../README.md).

It is a separate package because it collects advertising identifiers. On iOS it adds SnagAds' privacy manifest,
which declares tracking. On Android it adds the `AD_ID` permission, so declare the advertising ID in Google Play's
Data safety form. Leave it out if you don't forward events to ad networks.

## Install

```yaml
dependencies:
  snag_flutter:
    git:
      url: https://github.com/snagcx/snag-flutter.git
      ref: 0.2.8
  snag_flutter_ads:
    git:
      url: https://github.com/snagcx/snag-flutter.git
      path: ads
      ref: 0.2.8
```

## Use

```dart
await Snag.configure(appKey: 'pk_live_…');
await SnagAds.enable();

// iOS: Snag never shows the tracking prompt. Show it yourself, then:
await SnagAds.trackingAuthorizationDidChange();

// Your in-app "don't track me" setting:
await SnagAds.setTrackingAllowed(false);
```

Only people who allow ad tracking are forwarded: on iOS, those who allowed App Tracking Transparency; on Android,
those whose advertising ID isn't limited. Then connect Meta in Snag under **Integrations → Meta conversions**.
