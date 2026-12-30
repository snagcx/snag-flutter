import 'dart:ui' show Color;

import 'package:meta/meta.dart';

import 'messages.g.dart';

enum SnagLogLevel { debug, info, warning, error, none }

/// Options for [Snag.configure]. The defaults suit production apps.
class SnagOptions {
  const SnagOptions({
    this.apiUrl = 'https://api.snag.cx',
    this.flushInterval = const Duration(seconds: 15),
    this.flushAt = 20,
    this.maxQueuedEvents = 1000,
    this.logLevel = SnagLogLevel.warning,
    this.observePurchases = true,
    this.apnsSandbox,
    this.autoCapture = true,
    this.collectAppleAdsAttribution = true,
    this.conversionValues = true,
    this.analyticsEnabled = true,
  });

  /// API base URL. Local development: `http://localhost:8010` (iOS simulator) or `http://10.0.2.2:8010` (Android emulator).
  final String apiUrl;

  /// How often queued events are sent.
  final Duration flushInterval;

  /// Send as soon as this many events are queued.
  final int flushAt;

  /// Events kept on disk while offline; the oldest are dropped beyond this.
  final int maxQueuedEvents;
  final SnagLogLevel logLevel;

  /// Report App Store / Google Play purchases to Snag so subscription state links to this user.
  final bool observePurchases;

  /// iOS only: APNs environment for the push token. Null detects it from the provisioning profile.
  final bool? apnsSandbox;

  /// Record an `app_opened` event at each session start (launch, or return after 30+ minutes), for retention,
  /// funnels and churn risk. Screens, onboarding and paywalls are only recorded when you call their methods.
  final bool autoCapture;

  /// iOS only: send this install's Apple Ads attribution token (AdServices) to Snag once, so Snag can show which
  /// campaign and keyword brought each user. No ATT prompt needed. Default true.
  final bool collectAppleAdsAttribution;

  /// iOS only: let Snag set SKAdNetwork and AdAttributionKit conversion values from the schema in your dashboard.
  /// Turn it off when another SDK (an attribution provider, or the Meta or TikTok SDK) already sets them: only one
  /// should, or they overwrite each other. Default true.
  final bool conversionValues;

  /// Whether analytics and ads data is collected before your app has called [Snag.setAnalyticsEnabled]. Set false
  /// to collect nothing until the user consents. Once `setAnalyticsEnabled` has been called, its value is
  /// remembered and this is ignored. Default true.
  final bool analyticsEnabled;

  @internal
  OptionsData toData() => OptionsData(
    apiUrl: apiUrl,
    flushIntervalSeconds: flushInterval.inMilliseconds / 1000,
    flushAt: flushAt,
    maxQueuedEvents: maxQueuedEvents,
    logLevel: LogLevelData.values[logLevel.index],
    observePurchases: observePurchases,
    apnsSandbox: apnsSandbox,
    autoCapture: autoCapture,
    collectAppleAdsAttribution: collectAppleAdsAttribution,
    conversionValues: conversionValues,
    analyticsEnabled: analyticsEnabled,
  );
}

/// Profile fields for [Snag.identify] and [Snag.setTraits].
class SnagTraits {
  const SnagTraits({this.email, this.name, this.phone, this.avatarUrl, this.attributes});
  final String? email;
  final String? name;
  final String? phone;
  final String? avatarUrl;

  /// Custom attributes for segments and personalization, e.g. `{'plan': 'annual', 'streak': 41}`.
  /// Values: String, num, bool, null (deletes the attribute), List or Map of those.
  final Map<String, Object?>? attributes;

  @internal
  TraitsData toData() =>
      TraitsData(email: email, name: name, phone: phone, avatarUrl: avatarUrl, attributes: attributes);
}

/// The current end user as Snag knows them.
class SnagUser {
  const SnagUser({
    required this.id,
    required this.userId,
    required this.anonymous,
    required this.email,
    required this.name,
    required this.avatarUrl,
    required this.attributes,
    required this.appAccountToken,
  });

  /// Snag's id (`eu_…`).
  final String id;

  /// Your user id, once [Snag.identify] has been called.
  final String? userId;
  final bool anonymous;
  final String? email;
  final String? name;
  final String? avatarUrl;
  final Map<String, Object?> attributes;

