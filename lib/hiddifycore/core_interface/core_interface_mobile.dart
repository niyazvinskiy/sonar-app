import 'dart:async';
import 'dart:io';

import 'package:basic_utils/basic_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:grpc/grpc.dart';
import 'package:hiddify/core/model/directories.dart';
import 'package:hiddify/core/utils/laststeam.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface.dart';
import 'package:hiddify/hiddifycore/core_interface/mtls_channel_cred.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore_service.pbgrpc.dart';
import 'package:hiddify/hiddifycore/generated/v2/hello/hello.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hello/hello_service.pbgrpc.dart';
import 'package:hiddify/singbox/model/core_status.dart';

import 'package:hiddify/utils/utils.dart';
import 'package:rxdart/rxdart.dart';

class CoreInterfaceMobile extends CoreInterface with InfraLogger {
  static const channelPrefix = "com.hiddify.app";
  static const methodChannel = MethodChannel("$channelPrefix/method");
  static const statusChannel = EventChannel("$channelPrefix/service.status", JSONMethodCodec());
  static const alertsChannel = EventChannel("$channelPrefix/service.alerts", JSONMethodCodec());

  late Uint8List serverPublicKey;
  static final cert = CryptoUtils.generateEcKeyPair();

  static const portBack = 17079;
  static const portFront = 17078;

  bool _isBgClientAvailable = false;
  bool _debug = false;
  int _startupGeneration = 0;
  Completer<CoreStatus>? _backgroundWait;

  late final _status = LastStream<CoreStatus>(
    Rx.merge([
      statusChannel.receiveBroadcastStream().map(CoreStatus.fromEvent),
      alertsChannel.receiveBroadcastStream().map(CoreStatus.fromEvent),
    ]),
  );
  ClientChannel? _fgChannel;
  ClientChannel? _bgChannel;
  @override
  Future<String> setup(Directories directories, bool debug, int mode) async {
    final channelOption = [1, 2].contains(mode)
        ? MTLSChannelCredentials(serverPublicKey: serverPublicKey, clientKey: cert)
        : const ChannelCredentials.insecure();
    _debug = debug;
    final helloChannel = ClientChannel(
      '127.0.0.1',
      port: portFront,
      options: ChannelOptions(credentials: channelOption),
    );
    final helloClient = HelloClient(helloChannel);
    try {
      await helloClient.sayHello(HelloRequest(name: "test"));
      loggy.info("core is already started!");
    } catch (e) {
      //core is not started yet

      await methodChannel.invokeMethod("setup", {
        "baseDir": directories.baseDir.path,
        "workingDir": directories.workingDir.path,
        "tempDir": directories.tempDir.path,
        "grpcPort": portFront,
        "mode": mode,
        "debug": debug,
      });
      final res = await helloClient.sayHello(HelloRequest(name: "test"));
      loggy.info(res.toString());
    } finally {
      unawaited(helloChannel.shutdown());
    }

    // serverPublicKey = await methodChannel.invokeMethod<Uint8List>("get_grpc_server_public_key") ?? Uint8List.fromList([]);
    // await methodChannel.invokeMethod(
    //   "add_grpc_client_public_key",
    //   {
    //     "clientPublicKey": ascii.encode(CryptoUtils.encodeEcPublicKeyToPem(cert.publicKey as ECPublicKey)),
    //   },
    // );
    // serverPublicKey = X509Utils.x509CertificateFromPem(String.fromCharCodes(serverPublicKey));
    // var chanelOption = ChannelOptions(
    //   credentials: MTLSChannelCredentials(serverPublicKey: serverPublicKey, clientPrivateKey: cert.privateKey as ECPrivateKey),
    // );
    // setup runs again every time the app is resumed. The channels it replaces
    // used to stay open until their idle timeout, so each resume left one more
    // connection to the VPN extension, which has a tight memory cap on iOS.
    // shutdown is graceful: calls still running on them finish first.
    final previousChannels = [_fgChannel, _bgChannel];
    _fgChannel = ClientChannel(
      '127.0.0.1',
      port: portFront,
      options: ChannelOptions(credentials: channelOption),
    );
    _bgChannel = ClientChannel(
      '127.0.0.1',
      port: portBack,
      options: ChannelOptions(credentials: channelOption),
    );
    fgClient = CoreClient(_fgChannel!);
    bgClient = CoreClient(_bgChannel!);
    for (final channel in previousChannels) {
      unawaited(channel?.shutdown());
    }
    // await start("/sdcard/Android/data/app.hiddify.com/files/configs/cdc633e9-8cfc-4a67-948d-009f779a5c91.json", "hiddify");
    return "";
  }

