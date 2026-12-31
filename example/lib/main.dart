import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snag_flutter/snag_flutter.dart';

// Run against a local API:
//   flutter run --dart-define=SNAG_APP_KEY=pk_… --dart-define=SNAG_API_URL=http://10.0.2.2:8010   (Android emulator)
//   flutter run --dart-define=SNAG_APP_KEY=pk_… --dart-define=SNAG_API_URL=http://localhost:8010  (iOS simulator)
const appKey = String.fromEnvironment('SNAG_APP_KEY', defaultValue: 'pk_test_example');
const apiUrl = String.fromEnvironment('SNAG_API_URL', defaultValue: 'https://api.snag.cx');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Before configure, so it also receives the tap that launched the app.
  Snag.onNotificationOpened = (n) => debugPrint('Notification opened: ${n.kind.name} ${n.deliveryId ?? ''} ${n.link ?? ''}');
  await Snag.configure(appKey, options: const SnagOptions(apiUrl: apiUrl, logLevel: SnagLogLevel.debug));
  Snag.onDeepLink = (url) => debugPrint('Deep link: $url');
  Snag.onPaywallRequested = (placement) => debugPrint('Paywall requested: $placement');
  Snag.referrals.onCustomReward = (reward) {
    debugPrint('Grant custom referral reward: ${reward.value}');
    return true;
  };
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Snag example',
    theme: ThemeData(colorSchemeSeed: const Color(0xFF4F46E5)),
    home: const HomePage(),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  SnagUser? _user;
  int _unread = 0;
  String _status = '';
  final _subs = <StreamSubscription<Object?>>[];
  final _userId = TextEditingController(text: 'demo-user-1');

  @override
  void initState() {
    super.initState();
    _subs.add(Snag.userChanges.listen((u) => setState(() => _user = u)));
    _subs.add(Snag.unreadCountChanges.listen((n) => setState(() => _unread = n)));
    Snag.currentUser.then((u) => mounted ? setState(() => _user = u) : null);
    Snag.unreadCount.then((n) => mounted ? setState(() => _unread = n) : null);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _userId.dispose();
    super.dispose();
  }

  Future<void> _run(String label, Future<Object?> Function() call) async {
    setState(() => _status = '$label…');
    try {
      final r = await call();
      setState(() => _status = '$label: ${r ?? 'done'}');
    } on PlatformException catch (e) {
      setState(() => _status = '$label failed: ${e.code} ${e.message ?? ''}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = _user;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Snag example'),
        actions: [
          IconButton(
            tooltip: 'Messages',
            onPressed: Snag.presentMessenger,
            icon: Badge(isLabelVisible: _unread > 0, label: Text('$_unread'), child: const Icon(Icons.chat_bubble_outline)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(u == null ? 'No session yet' : '${u.anonymous ? 'Anonymous' : u.userId} · ${u.id}',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 16),
          TextField(controller: _userId, decoration: const InputDecoration(labelText: 'User id', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
              onPressed: () => _run('Identify', () => Snag.identify(_userId.text,
                  traits: const SnagTraits(name: 'Demo User', attributes: {'plan': 'annual'}))),
              child: const Text('Identify'),
            ),
            OutlinedButton(onPressed: () => _run('Log out', Snag.logout), child: const Text('Log out')),
          ]),
          const Divider(height: 32),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(
              onPressed: () {
                Snag.track('example_button_tapped', {'screen': 'home'});
                setState(() => _status = 'Tracked example_button_tapped');
              },
              child: const Text('Track event'),
            ),
            OutlinedButton(onPressed: () => _run('Flush', Snag.flush), child: const Text('Flush events')),
            OutlinedButton(onPressed: Snag.presentMessenger, child: const Text('Messenger')),
            OutlinedButton(onPressed: Snag.presentHelpCenter, child: const Text('Help center')),
            OutlinedButton(onPressed: Snag.presentFeedback, child: const Text('Feedback')),
            OutlinedButton(onPressed: () => _run('Cancel flow', Snag.presentCancelFlow), child: const Text('Cancel flow')),
            OutlinedButton(onPressed: Snag.checkForInAppMessages, child: const Text('Check in-app messages')),
            OutlinedButton(onPressed: Snag.referrals.presentSheet, child: const Text('Invite friends')),
            OutlinedButton(onPressed: Snag.referrals.share, child: const Text('Share invite link')),
            OutlinedButton(onPressed: () => _run('Referral info', Snag.referrals.info), child: const Text('Referral info')),
          ]),
          const SizedBox(height: 24),
          Text(_status, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
