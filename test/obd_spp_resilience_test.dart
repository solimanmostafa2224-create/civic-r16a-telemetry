import 'dart:async';

import 'package:civic_r16a_telemetry/services/obd_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeObdTransport implements ObdTestTransport {
  final StreamController<String> _dataCtrl = StreamController<String>.broadcast();
  final StreamController<void> _discCtrl = StreamController<void>.broadcast();

  final List<String> sentCommands = [];
  final String Function(String cmd)? responder;
  bool manualResponse = false;

  _FakeObdTransport({this.responder});

  @override
  Stream<String> get onData => _dataCtrl.stream;

  @override
  Stream<void> get onDisconnected => _discCtrl.stream;

  void emitData(String chunk) {
    if (!_dataCtrl.isClosed) _dataCtrl.add(chunk);
  }

  void emitDisconnect() {
    if (!_discCtrl.isClosed) _discCtrl.add(null);
  }

  @override
  Future<void> write(String payload) async {
    final cmd = payload.trim();
    sentCommands.add(cmd);
    if (!manualResponse && responder != null) {
      final reply = responder!(cmd);
      if (reply.isNotEmpty) {
        scheduleMicrotask(() => emitData(reply));
      }
    }
  }

  @override
  Future<void> close() async {
    await _dataCtrl.close();
    await _discCtrl.close();
  }
}

void main() {
  group('SPP prompt queue, Civic var.2 init & resilience', () {
    test('serializes commands strictly until previous response ends with ">"', () async {
      final readyTransport = _FakeObdTransport(
        responder: (cmd) => cmd == '0100'
            ? '41 00 BE 1F A8 13\r>'
            : cmd == 'ATDP'
                ? 'ISO 15765-4 (CAN 11/500)\r>'
                : 'OK\r>',
      );
      final svc = ObdService(
        testTransport: readyTransport,
        initInterCommandDelay: Duration.zero,
        atzSettleDelay: Duration.zero,
        pollInterCommandDelay: Duration.zero,
      );
      addTearDown(svc.dispose);

      await svc.connectTestTransport(startPolling: false);
      readyTransport.sentCommands.clear();
      readyTransport.manualResponse = true;

      final f1 = svc.sendReadOnlyCommand('010C');
      final f2 = svc.sendReadOnlyCommand('010D');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Second command MUST NOT be transmitted before first prompt '>' arrives.
      expect(readyTransport.sentCommands, equals(['010C']));

      readyTransport.emitData('41 0C 0B B8\r'); // No '>' yet!
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(readyTransport.sentCommands, equals(['010C']));

      readyTransport.emitData('>');
      expect(await f1, contains('41 0C 0B B8'));

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(readyTransport.sentCommands, equals(['010C', '010D']));

      readyTransport.emitData('41 0D 3C\r>');
      expect(await f2, contains('41 0D 3C'));
    });

    test('runs Civic var.2 init sequence and falls back ATSP6 -> ATSP7', () async {
      bool selectedAtsp7 = false;
      final transport = _FakeObdTransport(
        responder: (cmd) {
          if (cmd == 'ATZ') return 'ELM327 v2.3\r>';
          if (cmd == 'ATSP6') return 'OK\r>';
          if (cmd == 'ATSP7') {
            selectedAtsp7 = true;
            return 'OK\r>';
          }
          if (cmd == '0100') {
            return selectedAtsp7 ? '41 00 BE 1F A8 13\r>' : 'NO DATA\r>';
          }
          if (cmd == 'ATDP') return 'ISO 15765-4 (CAN 29/500)\r>';
          return 'OK\r>';
        },
      );

      final service = ObdService(
        testTransport: transport,
        initInterCommandDelay: Duration.zero,
        atzSettleDelay: Duration.zero,
        pollInterCommandDelay: Duration.zero,
      );
      addTearDown(service.dispose);

      final ok = await service.connectTestTransport(startPolling: false);
      expect(ok, isTrue);
      expect(service.connectionNotifier.value.statusMessage, equals('OBD2 CONNECTED'));
      expect(service.connectionNotifier.value.protocol, contains('CAN 29/500'));
      expect(
        transport.sentCommands,
        equals([
          'ATZ',
          'ATE0',
          'ATL0',
          'ATS0',
          'ATH0',
          'ATAT1',
          'ATST96',
          'ATSP6',
          '0100',
          'ATSP7',
          '0100',
          '0120',
          'ATDP',
        ]),
      );
    });

    test('manual ATSP6 preference tries only ATSP6 without fallback', () async {
      final transport = _FakeObdTransport(
        responder: (cmd) {
          if (cmd == 'ATZ') return 'ELM327 v2.3\r>';
          if (cmd == '0100') return 'NO DATA\r>';
          if (cmd == 'ATDP') return 'ISO 15765-4 (CAN 11/500)\r>';
          return 'OK\r>';
        },
      );

      final service = ObdService(
        testTransport: transport,
        initInterCommandDelay: Duration.zero,
        atzSettleDelay: Duration.zero,
        pollInterCommandDelay: Duration.zero,
      )..setProtocolPreference(ObdProtocolPreference.can11BitAtsp6);
      addTearDown(service.dispose);

      final ok = await service.connectTestTransport(startPolling: false);
      expect(ok, isTrue);
      expect(transport.sentCommands.contains('ATSP6'), isTrue);
      expect(transport.sentCommands.contains('ATSP7'), isFalse);
      expect(transport.sentCommands.contains('ATSP0'), isFalse);
      expect(service.connectionNotifier.value.mode, equals(ObdConnectionMode.classicSpp));
    });

    test('resilient polling skips NO DATA, ?, and STOPPED without disconnecting', () async {
      int pollReplyIdx = 0;
      const pollReplies = ['NO DATA\r>', '?\r>', 'STOPPED\r>', '41 11 26\r>'];

      final transport = _FakeObdTransport(
        responder: (cmd) {
          if (cmd == 'ATZ') return 'ELM327 v2.3\r>';
          if (cmd == '0100') return '41 00 18 00 00 00\r>'; // 04, 05
          if (cmd == 'ATDP') return 'ISO 15765-4 (CAN 11/500)\r>';
          if (cmd.startsWith('01')) {
            final reply = pollReplies[pollReplyIdx % pollReplies.length];
            pollReplyIdx++;
            return reply;
          }
          return 'OK\r>';
        },
      );

      final service = ObdService(
        testTransport: transport,
        initInterCommandDelay: Duration.zero,
        atzSettleDelay: Duration.zero,
        pollInterCommandDelay: Duration.zero,
      );
      addTearDown(service.dispose);

      await service.connectTestTransport(startPolling: false);
      await service.pollOnceForTest();
      await service.pollOnceForTest();

      expect(service.connectionNotifier.value.mode, equals(ObdConnectionMode.classicSpp));
      expect(service.connectionNotifier.value.isConnected, isTrue);
    });

    test('uses 3s, 5s, 10s reconnect backoff on genuine socket close', () {
      expect(ObdService.backoffForAttempt(0), equals(const Duration(seconds: 3)));
      expect(ObdService.backoffForAttempt(1), equals(const Duration(seconds: 5)));
      expect(ObdService.backoffForAttempt(2), equals(const Duration(seconds: 10)));
      expect(ObdService.backoffForAttempt(3), equals(const Duration(seconds: 10)));
      expect(ObdService.backoffForAttempt(4), equals(const Duration(seconds: 10)));
    });
  });
}
