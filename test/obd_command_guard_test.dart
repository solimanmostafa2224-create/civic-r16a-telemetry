import 'dart:io';

import 'package:civic_r16a_telemetry/services/obd_command_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ObdCommandGuard strict read-only enforcement', () {
    test('allows whitelisted ELM327 initialization and read-only modes', () {
      const allowed = [
        'ATZ',
        'ATWS',
        'ATE0',
        'ATL0',
        'ATS0',
        'ATH0',
        'ATAT1',
        'ATAT2',
        'ATST19',
        'ATST20',
        'ATST40',
        'ATST96',
        'ATSP0',
        'ATSP6',
        'ATSP7',
        'ATDP',
        'ATRV',
        '0100',
        '01 00',
        '01 0C',
        '010C1',
        '010D1',
        '01111',
        '01051',
        '010F1',
        '010C0D11',
        '01 05',
        '0120',
        '01 20',
        '01 31',
        '02 02 00',
        '02 0C 00',
        '03',
        '06 21',
        '06 A2',
        '07',
        '09 02',
        '09 04',
        '09 06',
        '0A',
        '0a',
      ];

      for (final cmd in allowed) {
        expect(ObdCommandGuard.isAllowed(cmd), isTrue, reason: 'Should allow $cmd');
        expect(() => ObdCommandGuard.assertReadOnly(cmd), returnsNormally);
      }
    });

    test('blocks Mode 04 clear DTCs and all write/reset commands', () {
      const blocked = [
        '04',
        '04 00',
        '0400',
        '  04  ',
        '14 FF FF FF',
        '2E F1 90',
        '3B 01 02',
        '27 01',
        '31 01 FF 00',
        'ATSH 7E0',
        '05 01',
        '08 01',
        '',
      ];

      for (final cmd in blocked) {
        expect(ObdCommandGuard.isAllowed(cmd), isFalse, reason: 'Should block "$cmd"');
        expect(
          () => ObdCommandGuard.assertReadOnly(cmd),
          throwsA(isA<ReadOnlyViolationException>()),
          reason: 'Should throw for "$cmd"',
        );
      }
    });

    test('source audit: zero Mode 04 commands or clear/reset ECU UI in lib/', () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      final dartFiles = libDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();

      final transmitClearPattern = RegExp(
        r"(sendReadOnlyCommand|sendString|write)\s*\(\s*['\x22]\s*04\b",
        caseSensitive: false,
      );
      final forbiddenUiText = RegExp(
        r'(clear\s+check\s+engine|reset\s+ecu|clear\s+dtc)',
        caseSensitive: false,
      );

      for (final file in dartFiles) {
        final content = file.readAsStringSync();
        expect(
          transmitClearPattern.hasMatch(content),
          isFalse,
          reason: 'Found Mode 04 transmit call in ${file.path}',
        );
        expect(
          forbiddenUiText.hasMatch(content),
          isFalse,
          reason: 'Found forbidden clear/reset UI string in ${file.path}',
        );
      }
    });
  });
}
