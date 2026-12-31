
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snag_flutter/snag_flutter.dart';
import 'package:snag_flutter/src/messages.g.dart';

/// Records every call to the native bridge and answers with canned values.
class FakeHost implements SnagHostApi {
  final calls = <String, List<Object?>>{};
  UserData user = UserData(id: 'eu_1', anonymous: true, attributes: {});
  CancelFlowResultData cancelResult = CancelFlowResultData.proceededToCancel;
  PlatformException? failNext;
  ReferralInfoData? info;
  ReferralClaimResultData? claimResult;
  Map<String, Object?> flagValues = {};

  /// The native type match: integral numbers convert to int, any number to double; otherwise the default.
  Object? _typed(Invocation i) {
    final [key, defaultValue] = i.positionalArguments;
    return switch ((flagValues[key], defaultValue)) {
      (final String v, String _) => v,
      (final int v, int _) => v,
      (final double v, int _) when v == v.roundToDouble() => v.toInt(),
      (final num v, double _) => v.toDouble(),
      _ => defaultValue,
    };
  }

  @override
  dynamic noSuchMethod(Invocation i) {
    final name = i.memberName.toString().replaceAll(RegExp(r'Symbol\("|"\)'), '');
    calls[name] = i.positionalArguments;
    final fail = failNext;
    failNext = null;
    if (fail != null) return Future<Never>.error(fail);
    return switch (name) {
      'identify' || 'setTraits' => Future.value(user),
      'currentUser' => Future<UserData?>.value(user),
      'presentCancelFlow' => Future.value(cancelResult),
      'redeemOffer' || 'isConfigured' || 'isAnalyticsEnabled' || 'handleNotification' || 'handleRemoteMessage' => Future.value(true),
      'unreadCount' => Future.value(3),
      'appAccountToken' => Future<String?>.value('tok'),
      'nativeSdkVersion' => Future.value('0.1.0'),
      'referralInfo' => Future.value(info!),
      'claimReferral' => Future.value(claimResult!),
      'handleReferralLink' => Future.value((i.positionalArguments[0] as String).contains('snag')),
      'redeemReferralReward' => Future.value(true),
      'flag' => Future.value(flagValues[i.positionalArguments[0]] as bool? ?? i.positionalArguments[1] as bool),
      'configString' => Future.value(_typed(i) as String),
      'configInt' => Future.value(_typed(i) as int),
      'configDouble' => Future.value(_typed(i) as double),
      'configJson' => Future<Object?>.value(switch (flagValues[i.positionalArguments[0]]) {
          final Map<Object?, Object?> m => m,
          final List<Object?> l => l,
          _ => null,
        }),
      'flagVariant' => Future<String?>.value(flagValues.containsKey(i.positionalArguments[0]) ? 'v2' : null),
      'flags' || 'refreshFlags' => Future.value(flagValues),
      _ => Future<void>.value(),
    };
  }
}


