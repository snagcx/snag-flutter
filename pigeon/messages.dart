// The bridge between the Dart API (lib/snag_flutter.dart) and the native Snag SDKs.
// After editing, regenerate with:  dart run pigeon --input pigeon/messages.dart
//
// Types end in `Data` so they never clash with the native SDKs' own `Snag*` types.

import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'snag_flutter',
    dartOut: 'lib/src/messages.g.dart',
    kotlinOut: 'android/src/main/kotlin/cx/snag/flutter/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'cx.snag.flutter'),
    swiftOut: 'ios/snag_flutter/Sources/snag_flutter/Messages.g.swift',
  ),
)
enum LogLevelData { debug, info, warning, error, none }

enum CancelFlowResultData { saved, paused, chatting, proceededToCancel, dismissed }

enum NotificationKindData { reply, workflow, broadcast, test, unknown }

enum PaywallOutcomeData { purchased, dismissed, restored }

enum ReferralSourceData { manual, link, installReferrer }

class OptionsData {
  OptionsData({
    required this.apiUrl,
    required this.flushIntervalSeconds,
    required this.flushAt,
    required this.maxQueuedEvents,
    required this.logLevel,
    required this.observePurchases,
    this.apnsSandbox,
    required this.autoCapture,
    required this.collectAppleAdsAttribution,
    required this.conversionValues,
    required this.analyticsEnabled,
  });
  String apiUrl;
  double flushIntervalSeconds;
  int flushAt;
  int maxQueuedEvents;
  LogLevelData logLevel;
  bool observePurchases;
  bool? apnsSandbox;
  bool autoCapture;
  bool collectAppleAdsAttribution;
  bool conversionValues;
  bool analyticsEnabled;
}

class TraitsData {
  TraitsData({this.email, this.name, this.phone, this.avatarUrl, this.attributes});
  String? email;
  String? name;
  String? phone;
  String? avatarUrl;
  Map<String, Object?>? attributes;
}

class UserData {
  UserData({
    required this.id,
    this.userId,
    required this.anonymous,
    this.email,
    this.name,
    this.avatarUrl,
    required this.attributes,
    this.appAccountToken,
  });
  String id;
  String? userId;
  bool anonymous;
  String? email;
  String? name;
  String? avatarUrl;
  Map<String, Object?> attributes;
  String? appAccountToken;
}

class AppearanceData {
  AppearanceData({this.primary, required this.onPrimary, required this.cornerRadius, this.colorScheme});

  /// ARGB, e.g. 0xFF4F46E5.
  int? primary;
  int onPrimary;
  double cornerRadius;

  /// "light", "dark" or null.
  String? colorScheme;
}

class NotificationData {
  NotificationData({
    required this.kind,
    this.deliveryId,
    this.conversationId,
    this.messageId,
    this.link,
    this.sourceId,
  });
  NotificationKindData kind;
  String? deliveryId;
  String? conversationId;
  String? messageId;
  String? link;
  String? sourceId;
}

class OfferData {
  OfferData({
    required this.id,
    required this.key,
    required this.title,
    required this.body,
    required this.cta,
    required this.price,
    required this.was,
    required this.productId,
    required this.iosOfferId,
    required this.androidOfferId,
    required this.androidBasePlanId,
    required this.offerType,
  });
  String id;
  String key;
  String title;
  String body;
  String cta;
  String price;
  String was;
  String productId;
  String iosOfferId;
  String androidOfferId;
  String androidBasePlanId;
  String offerType;
}

class OfferSignatureData {
  OfferSignatureData({
    required this.keyId,
    required this.nonce,
    required this.timestamp,
    required this.signature,
    required this.offerId,
    required this.productId,
  });
  String keyId;
  String nonce;
  int timestamp;
  String signature;
  String offerId;
  String productId;
}

class OfferPurchaseData {
  OfferPurchaseData({required this.offer, this.accountToken, this.signature});
  OfferData offer;

  /// iOS: the StoreKit appAccountToken. Android: the Play obfuscated account id.
  String? accountToken;

  /// iOS promotional offers only.
  OfferSignatureData? signature;
}

/// One side of the referral program's reward.
class ReferralRewardSummaryData {
  ReferralRewardSummaryData({required this.kind, required this.label});
  String kind;
  String label;
}

/// A referral reward. Sent back to native for redeem/markShown, where the native model is rebuilt from it.
class ReferralRewardData {
  ReferralRewardData({
    required this.id,
    required this.role,
    required this.kind,
    required this.label,
    required this.status,
    this.code,
    this.redeemUrl,
    this.offerId,
    this.value,
    required this.createdAtMillis,
  });
  String id;
  String role;
  String kind;
  String label;
  String status;
  String? code;
  String? redeemUrl;
  String? offerId;
  String? value;

  /// Milliseconds since the epoch (UTC).
  int createdAtMillis;
}

class ReferralInfoData {
  ReferralInfoData({
    required this.enabled,
    this.code,
    this.url,
    required this.shareText,
    required this.inviteeReward,
    required this.referrerReward,
    required this.invited,
    required this.qualified,
    this.referredBy,
    required this.rewards,
  });
  bool enabled;
  String? code;
  String? url;
  String shareText;
  ReferralRewardSummaryData inviteeReward;
  ReferralRewardSummaryData referrerReward;
  int invited;
  int qualified;
  String? referredBy;
  List<ReferralRewardData> rewards;
}

