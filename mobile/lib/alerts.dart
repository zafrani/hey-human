import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// One alert an agent sent through Hey Human.
class AlertEntry {
  const AlertEntry({
    required this.id,
    required this.time,
    this.sound = '',
    this.from = '',
    this.message = '',
    this.details = '',
    this.host = '',
    this.dir = '',
  });

  final String id;
  final DateTime time;
  final String sound;
  final String from;
  final String message;
  final String details;
  final String host;
  final String dir;

  /// Builds an alert from the data fields of a push message, where every
  /// value is a string. The Mac sends `time` as seconds since 1970.
  factory AlertEntry.fromPush(Map<String, dynamic> data) {
    final seconds = double.tryParse('${data['time'] ?? ''}');
    final time = seconds == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round());
    final id = '${data['id'] ?? ''}';
    return AlertEntry(
      id: id.isEmpty ? '${time.microsecondsSinceEpoch}' : id,
      time: time,
      sound: '${data['sound'] ?? ''}',
      from: '${data['from'] ?? ''}',
      message: '${data['message'] ?? ''}',
      details: '${data['details'] ?? ''}',
      host: '${data['host'] ?? ''}',
      dir: '${data['dir'] ?? ''}',
    );
  }

  factory AlertEntry.fromJson(Map<String, dynamic> json) => AlertEntry(
        id: json['id'] as String,
        time: DateTime.fromMillisecondsSinceEpoch(json['time'] as int),
        sound: json['sound'] as String? ?? '',
        from: json['from'] as String? ?? '',
        message: json['message'] as String? ?? '',
        details: json['details'] as String? ?? '',
        host: json['host'] as String? ?? '',
        dir: json['dir'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'time': time.millisecondsSinceEpoch,
        'sound': sound,
        'from': from,
        'message': message,
        'details': details,
        'host': host,
        'dir': dir,
      };
}

/// The alerts kept on this phone, newest first.
///
/// Stored in shared preferences because alerts are also saved by the push
/// handler that runs while the app is closed, in a separate isolate. Every
/// call re-reads from disk for that reason.
class AlertStore {
  static const _key = 'alerts';
  static const _limit = 200;

  static Future<List<AlertEntry>> load() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((item) => AlertEntry.fromJson(item as Map<String, dynamic>))
          .toList();
    } on Object {
      return []; // unreadable history is not worth crashing over
    }
  }

  static Future<void> _save(List<AlertEntry> alerts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(alerts.map((a) => a.toJson()).toList()));
  }

  /// Adds an alert unless one with the same id is already stored.
  static Future<void> add(AlertEntry alert) async {
    final alerts = await load();
    if (alerts.any((existing) => existing.id == alert.id)) return;
    alerts.insert(0, alert);
    alerts.sort((a, b) => b.time.compareTo(a.time));
    await _save(alerts.take(_limit).toList());
  }

  static Future<void> remove(String id) async {
    final alerts = await load();
    await _save(alerts.where((alert) => alert.id != id).toList());
  }

  static Future<void> clear() => _save([]);
}