  @override
  Future<CoreStatus> setupBackground(String path, String name) async {
    final generation = ++_startupGeneration;
    final stopped = await _stopBackground();
    if (generation != _startupGeneration) return const CoreStatus.stopped();
    if (!stopped) return const CoreStatus.stopped(alert: CoreAlert.createService);
    _status.clean();
    final response = await methodChannel.invokeMethod<Object?>("start", {
      "path": path,
      "name": name,
      "grpcPort": portBack,
      "startBg": true,
      "debug": _debug,
    });
    if (generation != _startupGeneration) return const CoreStatus.stopped();
    if (response is String && Platform.isAndroid) {
      if (response == 'cancelled') return const CoreStatus.stopped();
      return CoreStatus.fromEvent({'status': 'Stopped', 'alert': response});
    }

    loggy.info("Waiting for starting core");
    final cancelled = Completer<CoreStatus>();
    _backgroundWait = cancelled;
    final result = await Future.any([
      waitForMobileBackground(
        status: (settled) => _status.get(timeout: const Duration(seconds: 20), where: settled),
        waitForPort: () => waitUntilPort(portBack, true, null),
      ),
      cancelled.future,
    ]);
    if (identical(_backgroundWait, cancelled)) _backgroundWait = null;
    if (generation != _startupGeneration) return const CoreStatus.stopped();
    _isBgClientAvailable = result is CoreStarted;
    if (!_isBgClientAvailable) await stopMethodChannel();
    return result;
  }

  @override
  void cancelPendingStart() {
    _startupGeneration++;
    final wait = _backgroundWait;
    _backgroundWait = null;
    wait?.complete(const CoreStatus.stopped());
  }

  @override
  Future<bool> stop() {
    cancelPendingStart();
    return _stopBackground();
  }

  Future<bool> _stopBackground() async {
    await stopMethodChannel();
    if (!await waitUntilPort(portBack, false, null)) {
      return false;
    }

    _isBgClientAvailable = false;
    return true;
  }

  Future stopMethodChannel() async {
    await methodChannel.invokeMethod("stop");
  }

  @override
  Future<bool> isBgClientAvailable() async {
    return _isBgClientAvailable;
  }

  @override
  Future<bool> resetTunnel() async {
    await methodChannel.invokeMethod("reset");
    return true;
  }

  @override
  Future<bool> isActiveFg() async {
    return await isPortOpen("127.0.0.1", portFront);
  }

  @override
  Future<bool> isActiveBg() async {
    return await isPortOpen("127.0.0.1", portBack);
  }
}

@visibleForTesting
Future<CoreStatus> waitForMobileBackground({
  required Future<CoreStatus> Function(bool Function(CoreStatus)) status,
  required Future<bool> Function() waitForPort,
}) async {
  try {
    final result = await status(
      (state) => switch (state) {
        CoreStarted() || CoreHotReloading() || CoreStopped(alert: _?) => true,
        _ => false,
      },
    );
    if (result is CoreStopped) return result;
  } on TimeoutException {
    // Keep the port check for a platform that did not publish an event.
  }
  if (await waitForPort()) return const CoreStatus.started();
  return const CoreStatus.stopped(alert: CoreAlert.startService, message: 'starting background core...');
}

Future<bool> waitUntilPort(
  int portNumber,
  bool isOpen,
  Future Function()? callFunctionAfterEachFail, {
  int maxTry = 10,
}) async {
  for (var i = 0; i < maxTry; i++) {
    if (await isPortOpen("127.0.0.1", portNumber) == isOpen) {
      return true;
    }
    if (callFunctionAfterEachFail != null) {
      await callFunctionAfterEachFail();
    }

    await Future.delayed(const Duration(milliseconds: 200));
  }
  return false;
}

Future<bool> isPortOpen(String host, int port, {Duration timeout = const Duration(milliseconds: 300)}) async {
  try {
    final socket = await Socket.connect(host, port, timeout: timeout);
    await socket.close();
    return true;
  } on SocketException catch (_) {
    return false;
  } catch (_) {
    return false;
  }
}
