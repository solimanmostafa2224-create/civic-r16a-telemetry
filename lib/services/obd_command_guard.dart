/// Thrown if any code path ever attempts to transmit a non-whitelisted
/// or ECU-mutating command (such as emissions erasure / write commands).
class ReadOnlyViolationException implements Exception {
  final String blockedCommand;
  final String reason;

  const ReadOnlyViolationException(this.blockedCommand, this.reason);

  @override
  String toString() =>
      'ReadOnlyViolationException: Blocked "$blockedCommand" ($reason)';
}

/// Strictly enforces READ-ONLY OBD-II communication.
///
/// Only safe ELM327 initialization/info AT commands and read-only OBD-II modes
/// (`01`, `02`, `03`, `06`, `07`, `09`, `0A`) are permitted.
/// Service `04` and all write/security/routine commands are hard-blocked.
class ObdCommandGuard {
  ObdCommandGuard._();

  static const Set<String> _allowedAtCommands = {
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
    'ATDPN',
    'ATRV',
    'ATI',
    'AT@1',
  };

  /// Allowed read-only CAN multi-PID batch request (`010C` + `010D` + `0111`).
  static const Set<String> _allowedMultiPidCommands = {
    '010C0D11',
  };

  static final RegExp _mode01Pattern = RegExp(r'^01[0-9A-F]{2}1?$');
  static final RegExp _mode02Pattern = RegExp(r'^02[0-9A-F]{2}(?:[0-9A-F]{2})?$');
  static final RegExp _mode06Pattern = RegExp(r'^06[0-9A-F]{2}$');
  static final RegExp _mode09Pattern = RegExp(r'^09[0-9A-F]{2}$');

  /// Normalizes an OBD/AT command by trimming, uppercasing, and removing spaces.
  static String normalize(String rawCommand) {
    return rawCommand
        .replaceAll('\r', '')
        .replaceAll('\n', '')
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'\s+'), '');
  }

  /// Returns `true` if [rawCommand] is strictly read-only and whitelisted.
  static bool isAllowed(String rawCommand) {
    final normalized = normalize(rawCommand);
    if (normalized.isEmpty) return false;

    if (_allowedAtCommands.contains(normalized) ||
        _allowedMultiPidCommands.contains(normalized)) {
      return true;
    }

    if (normalized == '03' || normalized == '07' || normalized == '0A') {
      return true;
    }

    if (_mode01Pattern.hasMatch(normalized) ||
        _mode02Pattern.hasMatch(normalized) ||
        _mode06Pattern.hasMatch(normalized) ||
        _mode09Pattern.hasMatch(normalized)) {
      return true;
    }

    return false;
  }

  /// Validates [rawCommand] against the read-only whitelist and returns the
  /// normalized command string. Throws [ReadOnlyViolationException] if blocked.
  static String assertReadOnly(String rawCommand) {
    final normalized = normalize(rawCommand);
    if (normalized.isEmpty) {
      throw const ReadOnlyViolationException('', 'Empty command not permitted');
    }

    if (normalized.startsWith('04')) {
      throw ReadOnlyViolationException(
        normalized,
        'Emissions erasure service 0x04 is strictly prohibited',
      );
    }

    if (!isAllowed(normalized)) {
      throw ReadOnlyViolationException(
        normalized,
        'Command is not in the strict read-only whitelist',
      );
    }

    return normalized;
  }
}