  /// Pass to the store when you sell so the purchase links to this user: StoreKit's `appAccountToken` on iOS,
  /// `setObfuscatedAccountId` on Android.
  final String? appAccountToken;

  @internal
  factory SnagUser.fromData(UserData d) => SnagUser(
    id: d.id,
    userId: d.userId,
    anonymous: d.anonymous,
    email: d.email,
    name: d.name,
    avatarUrl: d.avatarUrl,
    attributes: Map.unmodifiable(d.attributes),
    appAccountToken: d.appAccountToken,
  );

  @override
  bool operator ==(Object other) =>
      other is SnagUser &&
      other.id == id &&
      other.userId == userId &&
      other.anonymous == anonymous &&
      other.email == email &&
      other.name == name &&
      other.avatarUrl == avatarUrl &&
      other.appAccountToken == appAccountToken;

  @override
  int get hashCode => Object.hash(id, userId, anonymous, email, name, avatarUrl, appAccountToken);

  @override
  String toString() => 'SnagUser($id, userId: $userId, anonymous: $anonymous)';
}

/// Messenger appearance. Null values fall back to the dashboard's theme.
class SnagTheme {
  const SnagTheme({this.primary, this.onPrimary = const Color(0xFFFFFFFF), this.cornerRadius = 18, this.colorScheme});
  final Color? primary;

  /// Text and icons on top of [primary].
  final Color onPrimary;
  final double cornerRadius;

  /// Force light or dark; null follows the dashboard, then the app.
  final SnagColorScheme? colorScheme;

  @internal
  AppearanceData toData() => AppearanceData(
    primary: primary?.toARGB32(),
    onPrimary: onPrimary.toARGB32(),
    cornerRadius: cornerRadius,
    colorScheme: colorScheme?.name,
  );
}

enum SnagColorScheme { light, dark }

/// The attribution provider whose result is passed to [Snag.setAttribution]. [custom] takes your own keys:
/// `network` (required) and optionally `campaign_id`, `campaign_name`, `ad_group_id`, `ad_group_name`, `ad_id`,
/// `ad_name`, `country`.
enum SnagAttributionProvider {
  appsFlyer('appsflyer'),
  adjust('adjust'),
  branch('branch'),
  custom('custom');

  const SnagAttributionProvider(this.wireValue);

  /// The name Snag's API uses: `appsflyer`, `adjust`, `branch` or `custom`.
  final String wireValue;
}

/// How exact an ad impression's revenue is ([Snag.trackAdRevenue]). The names match google_mobile_ads'
/// `PrecisionType`, so either can be passed.
enum SnagAdRevenuePrecision {
  estimated('estimated'),
  publisherProvided('publisher_provided'),
  precise('precise'),
  unknown('unknown');

  const SnagAdRevenuePrecision(this.wireValue);

  /// The name Snag's API uses: `estimated`, `publisher_provided`, `precise` or `unknown`.
  final String wireValue;
}

/// How a paywall was closed ([Snag.paywallClosed]).
enum SnagPaywallOutcome { purchased, dismissed, restored }

/// How the cancel flow ended.
enum SnagCancelFlowResult {
  /// The user redeemed the retention offer.
  saved,

  /// The user chose to pause (call your own pause handling).
  paused,

  /// The user went to talk to the team.
  chatting,

  /// The user still wants to cancel; Snag opened the store's subscription settings.
  proceededToCancel,

  /// The user closed the flow without choosing.
  dismissed,
}

/// A tapped Snag push notification.
class SnagNotification {
  const SnagNotification({
    required this.kind,
    this.deliveryId,
    this.conversationId,
    this.messageId,
    this.link,
    this.sourceId,
  });
  final SnagNotificationKind kind;
  final String? deliveryId;

  /// For [SnagNotificationKind.reply]: the conversation to open.
  final String? conversationId;
  final String? messageId;

  /// Deep link configured on the message, if any.
  final String? link;
  final String? sourceId;

  @internal
  factory SnagNotification.fromData(NotificationData d) => SnagNotification(
    kind: SnagNotificationKind.values[d.kind.index],
    deliveryId: d.deliveryId,
    conversationId: d.conversationId,
    messageId: d.messageId,
    link: d.link,
    sourceId: d.sourceId,
  );
}

enum SnagNotificationKind { reply, workflow, broadcast, test, unknown }