class ReferralClaimResultData {
  ReferralClaimResultData({required this.status, this.rejectReason, this.reward});
  String status;
  String? rejectReason;
  ReferralRewardData? reward;
}

/// Dart → native.
@HostApi()
abstract class SnagHostApi {
  void configure(String appKey, OptionsData options);
  bool isConfigured();
  String nativeSdkVersion();

  @async
  UserData identify(String userId, String? userHash, TraitsData? traits);
  @async
  UserData setTraits(TraitsData traits);
  @async
  void logout();
  @async
  void deleteUser();
  UserData? currentUser();
  String? appAccountToken();

  void setAnalyticsEnabled(bool enabled);
  bool isAnalyticsEnabled();

  void track(String name, Map<String, Object?> properties);
  @async
  void flush();

  void screen(String name, Map<String, Object?> properties);
  void onboardingStep(String step, int index);
  void onboardingCompleted();
  void paywallViewed(String paywall, String? placement);
  void paywallClosed(String paywall, PaywallOutcomeData outcome, String? productId, String? placement);
  void purchaseRestored(String? productId);

  void levelStarted(int level);
  void levelCompleted(int level, int? score);
  void levelFailed(int level, String? reason);
  void levelQuit(int level);
  void levelPaused();
  void levelResumed();
  void tutorialCompleted(double? seconds);

  /// `provider` is the wire value: appsflyer, adjust, branch or custom. The native SDK dedupes, persists and retries.
  void setAttribution(Map<String, Object?> data, String provider);

  /// `value`: a plain decimal string in major currency units; Dart already checked it's > 0 and currency is set.
  /// `precision` is the wire value: estimated, publisher_provided, precise or unknown.
  void trackAdRevenue(String value, String currency, String precision, String network, String format,
      String? adUnitId, String? placement);

  /// Android: FCM registration token. iOS: APNs device token as hex.
  void setPushToken(String token);
  bool isSnagNotification(Map<String, Object?> data);
  bool handleNotification(Map<String, Object?> data);
  bool handleRemoteMessage(Map<String, Object?> data, String? title, String? body, String? imageUrl);
  void setOpensMessengerForReplies(bool value);

  int unreadCount();
  void setTheme(AppearanceData theme);
  void presentMessenger(String? conversationId, bool startNewConversation);
  void presentHelpCenter();
  void presentArticle(String id);
  void presentFeedback();
  @async
  CancelFlowResultData presentCancelFlow();

  void setInAppMessagesPaused(bool paused);
  void checkForInAppMessages();

  /// Tells the native side which Dart handlers are set, so it only forwards (and defers to Dart) for those.
  void setHandlers(bool deepLink, bool paywall, bool notificationOpened, bool purchase, bool customReward);

  @async
  bool redeemOffer(String idOrKey);
  @async
  void syncPurchases();
  @async
  void reportPurchase(String productId, String? purchaseToken, String? orderId);

  // Referrals (Snag.referrals).
  @async
  ReferralInfoData referralInfo();
  @async
  ReferralClaimResultData claimReferral(String code, ReferralSourceData source);

  /// True when `url` is a Snag referral link (then claimed in the background, or the sheet opens).
  bool handleReferralLink(String url);
  void shareReferral();

  /// `custom` rewards: native reserves the reward on Snag's servers, then asks Dart (SnagFlutterApi.onCustomReward).
  @async
  bool redeemReferralReward(ReferralRewardData reward);
  void markReferralRewardShown(ReferralRewardData reward);
  void presentReferralSheet();

  // Feature flags and remote config. Reads come from the native cache (never block); values are JSON-compatible
  // (null, bool, int, double, String, List, Map<String, Object?>).
  bool flag(String key, bool defaultValue);
  String configString(String key, String defaultValue);
  int configInt(String key, int defaultValue);
  double configDouble(String key, double defaultValue);

  /// A `json` flag's object or array (Map/List), else null.
  Object? configJson(String key);
  String? flagVariant(String key);
  Map<String, Object?> flags();
  @async
  Map<String, Object?> refreshFlags();

  /// Registers (true) or cancels (false) the native listener that forwards changes to SnagFlutterApi.onFlagsChanged.
  void setFlagsListening(bool listening);
}

/// Native → Dart.
@FlutterApi()
abstract class SnagFlutterApi {
  void onUserChange(UserData user);
  void onUnreadCountChange(int count);
  void onNotificationOpened(NotificationData notification);
  void onDeepLink(String url);
  void onPaywallRequested(String? placement);
  @async
  bool purchase(OfferPurchaseData purchase);

  /// Grant a `custom` referral reward; true when granted (native then reports it as redeemed).
  @async
  bool onCustomReward(ReferralRewardData reward);

  /// Every flag value after a fetch changed them (only while Dart listens: SnagHostApi.setFlagsListening).
  void onFlagsChanged(Map<String, Object?> flags);
}
