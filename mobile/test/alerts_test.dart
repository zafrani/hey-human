import 'package:flutter_test/flutter_test.dart';
import 'package:hey_human/alerts.dart';
import 'package:hey_human/push.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('an alert is rebuilt from the string fields of a push', () {
    final alert = AlertEntry.fromPush({
      'id': '1798235353672',
      'time': '1798235353.672993',
      'sound': 'error',
      'from': 'Claude Code: login refactor',
      'message': 'The tests are failing',
      'details': '3 of 41 fail',
      'host': 'studio-mac',
      'dir': '/code/shop',
    });
    expect(alert.id, '1798235353672');
    expect(alert.time.millisecondsSinceEpoch, 1798235353673);
    expect(alert.sound, 'error');
    expect(alert.from, 'Claude Code: login refactor');
    expect(alert.details, '3 of 41 fail');
  });

  test('a push with no fields still makes a usable alert', () {
    final alert = AlertEntry.fromPush({});
    expect(alert.id, isNotEmpty);
    expect(alert.from, '');
  });

  test('alerts are stored newest first, without duplicates', () async {
    await AlertStore.add(AlertEntry.fromPush({'id': 'a', 'time': '100', 'from': 'old'}));
    await AlertStore.add(AlertEntry.fromPush({'id': 'b', 'time': '200', 'from': 'new'}));
    await AlertStore.add(AlertEntry.fromPush({'id': 'a', 'time': '100', 'from': 'old again'}));
    final alerts = await AlertStore.load();
    expect(alerts.map((a) => a.id), ['b', 'a']);
    expect(alerts.last.from, 'old');
  });

  test('one alert can be removed and all can be cleared', () async {
    await AlertStore.add(AlertEntry.fromPush({'id': 'a', 'time': '100'}));
    await AlertStore.add(AlertEntry.fromPush({'id': 'b', 'time': '200'}));
    await AlertStore.remove('a');
    expect((await AlertStore.load()).map((a) => a.id), ['b']);
    await AlertStore.clear();
    expect(await AlertStore.load(), isEmpty);
  });

  test('only the newest 200 alerts are kept', () async {
    for (var i = 0; i < 205; i++) {
      await AlertStore.add(AlertEntry.fromPush({'id': '$i', 'time': '$i'}));
    }
    final alerts = await AlertStore.load();
    expect(alerts.length, 200);
    expect(alerts.first.id, '204');
  });

  test('pairing codes ignore spaces, dashes and capitals', () {
    expect(Push.normalize(' ABCD-efgh 2345 '), 'abcdefgh2345');
  });
}
