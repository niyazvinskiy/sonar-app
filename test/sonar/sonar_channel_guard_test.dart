import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/proxy/data/proxy_data_providers.dart';
import 'package:hiddify/features/proxy/data/proxy_repository.dart';
import 'package:hiddify/features/proxy/model/proxy_failure.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/hiddifycore/generated/google/protobuf/timestamp.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hiddify/sonar/sonar_channel_guard.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ConnectedCore extends ConnectionNotifier {
  _ConnectedCore(this.updates);
  final Stream<ConnectionStatus> updates;
  @override
  Stream<ConnectionStatus> build() => updates;
}

OutboundGroup _channels({int main = 0, int backup = 100, int testedAt = 1, String selected = 'main'}) => OutboundGroup(
  tag: 'select',
  selected: selected,
  items: [
    OutboundInfo(
      tag: 'main',
      tagDisplay: 'Основной',
      isVisible: true,
      urlTestDelay: main,
      urlTestTime: Timestamp.fromDateTime(DateTime.fromMillisecondsSinceEpoch(testedAt * 1000, isUtc: true)),
    ),
    OutboundInfo(
      tag: 'backup',
      tagDisplay: 'Запасной',
      isVisible: true,
      urlTestDelay: backup,
      urlTestTime: Timestamp.fromDateTime(DateTime.fromMillisecondsSinceEpoch(testedAt * 1000, isUtc: true)),
    ),
  ],
);

class _Channels extends ProxiesOverviewNotifier {
  _Channels(this.updates);
  final Stream<OutboundGroup?> updates;
  @override
  Stream<OutboundGroup?> build() => updates;
}

class _Repository implements ProxyRepository {
  int checks = 0;
  final selected = <String>[];
  Completer<void>? request;

  @override
  TaskEither<ProxyFailure, Unit> urlTest(String groupTag) => TaskEither(() async {
    expectSync(groupTag, 'select');
    checks++;
    await request?.future;
    return right(unit);
  });

  @override
  TaskEither<ProxyFailure, Unit> selectProxy(String groupTag, String outboundTag) => TaskEither(() async {
    expectSync(groupTag, 'select');
    selected.add(outboundTag);
    return right(unit);
  });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Harness {
  final updates = StreamController<OutboundGroup?>();
  final connections = StreamController<ConnectionStatus>();
  final repo = _Repository();
  late ProviderContainer container;

  Future<void> open(WidgetTester tester, {OutboundGroup? initial, String pin = ''}) async {
    SharedPreferences.setMockInitialValues({'sonar_channel': pin});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWith((ref) => Future.value(prefs)),
        connectionNotifierProvider.overrideWith(() => _ConnectedCore(connections.stream)),
        proxiesOverviewNotifierProvider.overrideWith(() => _Channels(updates.stream)),
        proxyRepositoryProvider.overrideWithValue(repo),
      ],
    );
    await container.read(sharedPreferencesProvider.future);
    container.listen(sonarChannelGuardProvider, (_, next) {});
    connections.add(const Connected());
    await tester.pump();
    await emit(tester, initial ?? _channels());
  }

  Future<void> close(WidgetTester tester) async {
    container.dispose();
    unawaited(updates.close());
    unawaited(connections.close());
    await tester.pump();
  }

  Future<void> emit(WidgetTester tester, OutboundGroup group) async {
    updates.add(group);
    await tester.pump();
  }
}

void _guardTest(String name, Future<void> Function(WidgetTester, _Harness) body) {
  testWidgets(name, (tester) async {
    final h = _Harness();
    try {
      await body(tester, h);
    } finally {
      await h.close(tester);
    }
  });
}

