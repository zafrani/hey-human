import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import 'alerts.dart';
import 'push.dart';

const navy = Color(0xFF1E2A5E);
const orange = Color(0xFFFF8A3D);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Push.start();
  runApp(const HeyHumanApp());
}

class HeyHumanApp extends StatelessWidget {
  const HeyHumanApp({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: navy,
            secondary: orange,
            brightness: brightness,
          ),
          useMaterial3: true,
        );
    return MaterialApp(
      title: 'Hey Human',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  List<AlertEntry> _alerts = [];
  String _code = '';
  bool _loading = true;
  final _subscriptions = <StreamSubscription<RemoteMessage>>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
    if (Push.available) {
      // A push that arrives while the app is on screen is not shown by
      // Android, so add it to the list and point it out here.
      _subscriptions.add(FirebaseMessaging.onMessage.listen((message) async {
        final alert = AlertEntry.fromPush(message.data);
        await AlertStore.add(alert);
        await _reload();
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(_headline(alert))));
      }));
      // Opening the app from a notification: make sure that alert is listed.
      _subscriptions.add(FirebaseMessaging.onMessageOpenedApp.listen(_addFromTap));
      FirebaseMessaging.instance.getInitialMessage().then((message) {
        if (message != null) _addFromTap(message);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  /// Alerts saved while the app was in the background show up on return.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  Future<void> _addFromTap(RemoteMessage message) async {
    await AlertStore.add(AlertEntry.fromPush(message.data));
    await _reload();
  }

  Future<void> _reload() async {
    final alerts = await AlertStore.load();
    final code = await Push.pairedCode();
    if (!mounted) return;
    setState(() {
      _alerts = alerts;
      _code = code;
      _loading = false;
    });
  }

  Future<void> _remove(AlertEntry alert) async {
    setState(() => _alerts = _alerts.where((a) => a.id != alert.id).toList());
    await AlertStore.remove(alert.id);
  }

  Future<void> _clear() async {
    setState(() => _alerts = []);
    await AlertStore.clear();
  }

  Future<void> _openPairing() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PairingPage(currentCode: _code)),
    );
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final paired = _code.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hey Human'),
        backgroundColor: navy,
        foregroundColor: Colors.white,
        actions: [
          if (_alerts.isNotEmpty)
            IconButton(
              tooltip: 'Clear all alerts',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _clear,
            ),
          if (Push.available)
            IconButton(
              tooltip: 'Pairing',
              icon: const Icon(Icons.link),
              onPressed: _openPairing,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : !Push.available
              ? const _Notice(
                  icon: Icons.build_circle_outlined,
                  title: 'This build can\u2019t receive alerts yet',
                  body: 'It was built without a Firebase configuration file. '
                      'Add google-services.json to mobile/android/app and build '
                      'the app again. The Hey Human README has the steps.',
                )
              : !paired
                  ? _Notice(
                      icon: Icons.link,
                      title: 'Pair with your Mac',
                      body: 'Enter the pairing code from Hey Human on your Mac '
                          'to start getting your agents\u2019 alerts here.',
                      action: FilledButton(
                        onPressed: _openPairing,
                        child: const Text('Enter Pairing Code'),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _reload,
                      child: _alerts.isEmpty
                          ? ListView(
                              children: const [
                                SizedBox(height: 120),
                                _Notice(
                                  icon: Icons.notifications_none,
                                  title: 'No alerts',
                                  body: 'When an agent calls Hey Human, the '
                                      'alert appears here and as a notification.',
                                ),
                              ],
                            )
                          : ListView.separated(
                              itemCount: _alerts.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final alert = _alerts[index];
                                return Dismissible(
                                  key: ValueKey(alert.id),
                                  onDismissed: (_) => _remove(alert),
                                  background: Container(
                                    color: Theme.of(context).colorScheme.errorContainer,
                                  ),
                                  child: AlertTile(alert: alert),
                                );
                              },
                            ),
                    ),
    );
  }
}

