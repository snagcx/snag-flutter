import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snag_flutter/snag_flutter.dart';

// Unattended smoke run against a local API, for simulators you can't tap:
//   flutter run -t lib/smoke.dart --dart-define=SNAG_APP_KEY=pk_… --dart-define=SNAG_API_URL=http://localhost:8010 \
//     --dart-define=SMOKE_SCREEN=messenger   (or cancel)
// Each step prints "SMOKE <step>: <result>".
const appKey = String.fromEnvironment('SNAG_APP_KEY');
const apiUrl = String.fromEnvironment('SNAG_API_URL', defaultValue: 'http://localhost:8010');
const screen = String.fromEnvironment('SMOKE_SCREEN', defaultValue: 'messenger');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('Snag smoke test')))));

  Future<void> step(String name, Future<Object?> Function() call) async {
    try {
      debugPrint('SMOKE $name: ${await call() ?? 'ok'}');
    } on PlatformException catch (e) {
      debugPrint('SMOKE $name: FAILED ${e.code} ${e.message}');
    }
  }

  Snag.userChanges.listen((u) => debugPrint('SMOKE userChanges: $u'));
  await step('configure', () => Snag.configure(appKey, options: const SnagOptions(apiUrl: apiUrl, logLevel: SnagLogLevel.debug)));
  await step('nativeSdkVersion', () => Snag.nativeSdkVersion);
  await step('identify', () => Snag.identify('demo-ios-1',
      traits: const SnagTraits(name: 'Demo iOS', attributes: {'plan': 'annual', 'streak': 3})));
  await step('setTheme', () => Snag.setTheme(const SnagTheme(primary: Color(0xFF4F46E5))));
  await step('track', () async => Snag.track('smoke_tested', {'platform': 'ios', 'n': 1}));
  await step('flush', Snag.flush);
  await step('currentUser', () => Snag.currentUser);
  await step('appAccountToken', () => Snag.appAccountToken);
  await step('unreadCount', () => Snag.unreadCount);
  await step('deleteUser (expect unsupported on iOS)', Snag.deleteUser);
  if (screen == 'cancel') {
    await step('presentCancelFlow', Snag.presentCancelFlow);
  } else {
    await step('presentMessenger', () async => Snag.presentMessenger());
  }
}
