import 'dart:async';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/profile/data/profile_data_mapper.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/profiles_update_notifier.dart';
import 'package:hiddify/sonar/connection_recovery.dart';
import 'package:hiddify/sonar/sonar_endpoint.dart';
import 'package:hiddify/sonar/sonar_update_io.dart';

void main() {
  test('the production scheduler accepts its polling interval and actually starts', () async {
    final first = Completer<void>();
    final scheduler = ForegroundProfilesUpdateNotifier.schedulerFor(() async {
      first.complete();
    });
    scheduler.start();
    try {
      await first.future.timeout(const Duration(seconds: 5));
    } finally {
      await scheduler.stop();
    }
  });
  const old = 'https://${SonarEndpoint.legacy}/test/s/example?x=3';
  const current = 'https://${SonarEndpoint.current}/test/s/example?x=3';
  test('saved subscriptions migrate without changing identity, active status or pins', () {
    final remote = ProfileEntity.remote(
      id: 'existing',
      name: 'Sonar',
      active: true,
      url: old,
      pinned: true,
      lastUpdate: DateTime(2026),
    );
    expect(remote.toInsertEntry().url.value, current);
    expect(SonarEndpoint.needsMigration(old), isTrue);
    expect(SonarEndpoint.needsMigration('https://other.invalid/test'), isFalse);
    final update = remote.toUpdateEntry();
    expect(update.url.value, current);
    expect(SonarEndpoint.needsMigration(update.url.value!), isFalse);
    expect(update.id.present || update.active.present || update.pinned.present, isFalse);
  });
  test('migration only handles Sonar HTTPS URLs and preserves their path', () {
    expect(SonarEndpoint.resolve(old), current);
    expect(SonarEndpoint.resolve(current), current);
    for (final url in [
      'https://${SonarEndpoint.legacy}.example.com/test',
      'https://other.invalid/test',
      'https://${SonarEndpoint.legacy}:8443/test',
      'http://${SonarEndpoint.legacy}/s/test',
    ]) {
      expect(SonarEndpoint.resolve(url), url);
    }
  });
  test('ten minutes replaces the stored six hours for Sonar only', () {
    const saved = Duration(hours: 6);
    for (final url in [old, current]) {
      expect(SonarEndpoint.interval(url, saved, disabled: false), const Duration(minutes: 10));
      expect(SonarEndpoint.interval(url, null, disabled: false), const Duration(minutes: 10));
      expect(SonarEndpoint.interval(url, saved, disabled: true), isNull);
      expect(SonarEndpoint.interval(url, saved, disabled: false, overrideHours: 2), const Duration(hours: 2));
    }
    expect(SonarEndpoint.interval('https://example.org/', saved, disabled: false), saved);
  });
  test('download recovery has independent paths with and without a VPN', () {
    final routes = sonarDownloadRoutes('asset', 42, viaVpn: true);
    expect(routes.first, (true, 'asset'));
    expect(routes[1], (false, 'asset'));
    expect(routes.last, (false, 'https://api.github.com/repos/niyazvinskiy/sonar-app/releases/assets/42'));
    expect(sonarDownloadRoutes('asset', null, viaVpn: false).every((e) => e == (false, 'asset')), isTrue);
  });
  for (final mode in [RecoveryConnection.connecting, RecoveryConnection.disconnected, RecoveryConnection.connected]) {
    test('a lost start acknowledgement recovers and a live tunnel is untouched: $mode', () {
      fakeAsync((clock) {
        var attempts = 0;
        var stops = 0;
        late ConnectionRecovery recovery;
        recovery = ConnectionRecovery(
          prepare: () async => true,
          connect: () async {
            attempts++;
            if (mode != RecoveryConnection.disconnected) recovery.update(mode);
          },
          disconnect: () async {
            stops++;
            recovery.update(RecoveryConnection.disconnected);
          },
          saveWanted: (_) async {},
          onChanged: () {},
        );
        recovery.update(RecoveryConnection.disconnected);
        unawaited(recovery.start());
        clock.flushMicrotasks();
        clock.elapse(const Duration(seconds: 48));
        expect(attempts, mode == RecoveryConnection.connected ? 1 : 2);
        expect(stops, mode == RecoveryConnection.connecting ? 1 : 0);
        unawaited(recovery.stop());
        clock.elapse(const Duration(minutes: 2));
        expect(attempts, mode == RecoveryConnection.connected ? 1 : 2);
        recovery.dispose();
      });
    });
  }
}