String _headline(AlertEntry alert) {
  final who = alert.from.isEmpty ? 'Unnamed caller' : alert.from;
  return alert.message.isEmpty ? who : '$who: ${alert.message}';
}

String _formatTime(DateTime time) {
  final now = DateTime.now();
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final clock = '$hour:${time.minute.toString().padLeft(2, '0')} ${time.hour < 12 ? 'AM' : 'PM'}';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(time.year, time.month, time.day);
  final daysAgo = today.difference(day).inDays;
  if (daysAgo == 0) return clock;
  if (daysAgo == 1) return 'Yesterday, $clock';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${months[time.month - 1]} ${time.day}, $clock';
}

class AlertTile extends StatelessWidget {
  const AlertTile({super.key, required this.alert});

  final AlertEntry alert;

  (IconData, Color) get _style => switch (alert.sound.toLowerCase()) {
        'done' => (Icons.check_circle, Colors.green),
        'error' => (Icons.dangerous, Colors.red),
        'input' => (Icons.help, Colors.blue),
        'warning' => (Icons.warning_amber_rounded, Colors.orange),
        _ => (Icons.notifications, Colors.grey),
      };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final (icon, color) = _style;

    Widget origin(IconData symbol, String value) => Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: [
              Icon(symbol, size: 14, color: muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: muted),
                ),
              ),
            ],
          ),
        );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        alert.from.isEmpty ? 'Unnamed caller' : alert.from,
                        style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(_formatTime(alert.time), style: text.bodySmall?.copyWith(color: muted)),
                  ],
                ),
                if (alert.message.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(alert.message, style: text.bodyMedium),
                  ),
                if (alert.details.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(alert.details, style: text.bodyMedium?.copyWith(color: muted)),
                  ),
                if (alert.message.isEmpty && alert.details.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Played \u201c${alert.sound.isEmpty ? 'sound' : alert.sound}\u201d with no message',
                      style: text.bodyMedium?.copyWith(color: muted),
                    ),
                  ),
                const SizedBox(height: 4),
                if (alert.host.isNotEmpty) origin(Icons.computer, alert.host),
                if (alert.dir.isNotEmpty) origin(Icons.folder_outlined, alert.dir),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.title, required this.body, this.action});

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(title, style: text.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(body, style: text.bodyMedium, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

class PairingPage extends StatefulWidget {
  const PairingPage({super.key, required this.currentCode});

  final String currentCode;

  @override
  State<PairingPage> createState() => _PairingPageState();
}

class _PairingPageState extends State<PairingPage> {
  late final _controller = TextEditingController(text: widget.currentCode);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      error = await work();
    } on Object catch (problem) {
      error = 'That didn\u2019t work: $problem';
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Future<void> _pair() => _run(() async {
        final code = Push.normalize(_controller.text);
        if (code.length != 12) {
          return 'A pairing code has 12 letters and digits. Check it against your Mac.';
        }
        final allowed = await Push.pair(code);
        return allowed
            ? null
            : 'Notifications are turned off for Hey Human. Turn them on in your '
                'phone\u2019s settings, then try again.';
      });

  Future<void> _unpair() => _run(() async {
        await Push.unpair();
        return null;
      });

  @override
  Widget build(BuildContext context) {
    final paired = widget.currentCode.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pairing'),
        backgroundColor: navy,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            'On your Mac, click the Hey Human icon, open Settings, and find '
            'the pairing code under Phone Alerts. Enter it here.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _controller,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _pair(),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 20, letterSpacing: 2),
            decoration: InputDecoration(
              labelText: 'Pairing code',
              border: const OutlineInputBorder(),
              errorText: _error,
              errorMaxLines: 4,
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _pair,
            child: Text(paired ? 'Update Pairing' : 'Pair'),
          ),
          if (paired) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : _unpair,
              child: const Text('Stop Getting Alerts on This Phone'),
            ),
          ],
          if (_busy) ...[
            const SizedBox(height: 20),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }
}