/// A retention offer configured in the dashboard.
class SnagOffer {
  const SnagOffer({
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
  final String id;
  final String key;
  final String title;
  final String body;
  final String cta;

  /// Display price, e.g. "$34.99/yr".
  final String price;

  /// Struck-through price, e.g. "$69.99".
  final String was;
  final String productId;

  /// App Store Connect promotional offer id; empty for plain products.
  final String iosOfferId;

  /// Google Play offer id; empty for the base plan.
  final String androidOfferId;
  final String androidBasePlanId;
  final String offerType;

  @internal
  factory SnagOffer.fromData(OfferData d) => SnagOffer(
    id: d.id,
    key: d.key,
    title: d.title,
    body: d.body,
    cta: d.cta,
    price: d.price,
    was: d.was,
    productId: d.productId,
    iosOfferId: d.iosOfferId,
    androidOfferId: d.androidOfferId,
    androidBasePlanId: d.androidBasePlanId,
    offerType: d.offerType,
  );
}

/// Apple's signature for a promotional offer (iOS only).
class SnagOfferSignature {
  const SnagOfferSignature({
    required this.keyId,
    required this.nonce,
    required this.timestamp,
    required this.signature,
    required this.offerId,
    required this.productId,
  });
  final String keyId;
  final String nonce;
  final int timestamp;

  /// Base64 DER ECDSA signature.
  final String signature;
  final String offerId;
  final String productId;
}

/// Everything needed to buy an offer through your own purchase stack (see [Snag.purchaseHandler]).
class SnagOfferPurchase {
  const SnagOfferPurchase({required this.offer, this.accountToken, this.signature});
  final SnagOffer offer;

  /// iOS: StoreKit `appAccountToken`. Android: Play `obfuscatedAccountId`.
  final String? accountToken;

  /// iOS promotional offers only.
  final SnagOfferSignature? signature;

  @internal
  factory SnagOfferPurchase.fromData(OfferPurchaseData d) {
    final s = d.signature;
    return SnagOfferPurchase(
      offer: SnagOffer.fromData(d.offer),
      accountToken: d.accountToken,
      signature: s == null
          ? null
          : SnagOfferSignature(
              keyId: s.keyId,
              nonce: s.nonce,
              timestamp: s.timestamp,
              signature: s.signature,
              offerId: s.offerId,
              productId: s.productId,
            ),
    );
  }
}

// --- referrals ------------------------------------------------------------------------------------------------

/// Where an invite code came from ([SnagReferrals.claim]).
enum SnagReferralSource {
  /// The user typed it.
  manual,

  /// A link carried it ([SnagReferrals.handle] uses this).
  link,

  /// The Play Install Referrer carried it. Android claims these automatically on the first launch.
  installReferrer,
}

/// One side of the referral program's reward, e.g. `kind: 'offer_code', label: '1 month free'`.
@immutable
class SnagReferralRewardSummary {
  const SnagReferralRewardSummary({required this.kind, required this.label});

  /// `none`, `offer_code`, `offer` or `custom` (unknown values are kept as is).
  final String kind;

  /// What the reward is, e.g. "1 month free". Empty when [kind] is `none`.
  final String label;

  @internal
  factory SnagReferralRewardSummary.fromData(ReferralRewardSummaryData d) =>
      SnagReferralRewardSummary(kind: d.kind, label: d.label);

  @override
  bool operator ==(Object other) => other is SnagReferralRewardSummary && other.kind == kind && other.label == label;

  @override
  int get hashCode => Object.hash(kind, label);

  @override
  String toString() => 'SnagReferralRewardSummary($kind, $label)';
}

/// A reward this user earned: for joining with an invite (`role == 'invitee'`) or for inviting a friend
/// (`role == 'referrer'`). Pass it to [SnagReferrals.redeem] to hand it over.
@immutable
class SnagReferralReward {
  const SnagReferralReward({
    required this.id,
    required this.role,
    required this.kind,
    required this.label,
    required this.status,
    this.code,
    this.redeemUrl,
    this.offerId,
    this.value,
    required this.createdAt,
  });

  final String id;

  /// `invitee` or `referrer`.
  final String role;

  /// `offer_code`, `offer` or `custom`.
  final String kind;

  /// What the reward is, e.g. "1 month free".
  final String label;

  /// `waiting_for_code`, `ready`, `delivered` or `redeemed`.
  final String status;

  /// The store offer code (`offer_code`).
  final String? code;

  /// The App Store / Google Play redeem page with [code] filled in (`offer_code`).
  final String? redeemUrl;

  /// The Snag offer to redeem (`offer`).
  final String? offerId;

  /// The value set in the dashboard, passed as is (`custom`).
  final String? value;

  /// When the reward was earned (UTC).
  final DateTime createdAt;

  /// Ready or shown, but not redeemed yet.
  bool get isRedeemable => status == 'ready' || status == 'delivered';

  @internal
  factory SnagReferralReward.fromData(ReferralRewardData d) => SnagReferralReward(
    id: d.id,
    role: d.role,
    kind: d.kind,
    label: d.label,
    status: d.status,
    code: d.code,
    redeemUrl: d.redeemUrl,
    offerId: d.offerId,
    value: d.value,
    createdAt: DateTime.fromMillisecondsSinceEpoch(d.createdAtMillis, isUtc: true),
  );

  @internal
  ReferralRewardData toData() => ReferralRewardData(
    id: id,
    role: role,
    kind: kind,
    label: label,
    status: status,
    code: code,
    redeemUrl: redeemUrl,
    offerId: offerId,
    value: value,
    createdAtMillis: createdAt.millisecondsSinceEpoch,
  );

  @override
  bool operator ==(Object other) =>
      other is SnagReferralReward &&
      other.id == id &&
      other.role == role &&
      other.kind == kind &&
      other.label == label &&
      other.status == status &&
      other.code == code &&
      other.redeemUrl == redeemUrl &&
      other.offerId == offerId &&
      other.value == value &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(id, role, kind, label, status, code, redeemUrl, offerId, value, createdAt);

  @override
  String toString() => 'SnagReferralReward($id, $kind, $status)';
}

/// The user's referral link, counts and rewards ([SnagReferrals.info]).
@immutable
class SnagReferralInfo {
  const SnagReferralInfo({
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

  /// False when the app has no referral program or it's switched off; [code] and [url] are null then.
  final bool enabled;

  /// The user's invite code.
  final String? code;

  /// `https://snag.cx/r/{code}`.
  final String? url;

  /// The message to share, with the link already in it. Empty when the program is off.
  final String shareText;

  /// What a friend gets for joining with this user's code.
  final SnagReferralRewardSummary inviteeReward;

  /// What this user gets for each friend who qualifies.
  final SnagReferralRewardSummary referrerReward;

  /// Friends who claimed this user's code.
  final int invited;

  /// Friends who qualified (e.g. started paying).
  final int qualified;

  /// The code this user joined with, if any.
  final String? referredBy;

  final List<SnagReferralReward> rewards;

  @internal
  factory SnagReferralInfo.fromData(ReferralInfoData d) => SnagReferralInfo(
    enabled: d.enabled,
    code: d.code,
    url: d.url,
    shareText: d.shareText,
    inviteeReward: SnagReferralRewardSummary.fromData(d.inviteeReward),
    referrerReward: SnagReferralRewardSummary.fromData(d.referrerReward),
    invited: d.invited,
    qualified: d.qualified,
    referredBy: d.referredBy,
    rewards: List.unmodifiable(d.rewards.map(SnagReferralReward.fromData)),
  );

  @override
  String toString() => 'SnagReferralInfo(enabled: $enabled, code: $code, invited: $invited, qualified: $qualified)';
}

/// The result of [SnagReferrals.claim].
@immutable
class SnagReferralClaimResult {
  const SnagReferralClaimResult({required this.status, this.rejectReason, this.reward});

  /// `claimed`, `qualified` or `rejected`.
  final String status;

  /// Why the claim was rejected: `program_off`, `unknown_code`, `self`, `already_referred` or `not_new`.
  final String? rejectReason;

  /// The invitee's reward, if the program has one. Nothing is shown automatically: pass it to [SnagReferrals.redeem].
  final SnagReferralReward? reward;

  bool get isRejected => status == 'rejected';

  @internal
  factory SnagReferralClaimResult.fromData(ReferralClaimResultData d) {
    final r = d.reward;
    return SnagReferralClaimResult(
      status: d.status,
      rejectReason: d.rejectReason,
      reward: r == null ? null : SnagReferralReward.fromData(r),
    );
  }

  @override
  String toString() => 'SnagReferralClaimResult($status${rejectReason == null ? '' : ', $rejectReason'})';
}