void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeHost host;

  setUp(() {
    Snag.debugReset();
    host = FakeHost();
    Snag.debugSetHostApi(host);
  });

  test('configure rejects secret keys before touching native code', () async {
    expect(() => Snag.configure('sk_live_123'), throwsArgumentError);
    expect(host.calls, isEmpty);
  });

  test('configure passes options and registers handler flags', () async {
    await Snag.configure('pk_test_1', options: const SnagOptions(apiUrl: 'http://10.0.2.2:8010', flushInterval: Duration(seconds: 5), logLevel: SnagLogLevel.debug));
    final opts = host.calls['configure']![1] as OptionsData;
    expect(host.calls['configure']![0], 'pk_test_1');
    expect(opts.apiUrl, 'http://10.0.2.2:8010');
    expect(opts.flushIntervalSeconds, 5);
    expect(opts.logLevel, LogLevelData.debug);
    expect(opts.observePurchases, isTrue);
    expect(opts.autoCapture, isTrue);
    expect(opts.conversionValues, isTrue);
    expect(opts.analyticsEnabled, isTrue);
    expect(opts.collectAppleAdsAttribution, isTrue);
    expect(host.calls['setHandlers'], [false, false, false, false, false]);
  });

  test('analytics consent: starting choice, switch and read', () async {
    await Snag.configure('pk_test_1', options: const SnagOptions(analyticsEnabled: false));
    expect((host.calls['configure']![1] as OptionsData).analyticsEnabled, isFalse);
    await Snag.setAnalyticsEnabled(true);
    expect(host.calls['setAnalyticsEnabled'], [true]);
    expect(await Snag.isAnalyticsEnabled, isTrue);
  });

  test('conversion values and Apple Ads attribution can be turned off', () async {
    await Snag.configure('pk_test_1', options: const SnagOptions(conversionValues: false, collectAppleAdsAttribution: false));
    final opts = host.calls['configure']![1] as OptionsData;
    expect(opts.conversionValues, isFalse);
    expect(opts.collectAppleAdsAttribution, isFalse);
  });

  test('autoCapture can be turned off', () async {
    await Snag.configure('pk_test_1', options: const SnagOptions(autoCapture: false));
    expect((host.calls['configure']![1] as OptionsData).autoCapture, isFalse);
  });

  test('product analytics calls reach native with their arguments', () async {
    Snag.screen('Home');
    expect(host.calls['screen'], ['Home', <String, Object?>{}]);
    Snag.screen('Settings', {'tab': 'billing'});
    expect(host.calls['screen'], ['Settings', {'tab': 'billing'}]);
    Snag.onboardingStep('pick_goal', index: 2);
    expect(host.calls['onboardingStep'], ['pick_goal', 2]);
    Snag.onboardingCompleted();
    expect(host.calls['onboardingCompleted'], isEmpty);
    Snag.paywallViewed('main', placement: 'onboarding');
    expect(host.calls['paywallViewed'], ['main', 'onboarding']);
    Snag.paywallViewed('other');
    expect(host.calls['paywallViewed'], ['other', null]);
    Snag.paywallClosed('main', SnagPaywallOutcome.purchased, productId: 'pro_annual', placement: 'onboarding');
    expect(host.calls['paywallClosed'], ['main', PaywallOutcomeData.purchased, 'pro_annual', 'onboarding']);
    Snag.paywallClosed('other', SnagPaywallOutcome.restored);
    expect(host.calls['paywallClosed'], ['other', PaywallOutcomeData.restored, null, null]);
    Snag.purchaseRestored(productId: 'pro_annual');
    expect(host.calls['purchaseRestored'], ['pro_annual']);
    Snag.purchaseRestored();
    expect(host.calls['purchaseRestored'], [null]);
  });

  test('game calls reach native with their arguments', () async {
    Snag.levelStarted(3);
    expect(host.calls['levelStarted'], [3]);
    Snag.levelPaused();
    Snag.levelResumed();
    expect(host.calls.keys, containsAll(['levelPaused', 'levelResumed']));
    Snag.levelFailed(3, reason: 'time_up');
    expect(host.calls['levelFailed'], [3, 'time_up']);
    Snag.levelCompleted(3, score: 1200);
    expect(host.calls['levelCompleted'], [3, 1200]);
    Snag.levelCompleted(3);
    expect(host.calls['levelCompleted'], [3, null]);
    Snag.levelQuit(4);
    expect(host.calls['levelQuit'], [4]);
    Snag.tutorialCompleted(seconds: 41.2);
    expect(host.calls['tutorialCompleted'], [41.2]);
  });

  test('product analytics calls never throw', () async {
    host.failNext = PlatformException(code: 'not_configured');
    Snag.screen('Home');
    await Future<void>.delayed(Duration.zero);
    expect(host.calls['screen'], ['Home', <String, Object?>{}]);
  });

  test('setAttribution forwards the wire provider and the payload', () async {
    final data = {'af_status': 'Non-organic', 'media_source': 'Facebook Ads', 'campaign_id': '123', 'is_first_launch': true};
    Snag.setAttribution(data, provider: SnagAttributionProvider.appsFlyer);
    expect(host.calls['setAttribution'], [data, 'appsflyer']);
    Snag.setAttribution({'network': 'meta'}, provider: SnagAttributionProvider.custom);
    expect(host.calls['setAttribution']![1], 'custom');
    expect(SnagAttributionProvider.values.map((p) => p.wireValue), ['appsflyer', 'adjust', 'branch', 'custom']);
  });

  test('setAttribution makes the payload channel-safe', () async {
    final when = DateTime.utc(2026, 1, 2, 3, 4, 5);
    Snag.setAttribution({
      'click_time': when,
      'score': double.nan,
      'nested': {1: when, 'list': [when, 2, null]},
      'uri': Uri.parse('https://example.com/x'),
    }, provider: SnagAttributionProvider.branch);
    final sent = host.calls['setAttribution']![0] as Map<String, Object?>;
    expect(host.calls['setAttribution']![1], 'branch');
    expect(sent, {
      'click_time': '2026-01-02T03:04:05.000Z',
      'score': null,
      'nested': {'1': '2026-01-02T03:04:05.000Z', 'list': ['2026-01-02T03:04:05.000Z', 2, null]},
      'uri': 'https://example.com/x',
    });
  });

  test('setAttribution never throws', () async {
    host.failNext = PlatformException(code: 'not_configured');
    Snag.setAttribution({'network': 'tiktok'}, provider: SnagAttributionProvider.custom);
    await Future<void>.delayed(Duration.zero);
    expect(host.calls['setAttribution'], [{'network': 'tiktok'}, 'custom']);
  });

  group('ad revenue', () {
    test('micros convert exactly to a decimal string', () {
      expect(Snag.adRevenueValueFromMicros(1234), '0.001234');
      expect(Snag.adRevenueValueFromMicros(1234.0), '0.001234');
      expect(Snag.adRevenueValueFromMicros(1), '0.000001');
      expect(Snag.adRevenueValueFromMicros(2500000), '2.5');
      expect(Snag.adRevenueValueFromMicros(12000000), '12');
      expect(Snag.adRevenueValueFromMicros(0.5), '0.0000005');
      expect(Snag.adRevenueValueFromMicros(0), isNull);
      expect(Snag.adRevenueValueFromMicros(-3), isNull);
      expect(Snag.adRevenueValueFromMicros(double.nan), isNull);
    });

    test('values format as plain decimals, never exponents', () {
      expect(Snag.adRevenueValue(0.000012), '0.000012');
      expect(Snag.adRevenueValue(1.2e-7), '0.00000012');
      expect(Snag.adRevenueValue(3), '3');
      expect(Snag.adRevenueValue('0.000123000'), '0.000123');
      expect(Snag.adRevenueValue(1e-11), isNull);
      expect(Snag.adRevenueValue('1e-5'), isNull);
      expect(Snag.adRevenueValue(0), isNull);
      expect(Snag.adRevenueValue(true), isNull);
    });

    test('trackAdRevenueMicros sends the payload with google_mobile_ads precision mapped by name', () async {
      Snag.trackAdRevenueMicros(
          valueMicros: 1234.0, currency: 'usd', precision: FakePrecisionType.publisherProvided, format: 'rewarded',
          adUnitId: 'ca-app-pub-1/2');
      expect(host.calls['trackAdRevenue'],
          ['0.001234', 'USD', 'publisher_provided', 'admob', 'rewarded', 'ca-app-pub-1/2', null]);
    });

    test('trackAdRevenue takes numbers, strings, AdMob ints and defaults', () async {
      Snag.trackAdRevenue(value: '0.5', currency: 'EUR', precision: 3, network: 'applovin', format: 'banner',
          adUnitId: '', placement: 'home');
      expect(host.calls['trackAdRevenue'], ['0.5', 'EUR', 'precise', 'applovin', 'banner', null, 'home']);
      Snag.trackAdRevenue(value: 0.01, currency: 'USD', format: 'interstitial');
      expect(host.calls['trackAdRevenue'], ['0.01', 'USD', 'unknown', 'admob', 'interstitial', null, null]);
      Snag.trackAdRevenue(value: 0.02, currency: 'USD', precision: SnagAdRevenuePrecision.estimated, format: 'native');
      expect(host.calls['trackAdRevenue']![2], 'estimated');
    });

    test('zero value or blank currency is ignored', () async {
      Snag.trackAdRevenue(value: 0, currency: 'USD', format: 'banner');
      Snag.trackAdRevenueMicros(valueMicros: 0, currency: 'USD', format: 'banner');
      Snag.trackAdRevenue(value: 0.1, currency: ' ', format: 'banner');
      expect(host.calls.containsKey('trackAdRevenue'), isFalse);
    });

    test('never throws', () async {
      host.failNext = PlatformException(code: 'invalid_value');
      Snag.trackAdRevenue(value: 0.1, currency: 'USD', format: 'banner');
      await Future<void>.delayed(Duration.zero);
    });
  });

  test('every paywall outcome maps to the bridge enum by name', () {
    for (final o in SnagPaywallOutcome.values) {
      expect(PaywallOutcomeData.values[o.index].name, o.name);
    }
  });

  test('identify sends traits and returns the user', () async {
    host.user = UserData(id: 'eu_2', userId: 'u_9', anonymous: false, email: 'a@b.co', attributes: {'plan': 'annual'}, appAccountToken: 'tok');
    final user = await Snag.identify('u_9', userHash: 'h', traits: const SnagTraits(email: 'a@b.co', attributes: {'plan': 'annual', 'streak': 4}));
    final traits = host.calls['identify']![2] as TraitsData;
    expect(host.calls['identify']![0], 'u_9');
    expect(host.calls['identify']![1], 'h');
    expect(traits.email, 'a@b.co');
    expect(traits.attributes, {'plan': 'annual', 'streak': 4});
    expect(user.userId, 'u_9');
    expect(user.anonymous, isFalse);
    expect(user.attributes['plan'], 'annual');
    expect(user.appAccountToken, 'tok');
  });

  test('reportPurchase passes the product and the Google Play details through', () async {
    await Snag.reportPurchase(productId: 'pro_annual', purchaseToken: 'tok_1', orderId: 'GPA.1');
    expect(host.calls['reportPurchase'], ['pro_annual', 'tok_1', 'GPA.1']);
    await Snag.reportPurchase(productId: 'pro_annual');
    expect(host.calls['reportPurchase'], ['pro_annual', null, null]);
  });

  test('reportPurchase throws when the purchase could not be reported', () async {
    host.failNext = PlatformException(code: 'network', message: 'offline');
    await expectLater(Snag.reportPurchase(productId: 'pro_annual', purchaseToken: 'tok_1'),
        throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'network')));
  });

  test('native errors surface as PlatformException', () async {
    host.failNext = PlatformException(code: 'network', message: 'offline');
    await expectLater(Snag.identify('u'), throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'network')));
  });

  test('track and present calls never throw', () async {
    host.failNext = PlatformException(code: 'not_configured');
    Snag.track('session_completed', {'minutes': 10});
    await Future<void>.delayed(Duration.zero);
    expect(host.calls['track'], ['session_completed', {'minutes': 10}]);
    Snag.presentMessenger(conversationId: 'cv_1');
    expect(host.calls['presentMessenger'], ['cv_1', false]);
  });

  test('presentFeedback reaches native and never throws', () async {
    Snag.presentFeedback();
    expect(host.calls['presentFeedback'], isEmpty);
    host.failNext = PlatformException(code: 'not_configured');
    Snag.presentFeedback();
    await Future<void>.delayed(Duration.zero);
  });

  test('cancel flow result maps to the public enum', () async {
    host.cancelResult = CancelFlowResultData.saved;
    expect(await Snag.presentCancelFlow(), SnagCancelFlowResult.saved);
  });

  test('theme is sent as ARGB', () async {
    await Snag.setTheme(const SnagTheme(primary: Color(0xFF4F46E5), colorScheme: SnagColorScheme.dark));
    final t = host.calls['setTheme']![0] as AppearanceData;
    expect(t.primary, 0xFF4F46E5);
    expect(t.onPrimary, 0xFFFFFFFF);
    expect(t.colorScheme, 'dark');
  });

  test('setting a handler tells native which ones exist', () async {
    Snag.onDeepLink = (_) {};
    await Future<void>.delayed(Duration.zero);
    expect(host.calls['setHandlers'], [true, false, false, false, false]);
    Snag.purchaseHandler = (_) async => true;
    await Future<void>.delayed(Duration.zero);
    expect(host.calls['setHandlers'], [true, false, false, true, false]);
    Snag.onDeepLink = null;
    await Future<void>.delayed(Duration.zero);
    expect(host.calls['setHandlers'], [false, false, false, true, false]);
  });

  group('referrals', () {
    ReferralRewardData rewardData({String kind = 'offer_code', String status = 'ready'}) => ReferralRewardData(
      id: 'rr_1',
      role: 'invitee',
      kind: kind,
      label: '1 month free',
      status: status,
      code: 'ABC123',
      redeemUrl: 'https://apps.apple.com/redeem?ctx=offercodes&code=ABC123',
      createdAtMillis: DateTime.utc(2026, 12, 1, 10, 30).millisecondsSinceEpoch,
    );

    test('info maps every field', () async {
      host.info = ReferralInfoData(
        enabled: true,
        code: 'ANNA42',
        url: 'https://snag.cx/r/ANNA42',
        shareText: 'Join me: https://snag.cx/r/ANNA42',
        inviteeReward: ReferralRewardSummaryData(kind: 'offer_code', label: '1 month free'),
        referrerReward: ReferralRewardSummaryData(kind: 'custom', label: '500 coins'),
        invited: 3,
        qualified: 1,
        referredBy: 'BOB7',
        rewards: [rewardData()],
      );
      final info = await Snag.referrals.info();
      expect(info.enabled, isTrue);
      expect(info.code, 'ANNA42');
      expect(info.url, 'https://snag.cx/r/ANNA42');
      expect(info.shareText, contains('ANNA42'));
      expect(info.inviteeReward, const SnagReferralRewardSummary(kind: 'offer_code', label: '1 month free'));
      expect(info.referrerReward.label, '500 coins');
      expect(info.invited, 3);
      expect(info.qualified, 1);
      expect(info.referredBy, 'BOB7');
      final r = info.rewards.single;
      expect(r.id, 'rr_1');
      expect(r.redeemUrl, startsWith('https://apps.apple.com/redeem'));
      expect(r.createdAt, DateTime.utc(2026, 12, 1, 10, 30));
      expect(r.createdAt.isUtc, isTrue);
      expect(r.isRedeemable, isTrue);
    });

    test('rewards round-trip through the bridge model', () {
      final r = SnagReferralReward.fromData(rewardData(kind: 'custom'));
      final back = SnagReferralReward.fromData(r.toData());
      expect(back, r);
      expect(r.toData().createdAtMillis, rewardData().createdAtMillis);
      expect(SnagReferralReward.fromData(rewardData(status: 'waiting_for_code')).isRedeemable, isFalse);
      expect(SnagReferralReward.fromData(rewardData(status: 'redeemed')).isRedeemable, isFalse);
    });

    test('claim sends the code and source and maps the result', () async {
      host.claimResult = ReferralClaimResultData(status: 'claimed', reward: rewardData());
      final res = await Snag.referrals.claim('anna42');
      expect(host.calls['claimReferral'], ['anna42', ReferralSourceData.manual]);
      expect(res.isRejected, isFalse);
      expect(res.reward!.code, 'ABC123');

      host.claimResult = ReferralClaimResultData(status: 'rejected', rejectReason: 'self');
      final rejected = await Snag.referrals.claim('ANNA42', source: SnagReferralSource.link);
      expect(host.calls['claimReferral'], ['ANNA42', ReferralSourceData.link]);
      expect(rejected.isRejected, isTrue);
      expect(rejected.rejectReason, 'self');
      expect(rejected.reward, isNull);
      for (final s in SnagReferralSource.values) {
        expect(ReferralSourceData.values[s.index].name, s.name);
      }
    });

    test('handle takes a Uri or a String and never throws on native errors', () async {
      expect(await Snag.referrals.handle(Uri.parse('https://snag.cx/r/ANNA42')), isTrue);
      expect(host.calls['handleReferralLink'], ['https://snag.cx/r/ANNA42']);
      expect(await Snag.referrals.handle('myapp://referral?snag_ref=ANNA42'), isTrue);
      expect(await Snag.referrals.handle('https://example.com/other'), isFalse);
      host.failNext = PlatformException(code: 'not_configured');
      expect(await Snag.referrals.handle('snag://referrals'), isFalse);
      expect(() => Snag.referrals.handle(42), throwsArgumentError);
    });

    test('redeem, markShown, share and presentSheet reach native', () async {
      final r = SnagReferralReward.fromData(rewardData());
      expect(await Snag.referrals.redeem(r), isTrue);
      expect((host.calls['redeemReferralReward']![0] as ReferralRewardData).id, 'rr_1');
      Snag.referrals.markShown(r);
      expect((host.calls['markReferralRewardShown']![0] as ReferralRewardData).status, 'ready');
      Snag.referrals.share();
      expect(host.calls['shareReferral'], isEmpty);
      host.failNext = PlatformException(code: 'no_activity');
      Snag.referrals.presentSheet();
      await Future<void>.delayed(Duration.zero);
      expect(host.calls['presentReferralSheet'], isEmpty);
    });

    test('setting onCustomReward tells native', () async {
      Snag.referrals.onCustomReward = (_) => true;
      await Future<void>.delayed(Duration.zero);
      expect(host.calls['setHandlers'], [false, false, false, false, true]);
      expect(Snag.referrals.onCustomReward, isNotNull);
      Snag.referrals.onCustomReward = null;
      await Future<void>.delayed(Duration.zero);
      expect(host.calls['setHandlers'], [false, false, false, false, false]);
    });
  });

  group('feature flags', () {
    setUp(() => host.flagValues = {
          'new_onboarding': true,
          'paywall_copy': 'Start your free week',
          'free_lessons': 5,
          'price_multiplier': 1.5,
          'paywall_plans': <Object?, Object?>{
            'plans': [<Object?, Object?>{'id': 'annual', 'trial': true}],
          },
          'tiers': ['free', 'pro'],
        });

    test('flag reaches native with its default', () async {
      expect(await Snag.flag('new_onboarding', defaultValue: false), isTrue);
      expect(host.calls['flag'], ['new_onboarding', false]);
      expect(await Snag.flag('missing', defaultValue: true), isTrue);
    });

    test('config dispatches on the default type to the native typed read', () async {
      host.calls.clear();
      final String copy = await Snag.config('paywall_copy', 'Start your free trial');
      expect(copy, 'Start your free week');
      expect(host.calls['configString'], ['paywall_copy', 'Start your free trial']);

      final int lessons = await Snag.config('free_lessons', 3);
      expect(lessons, 5);
      expect(host.calls['configInt'], ['free_lessons', 3]);

      final double multiplier = await Snag.config('price_multiplier', 1.0);
      expect(multiplier, 1.5);
      expect(host.calls['configDouble'], ['price_multiplier', 1.0]);
      expect(await Snag.config('free_lessons', 0.0), 5.0);

      final bool onboarding = await Snag.config('new_onboarding', false);
      expect(onboarding, isTrue);
      expect(host.calls['flag'], ['new_onboarding', false]);
    });

    test('config returns the default on a type mismatch or unknown key', () async {
      expect(await Snag.config('price_multiplier', 3), 3); // 1.5 isn't integral
      expect(await Snag.config('paywall_copy', 7), 7);
      expect(await Snag.config('missing', 'fallback'), 'fallback');
    });

    test('config rejects defaults that are not String, int, double or bool', () async {
      await expectLater(Snag.config('paywall_plans', const <String, Object?>{}), throwsArgumentError);
      expect(host.calls.containsKey('configJson'), isFalse);
    });

    test('reads return the default when native fails', () async {
      host.failNext = PlatformException(code: 'channel-error');
      expect(await Snag.config('free_lessons', 3), 3);
      host.failNext = PlatformException(code: 'channel-error');
      expect(await Snag.flag('new_onboarding', defaultValue: false), isFalse);
      host.failNext = PlatformException(code: 'channel-error');
      expect(await Snag.configJson('paywall_plans'), isNull);
      host.failNext = PlatformException(code: 'channel-error');
      expect(await Snag.flagVariant('new_onboarding'), isNull);
      host.failNext = PlatformException(code: 'channel-error');
      expect(await Snag.flags(), isEmpty);
    });

    test('configJson returns maps and lists with string keys all the way down', () async {
      final plans = await Snag.configJson('paywall_plans');
      expect(host.calls['configJson'], ['paywall_plans']);
      expect(plans, isA<Map<String, Object?>>());
      final list = (plans! as Map<String, Object?>)['plans']! as List<Object?>;
      expect(list.single, isA<Map<String, Object?>>());
      expect(list.single, {'id': 'annual', 'trial': true});
      expect(await Snag.configJson('tiers'), ['free', 'pro']);
      expect(await Snag.configJson('paywall_copy'), isNull);
      expect(await Snag.configJson('missing'), isNull);
    });

    test('flagVariant, flags and refreshFlags', () async {
      expect(await Snag.flagVariant('paywall_copy'), 'v2');
      expect(await Snag.flagVariant('missing'), isNull);
      final all = await Snag.flags();
      expect(all['free_lessons'], 5);
      expect(all['paywall_plans'], isA<Map<String, Object?>>());
      expect((await Snag.refreshFlags())['paywall_copy'], 'Start your free week');
      host.failNext = PlatformException(code: 'network');
      await expectLater(Snag.refreshFlags(), throwsA(isA<PlatformException>()));
    });

    test('flagsChanged registers the native listener on the first listener and cancels it after the last', () async {
      final listening = <bool>[];
      final calls = host.calls;
      Future<void> settle() => Future<void>.delayed(Duration.zero);
      void record() {
        final c = calls.remove('setFlagsListening');
        if (c != null) listening.add(c.single! as bool);
      }

      final a = Snag.flagsChanged.listen((_) {});
      await settle();
      record();
      final b = Snag.flagsChanged.listen((_) {});
      await settle();
      record();
      expect(listening, [true]);
      await a.cancel();
      await settle();
      record();
      expect(listening, [true]);
      await b.cancel();
      await settle();
      record();
      expect(listening, [true, false]);

      final c = Snag.flagsChanged.listen((_) {});
      await settle();
      record();
      expect(listening, [true, false, true]);
      await c.cancel();
      await settle();
      record();
      expect(listening, [true, false, true, false]);
    });

    test('native flag changes arrive on flagsChanged', () async {
      final next = Snag.flagsChanged.first;
      await Future<void>.delayed(Duration.zero);
      await _send('onFlagsChanged', [
        {
          'new_onboarding': false,
          'paywall_plans': {'plans': []},
        },
      ]);
      final flags = await next;
      expect(flags['new_onboarding'], isFalse);
      expect(flags['paywall_plans'], isA<Map<String, Object?>>());
      await Future<void>.delayed(Duration.zero);
      expect(host.calls['setFlagsListening'], [false]);
    });
  });

  test('non-Snag notifications are not sent to native', () async {
    expect(await Snag.handleNotification({'aps': {}}), isFalse);
    expect(host.calls.containsKey('handleNotification'), isFalse);
    expect(await Snag.handleNotification({'snag': '{"type":"reply"}'}), isTrue);
  });

  group('native → Dart', () {
    setUp(() async => Snag.configure('pk_test_1'));

    test('user and unread changes arrive on streams', () async {
      final users = Snag.userChanges.first;
      final counts = Snag.unreadCountChanges.first;
      await _send('onUserChange', [UserData(id: 'eu_5', anonymous: true, attributes: {})]);
      await _send('onUnreadCountChange', [7]);
      expect((await users).id, 'eu_5');
      expect(await counts, 7);
    });

    test('deep links and paywall requests reach Dart handlers', () async {
      String? link;
      String? placement = 'unset';
      Snag.onDeepLink = (url) => link = url;
      Snag.onPaywallRequested = (p) => placement = p;
      await _send('onDeepLink', ['myapp://plans']);
      await _send('onPaywallRequested', [null]);
      expect(link, 'myapp://plans');
      expect(placement, isNull);
    });

    test('purchase asks the Dart handler and returns its answer', () async {
      SnagOfferPurchase? got;
      Snag.purchaseHandler = (p) async {
        got = p;
        return true;
      };
      final reply = await _send('purchase', [
        OfferPurchaseData(
          offer: OfferData(id: 'of_1', key: 'annual_save50', title: '', body: '', cta: '', price: '', was: '', productId: 'annual', iosOfferId: 'save50', androidOfferId: '', androidBasePlanId: '', offerType: 'promotional'),
          accountToken: 'tok',
        ),
      ]);
      expect(reply, true);
      expect(got!.offer.key, 'annual_save50');
      expect(got!.accountToken, 'tok');
    });

    test('custom referral rewards ask the Dart handler (sync or async) and return its answer', () async {
      final reward = ReferralRewardData(id: 'rr_9', role: 'referrer', kind: 'custom', label: '500 coins', status: 'ready',
          value: '500', createdAtMillis: 0);
      expect(await _send('onCustomReward', [reward]), false); // no handler
      SnagReferralReward? got;
      Snag.referrals.onCustomReward = (r) {
        got = r;
        return true;
      };
      expect(await _send('onCustomReward', [reward]), true);
      expect(got!.value, '500');
      expect(got!.createdAt, DateTime.utc(1970));
      Snag.referrals.onCustomReward = (r) async => false;
      expect(await _send('onCustomReward', [reward]), false);
      Snag.referrals.onCustomReward = (r) => throw StateError('boom');
      expect(await _send('onCustomReward', [reward]), false);
    });
  });
}

/// Delivers a native → Dart call through the generated channel handlers, as the platform side would.
Future<Object?> _send(String method, List<Object?> args) async {
  const codec = SnagHostApi.pigeonChannelCodec;
  ByteData? reply;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
    'dev.flutter.pigeon.snag_flutter.SnagFlutterApi.$method',
    codec.encodeMessage(args),
    (data) => reply = data,
  );
  final decoded = codec.decodeMessage(reply) as List<Object?>?;
  return decoded == null || decoded.isEmpty ? null : decoded.first;
}

/// Stands in for google_mobile_ads' `PrecisionType` (same names, no dependency).
enum FakePrecisionType { unknown, estimated, publisherProvided, precise }
