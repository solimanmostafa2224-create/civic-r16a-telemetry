import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../models/telemetry_data.dart';

enum AlertType { highCoolant, lowVoltage, extremeLtft, newDtc }

class ActiveAlert {
  final AlertType type;
  final String messageEn;
  final String messageAr;
  final HealthSeverity severity;
  final DateTime triggeredAt;

  const ActiveAlert({
    required this.type,
    required this.messageEn,
    required this.messageAr,
    required this.severity,
    required this.triggeredAt,
  });
}

/// Manages visual + voice (`flutter_tts`) safety alerts with cooldown throttling.
class AlertService {
  static const Duration _cooldown = Duration(seconds: 25);

  final FlutterTts _tts = FlutterTts();
  final Map<AlertType, DateTime> _lastTriggered = {};
  final ValueNotifier<ActiveAlert?> activeAlertNotifier =
      ValueNotifier<ActiveAlert?>(null);

  bool voiceEnabled = true;
  bool _ttsInitialized = false;

  Future<void> _ensureTts() async {
    if (_ttsInitialized) return;
    _ttsInitialized = true;
    try {
      await _tts.setSpeechRate(0.5);
      await _tts.setVolume(0.95);
      await _tts.setLanguage('ar-EG');
    } catch (_) {
      // Safe no-op on devices/head-units without a TTS engine or in tests.
    }
  }

  void evaluateTelemetry(TelemetrySnapshot snap) {
    final coolant = snap.coolantC;
    if (coolant != null && coolant > 98.0) {
      _trigger(
        AlertType.highCoolant,
        'Warning: High coolant temperature ${coolant.toStringAsFixed(0)}°C',
        'تحذير: حرارة المحرك مرتفعة ${coolant.toStringAsFixed(0)} درجة',
        HealthSeverity.critical,
      );
      return;
    }

    final voltage = snap.voltageV;
    if (voltage != null && (snap.rpm ?? 0) > 450 && voltage < 12.2) {
      _trigger(
        AlertType.lowVoltage,
        'Warning: Low charging voltage ${voltage.toStringAsFixed(1)}V',
        'تحذير: جهد البطارية أو الدينامو منخفض ${voltage.toStringAsFixed(1)} فولت',
        HealthSeverity.critical,
      );
      return;
    }

    final ltft = snap.ltftPct;
    if (ltft != null && ltft.abs() > 12.0) {
      _trigger(
        AlertType.extremeLtft,
        'Alert: Fuel Trim LTFT ${ltft.toStringAsFixed(1)}%',
        'تنبيه: خلل في نسبة الوقود طويلة المدى ${ltft.toStringAsFixed(1)} بالمئة',
        HealthSeverity.warning,
      );
    }
  }

  void notifyNewDtc(String code) {
    _trigger(
      AlertType.newDtc,
      'New DTC Detected: $code',
      'تنبيه: تم اكتشاف كود عطل جديد $code',
      HealthSeverity.warning,
    );
  }

  void _trigger(
    AlertType type,
    String en,
    String ar,
    HealthSeverity severity,
  ) {
    final now = DateTime.now();
    final prev = _lastTriggered[type];
    if (prev != null && now.difference(prev) < _cooldown) {
      return;
    }
    _lastTriggered[type] = now;

    activeAlertNotifier.value = ActiveAlert(
      type: type,
      messageEn: en,
      messageAr: ar,
      severity: severity,
      triggeredAt: now,
    );

    if (voiceEnabled) {
      _speak(ar);
    }
  }

  Future<void> _speak(String text) async {
    try {
      await _ensureTts();
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  void dismissBanner() {
    activeAlertNotifier.value = null;
  }

  void dispose() {
    if (_ttsInitialized) {
      _tts.stop().catchError((_) => null);
    }
    activeAlertNotifier.dispose();
  }
}