void main() {
  _guardTest('a quick fresh success finishes the round without a fixed 70-second wait', (tester, h) async {
    await h.open(tester);
    await tester.pump(const Duration(seconds: 6));
    await h.emit(tester, _channels(main: 120, testedAt: 2));
    await tester.pump(const Duration(seconds: 14));
    expect(h.repo.checks, 2);
    expect(h.repo.selected, isEmpty);
  });

  _guardTest('two fresh TCP-channel failures switch to a responding backup promptly', (tester, h) async {
    await h.open(tester);
    await tester.pump(const Duration(seconds: 6));
    await h.emit(tester, _channels(main: 65535, testedAt: 2));
    expect(h.repo.selected, isEmpty, reason: 'one failure cannot interrupt a session');
    await tester.pump(const Duration(seconds: 14));
    await h.emit(tester, _channels(main: 65535, testedAt: 3));
    expect(h.repo.selected, ['backup']);
    expect(h.container.read(sonarChannelGuardProvider).current, 'backup');
  });

  _guardTest('a failing UDP-based backup does not displace a working selected channel', (tester, h) async {
    await h.open(tester);
    await tester.pump(const Duration(seconds: 6));
    await h.emit(tester, _channels(main: 120, backup: 65535, testedAt: 2));
    await tester.pump(const Duration(seconds: 14));
    await h.emit(tester, _channels(main: 130, backup: 65535, testedAt: 3));
    expect(h.repo.selected, isEmpty);
  });

  _guardTest('keeps probing while all channels are unreachable and recovers when Internet returns', (tester, h) async {
    await h.open(tester);
    await tester.pump(const Duration(seconds: 6));
    await h.emit(tester, _channels(main: 65535, backup: 65535, testedAt: 2));
    await tester.pump(const Duration(seconds: 14));
    await h.emit(tester, _channels(main: 65535, backup: 65535, testedAt: 3));
    expect(h.repo.selected, isEmpty, reason: 'cycling between dead channels does not restore Internet');
    await tester.pump(const Duration(seconds: 20));
    await h.emit(tester, _channels(main: 65535, backup: 150, testedAt: 4));
    expect(h.repo.checks, 3);
    expect(h.repo.selected, ['backup']);
  });

  _guardTest('does not flap back when the preferred channel recovers', (tester, h) async {
    await h.open(tester, initial: _channels(main: 50, selected: 'backup'));
    await tester.pump(const Duration(seconds: 6));
    await h.emit(tester, _channels(main: 30, selected: 'backup', testedAt: 2));
    await tester.pump(const Duration(seconds: 14));
    await h.emit(tester, _channels(main: 20, selected: 'backup', testedAt: 3));
    expect(h.repo.selected, isEmpty);
    expect(h.container.read(sonarChannelGuardProvider).current, 'backup');
  });

  _guardTest('auto initialization picks measured live backup before an untested preferred channel', (tester, h) async {
    await h.open(tester, initial: _channels(selected: 'round-robin'));
    expect(h.repo.selected, ['backup']);
  });

  _guardTest('keeps a responding 45-second channel instead of interrupting the session', (tester, h) async {
    await h.open(tester);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 39));
    await h.emit(tester, _channels(main: 45000, testedAt: 2));
    await tester.pump(const Duration(seconds: 15));
    expect(h.repo.selected, isEmpty);
    expect(h.container.read(sonarChannelGuardProvider).current, 'main');
  });

  _guardTest('cached success cannot hide repeated missing fresh results', (tester, h) async {
    await h.open(tester, initial: _channels(main: 100));
    await tester.pump(const Duration(seconds: 6));
    // Only the backup completes. The selected channel still carries its old success.
    var result = _channels(main: 100, testedAt: 2);
    result.items.first.urlTestTime = _channels().items.first.urlTestTime;
    await h.emit(tester, result);
    await tester.pump(const Duration(seconds: 70));
    await tester.pump(const Duration(seconds: 4));
    result = _channels(main: 100, testedAt: 3);
    result.items.first.urlTestTime = _channels().items.first.urlTestTime;
    await h.emit(tester, result);
    await tester.pump(const Duration(seconds: 70));
    expect(h.repo.selected, ['backup']);
  });

  _guardTest('never overlaps pending native probes', (tester, h) async {
    await h.open(tester);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 64));
    expect(h.repo.checks, 1);
    expect(h.repo.selected, isEmpty);
  });

  _guardTest('manual pin cancels automatic probing and overrides an in-flight failure', (tester, h) async {
    await h.open(tester);
    await tester.pump(const Duration(seconds: 6));
    await h.emit(tester, _channels(main: 65535, testedAt: 2));
    await tester.pump(const Duration(seconds: 14));
    await h.container.read(sonarChannelGuardProvider.notifier).choose('main');
    await h.emit(tester, _channels(main: 65535, testedAt: 3));
    await tester.pump(const Duration(seconds: 90));
    expect(h.repo.selected, isEmpty);
    expect(h.container.read(sonarChannelGuardProvider).auto, isFalse);
    expect(h.repo.checks, 2);
  });

  _guardTest('disconnect invalidates an in-flight result and cancels future probes', (tester, h) async {
    await h.open(tester);
    await tester.pump(const Duration(seconds: 6));
    await h.emit(tester, _channels(main: 65535, testedAt: 2));
    await tester.pump(const Duration(seconds: 14));
    h.connections.add(const Disconnected());
    await tester.pump();
    await h.emit(tester, _channels(main: 65535, testedAt: 3));
    await tester.pump(const Duration(seconds: 90));
    expect(h.repo.selected, isEmpty);
    expect(h.repo.checks, 2);
    expect(tester.takeException(), isNull);
  });

  _guardTest('a native request completing after disconnect cannot arm another timer', (tester, h) async {
    await h.open(tester);
    h.repo.request = Completer<void>();
    await tester.pump(const Duration(seconds: 6));
    h.connections.add(const Disconnected());
    await tester.pump();
    h.repo.request!.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 100));
    expect(h.repo.checks, 1);
    expect(h.repo.selected, isEmpty);
  });

  _guardTest('an unacknowledged native request cannot stall future checks', (tester, h) async {
    await h.open(tester);
    h.repo.request = Completer<void>();
    await tester.pump(const Duration(seconds: 6));
    expect(h.repo.checks, 1);
    h.repo.request = null;
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 4));
    expect(h.repo.checks, 2);
  });
}
