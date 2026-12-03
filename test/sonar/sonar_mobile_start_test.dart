import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/utils/laststeam.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface_mobile.dart';
import 'package:hiddify/singbox/model/core_status.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Android starts the VPN as soon as the background service and port are ready', () async {
    var statusReads = 0;
    var portChecks = 0;
    final result = await waitForMobileBackground(
      status: (settled) async {
        statusReads++;
        expect(settled(const CoreStatus.started()), isTrue);
        return const CoreStatus.started();
      },
      waitForPort: () async {
        portChecks++;
        return true;
      },
    );
    expect(result, const CoreStatus.started());
    expect(statusReads, 1);
    expect(portChecks, 1);
  });

  test('a background permission failure is returned immediately', () async {
    const denied = CoreStatus.stopped(alert: CoreAlert.requestVPNPermission);
    final result = await waitForMobileBackground(
      status: (_) async => denied,
      waitForPort: () async => throw StateError('A denied service cannot provide a port'),
    );
    expect(result, denied);
  });

  test('an old stopped event does not exhaust the wait for a slow Android startup', () async {
    final events = StreamController<CoreStatus>(sync: true);
    final stream = LastStream(events.stream);
    events.add(const CoreStatus.stopped());
    var checkedPort = false;
    final pending = waitForMobileBackground(
      status: (settled) => stream.get(where: settled),
      waitForPort: () async => checkedPort = true,
    );
    events.add(const CoreStatus.starting());
    await Future<void>.delayed(Duration.zero);
    expect(checkedPort, isFalse);
    events.add(const CoreStatus.started());
    expect(await pending, const CoreStatus.started());
    expect(checkedPort, isTrue);
    await stream.close();
    await events.close();
  });

  test('stopping during background teardown prevents a later native start request', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final teardownStarted = Completer<void>();
    final teardownReleased = Completer<void>();
    var stops = 0;
    var starts = 0;
    messenger.setMockMethodCallHandler(CoreInterfaceMobile.methodChannel, (MethodCall call) async {
      if (call.method == 'stop' && ++stops == 1) {
        teardownStarted.complete();
        await teardownReleased.future;
      }
      if (call.method == 'start') starts++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(CoreInterfaceMobile.methodChannel, null));

    final core = CoreInterfaceMobile();
    final pending = core.setupBackground('unused', 'Sonar');
    await teardownStarted.future;
    await core.stop();
    teardownReleased.complete();
    expect(await pending, const CoreStatus.stopped());
    expect(starts, 0);
  });
}
