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
  group('SPP prompt queue, fast connect, Multi-PID & resilience', () {
    test('serializes commands strictly until previous response ends with ">"', () async {
      final readyTransport = _FakeObdTransport(
        responder: (cmd) => cmd == '0100'
            ? '41 00 BE 1F A8 13\r>'
            : cmd == '010C0D11'
                ? 'NO DATA\r>'
                : cmd == 'ATDP'
                    ? 'ISO 15765-4 (CAN 11/500)\r>'
                    : 'OK\r>',
      );
      final svc = ObdService(
        testTransport: readyTransport,
        initInterCommandDelay: Duration.zero,
        atzSettleDelay: Duration.zero,
        loadCachedProtocolOverride: () async => null,
        saveCachedProtocolOverride: (_) async {},
      );
      addTearDown(svc.dispose);

      await svc.connectTestTransport(startPolling: false);
      readyTransport.sentCommands.clear();
      readyTransport.manualResponse = true;

      final f1 = svc.sendReadOnlyCommand('010C1');
      final f2 = svc.sendReadOnlyCommand('010D1');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Second command MUST NOT be transmitted before first prompt '>' arrives.
      expect(readyTransport.sentCommands, equals(['010C1']));

      readyTransport.emitData('41 0C 0B B8\r'); // No '>' yet!
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(readyTransport.sentCommands, equals(['010C1']));

      readyTransport.emitData('>');
      expect(await f1, contains('41 0C 0B B8'));

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(readyTransport.sentCommands, equals(['010C1', '010D1']));

      readyTransport.emitData('41 0D 3C\r>');
      expect(await f2, contains('41 0D 3C'));
    });

    test('runs fast Civic init, ATSP6->ATSP7 fallback, caches ATSP7, sends ATAT2+ATST19', () async {
      bool selectedAtsp7 = false;
      String? savedProto;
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
          if (cmd == '010C0D11') {
            return '008\r0: 41 0C 0B B8 0D 3C\r1: 11 26 00 00 00 00 00\r>';
          }
          if (cmd == 'ATDP') return 'ISO 15765-4 (CAN 29/500)\r>';
          return 'OK\r>';
        },
      );

      final service = ObdService(
        testTransport: transport,
        initInterCommandDelay: Duration.zero,
        atzSettleDelay: Duration.zero,
        loadCachedProtocolOverride: () async => null,
        saveCachedProtocolOverride: (p) async => savedProto = p,
      );
      addTearDown(service.dispose);

      final ok = await service.connectTestTransport(startPolling: false);
      expect(ok, isTrue);
      expect(savedProto, equals('ATSP7'));
      expect(service.isMultiPidActive, isTrue);
      expect(
        transport.sentCommands,
        equals([
          'ATZ',
          'ATE0',
          'ATL0',
          'ATS0',
          'ATH0',
          'ATSP6',
          '0100',
          'ATSP7',
          '0100',
          'ATAT2',
          'ATST19',
          '010C0D11',
          '0120',
          'ATDP',
        ]),
      );
    });

    test('uses cached ATSP7 first and ATWS warm start on reconnect', () async {
      final transport = _FakeObdTransport(
        responder: (cmd) {
          if (cmd == 'ATWS') return 'ELM327 v2.3\r>';
          if (cmd == '0100') return '41 00 18 00 00 00\r>';
          if (cmd == '010C0D11') return 'NO DATA\r>';
          if (cmd == 'ATDP') return 'ISO 15765-4 (CAN 29/500)\r>';
          return 'OK\r>';
        },
      );

      final service = ObdService(
        testTransport: transport,
        initInterCommandDelay: Duration.zero,
        atzSettleDelay: Duration.zero,
        loadCachedProtocolOverride: () async => 'ATSP7',
        saveCachedProtocolOverride: (_) async {},
      )..setTimingMode(ObdTimingMode.balancedAtst20);
      addTearDown(service.dispose);

      await service.connectTestTransport(startPolling: false, isReconnect: true);

      expect(transport.sentCommands.first, equals('ATWS'));
      expect(transport.sentCommands.contains('ATZ'), isFalse);
      expect(transport.sentCommands.contains('ATSP7'), isTrue);
      expect(transport.sentCommands.contains('ATSP6'), isFalse);
      expect(transport.sentCommands.contains('ATST20'), isTrue);
      expect(service.isMultiPidActive, isFalse);
    });

    test('falls back from ATWS to ATZ when ATWS fails on reconnect', () async {
      final transport = _FakeObdTransport(
        responder: (cmd) {
          if (cmd == 'ATWS') return '';
          if (cmd == 'ATZ') return 'ELM327 v2.3\r>';
          if (cmd == '0100') return '41 00 18 00 00 00\r>';
          if (cmd == '010C0D11') return 'NO DATA\r>';
          if (cmd == 'ATDP') return 'ISO 15765-4 (CAN 11/500)\r>';
          return 'OK\r>';
        },
      );

      final service = ObdService(
        testTransport: transport,
        initInterCommandDelay: Duration.zero,
        atzSettleDelay: Duration.zero,
        loadCachedProtocolOverride: () async => null,
        saveCachedProtocolOverride: (_) async {},
      );
      addTearDown(service.dispose);

      await service.connectTestTransport(startPolling: false, isReconnect: true);
      expect(transport.sentCommands.first, equals('ATWS'));
      expect(transport.sentCommands.contains('ATZ'), isTrue);
    });

    test('Multi-PID fast tier runs every cycle, slow tier every 10 cycles', () async {
      final transport = _FakeObdTransport(
        responder: (cmd) {
          if (cmd == 'ATZ') return 'ELM327 v2.3\r>';
          if (cmd == '0100') return '41 00 BE 1F A8 13\r>';
          if (cmd == '010C0D11') {
            return '41 0C 1F 40 0D 50 11 40\r>';
          }
          if (cmd == '01051') return '41 05 82\r>';
          if (cmd == '010F1') return '41 0F 46\r>';
          if (cmd == 'ATRV') return '14.1V\r>';
          if (cmd == 'ATDP') return 'ISO 15765-4 (CAN 11/500)\r>';
          return 'OK\r>';
        },
      );

      final service = ObdService(
        testTransport: transport,
        initInterCommandDelay: Duration.zero,
        atzSettleDelay: Duration.zero,
        loadCachedProtocolOverride: () async => null,
        saveCachedProtocolOverride: (_) async {},
      );
      addTearDown(service.dispose);

      await service.connectTestTransport(startPolling: false);
      expect(service.isMultiPidActive, isTrue);

      // Cycle 0: runs fast tier + slow tier
      transport.sentCommands.clear();
      await service.pollOnceForTest();
      expect(transport.sentCommands.first, equals('010C0D11'));
      expect(transport.sentCommands.contains('01051'), isTrue);
      expect(transport.sentCommands.contains('010F1'), isTrue);
      expect(transport.sentCommands.contains('ATRV'), isTrue);
      expect(service.telemetryNotifier.value.rpm, closeTo(2000, 0.1));
      expect(service.telemetryNotifier.value.speedKmh, closeTo(80, 0.1));
      expect(service.telemetryNotifier.value.coolantC, closeTo(90, 0.1));

      // Cycles 1–9: ONLY single Multi-PID command per cycle!
      for (int c = 1; c < 10; c++) {
        transport.sentCommands.clear();
        await service.pollOnceForTest();
        expect(transport.sentCommands, equals(['010C0D11']));
      }

      // Cycle 10: slow tier triggers again!
      transport.sentCommands.clear();
      await service.pollOnceForTest();
      expect(transport.sentCommands.first, equals('010C0D11'));
      expect(transport.sentCommands.contains('01051'), isTrue);
      expect(transport.sentCommands.contains('010F1'), isTrue);
      expect(transport.sentCommands.contains('ATRV'), isTrue);
    });

    test('falls back to 010C1/010D1/01111 and survives NO DATA, ?, STOPPED', () async {
      int replyIdx = 0;
      const replies = ['NO DATA\r>', '?\r>', 'STOPPED\r>'];

      final transport = _FakeObdTransport(
        responder: (cmd) {
          if (cmd == 'ATZ') return 'ELM327 v2.3\r>';
          if (cmd == '0100') return '41 00 BE 1F A8 13\r>';
          if (cmd == '010C0D11') return 'NO DATA\r>';
          if (cmd == 'ATDP') return 'ISO 15765-4 (CAN 11/500)\r>';
          if (cmd.startsWith('01')) {
            final r = replies[replyIdx % replies.length];
            replyIdx++;
            return r;
          }
          return 'OK\r>';
        },
      );

      final service = ObdService(
        testTransport: transport,
        initInterCommandDelay: Duration.zero,
        atzSettleDelay: Duration.zero,
        loadCachedProtocolOverride: () async => null,
        saveCachedProtocolOverride: (_) async {},
      );
      addTearDown(service.dispose);

      await service.connectTestTransport(startPolling: false);
      expect(service.isMultiPidActive, isFalse);

      transport.sentCommands.clear();
      await service.pollOnceForTest(); // cycle 0 (fast + slow)
      expect(transport.sentCommands.take(3).toList(), equals(['010C1', '010D1', '01111']));
      expect(service.connectionNotifier.value.mode, equals(ObdConnectionMode.classicSpp));
      expect(service.connectionNotifier.value.isConnected, isTrue);
    });

    test('manual ATSP6 preference tries only ATSP6 without fallback', () async {
      final transport = _FakeObdTransport(
        responder: (cmd) {
          if (cmd == 'ATZ') return 'ELM327 v2.3\r>';
          if (cmd == '0100') return 'NO DATA\r>';
          if (cmd == '010C0D11') return 'NO DATA\r>';
          if (cmd == 'ATDP') return 'ISO 15765-4 (CAN 11/500)\r>';
          return 'OK\r>';
        },
      );

      final service = ObdService(
        testTransport: transport,
        initInterCommandDelay: Duration.zero,
        atzSettleDelay: Duration.zero,
        loadCachedProtocolOverride: () async => 'ATSP7',
        saveCachedProtocolOverride: (_) async {},
      )..setProtocolPreference(ObdProtocolPreference.can11BitAtsp6);
      addTearDown(service.dispose);

      final ok = await service.connectTestTransport(startPolling: false);
      expect(ok, isTrue);
      expect(transport.sentCommands.contains('ATSP6'), isTrue);
      expect(transport.sentCommands.contains('ATSP7'), isFalse);
      expect(transport.sentCommands.contains('ATSP0'), isFalse);
    });

    test('uses 3s, 5s, 10s reconnect backoff on genuine socket close', () {
      expect(ObdService.backoffForAttempt(0), equals(const Duration(seconds: 3)));
      expect(ObdService.backoffForAttempt(1), equals(const Duration(seconds: 5)));
      expect(ObdService.backoffForAttempt(2), equals(const Duration(seconds: 10)));
      expect(ObdService.backoffForAttempt(3), equals(const Duration(seconds: 10)));
    });
  });
}
