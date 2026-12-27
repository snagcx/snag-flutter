import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snag_flutter_ads/snag_flutter_ads.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('cx.snag.flutter/ads');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'isTrackingAllowed' ? false : null;
    });
  });

  test('forwards each call to the native SnagAds', () async {
    await SnagAds.enable();
    await SnagAds.setTrackingAllowed(false);
    expect(await SnagAds.isTrackingAllowed, isFalse);
    await SnagAds.trackingAuthorizationDidChange();
    expect(calls.map((c) => c.method), ['enable', 'setTrackingAllowed', 'isTrackingAllowed', 'trackingAuthorizationDidChange']);
    expect(calls[1].arguments, {'allowed': false});
  });
}
