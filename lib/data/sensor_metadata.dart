/// Metadata describing a live Civic R16A telemetry sensor for tap-to-inspect dialogs.
class SensorMetadata {
  final String key;
  final String titleEn;
  final String titleAr;
  final String unit;
  final String normalRange;
  final String explanationAr;
  final int? pid; // Null for AT commands or derived metrics.
  final double chartMin;
  final double chartMax;

  const SensorMetadata({
    required this.key,
    required this.titleEn,
    required this.titleAr,
    required this.unit,
    required this.normalRange,
    required this.explanationAr,
    this.pid,
    required this.chartMin,
    required this.chartMax,
  });
}

class CivicSensorCatalog {
  CivicSensorCatalog._();

  static const Map<String, SensorMetadata> byKey = {
    'rpm': SensorMetadata(
      key: 'rpm',
      titleEn: 'Engine RPM',
      titleAr: 'عدد لفات المحرك',
      unit: 'RPM',
      normalRange: '700 – 850 idle | Redline 6800',
      explanationAr:
          'الوضع الطبيعي للـ R16A على السلانسيه من 700 إلى 850 لفة/دقيقة بدون تشغيل التكييف، ويرتفع قليلاً مع التكييف. الخط الأحمر يبدأ عند 6800.',
      pid: 0x0C,
      chartMin: 0,
      chartMax: 8000,
    ),
    'speed': SensorMetadata(
      key: 'speed',
      titleEn: 'Vehicle Speed',
      titleAr: 'سرعة السيارة',
      unit: 'km/h',
      normalRange: '0 – 180 km/h',
      explanationAr:
          'السرعة الفعلية المقروءة من كمبيوتر السيارة عبر حساس السرعة VSS.',
      pid: 0x0D,
      chartMin: 0,
      chartMax: 180,
    ),
    'coolant': SensorMetadata(
      key: 'coolant',
      titleEn: 'Coolant Temp',
      titleAr: 'حرارة سائل التبريد',
      unit: '°C',
      normalRange: '85 – 95 °C',
      explanationAr:
          'الحرارة المثالية لمحرك Civic R16A بين 85 و95 درجة مئوية. تعمل مروحة التبريد غالباً حول 93–96°C. إذا تجاوزت 98°C يجب الفحص فوراً.',
      pid: 0x05,
      chartMin: 40,
      chartMax: 120,
    ),
    'iat': SensorMetadata(
      key: 'iat',
      titleEn: 'Intake Air Temp',
      titleAr: 'حرارة هواء السحب',
      unit: '°C',
      normalRange: '20 – 55 °C',
      explanationAr:
          'حرارة الهواء الداخل للمحرك عبر الفلتر. ارتفاعها الكبير أثناء الزحام يقلل الأداء قليلاً ويزيد احتمال الصفع (Knock).',
      pid: 0x0F,
      chartMin: 0,
      chartMax: 80,
    ),
    'load': SensorMetadata(
      key: 'load',
      titleEn: 'Engine Load',
      titleAr: 'حمل المحرك',
      unit: '%',
      normalRange: '18 – 30% idle | 30 – 65% cruise',
      explanationAr:
          'نسبة الجهد المبذول من المحرك. ارتفاع الحمل عن 35% على السلانسيه قد يشير لانسداد فلتر الهواء أو مشكلة في الشمعات أو التكييف.',
      pid: 0x04,
      chartMin: 0,
      chartMax: 100,
    ),
    'throttle': SensorMetadata(
      key: 'throttle',
      titleEn: 'Throttle Position',
      titleAr: 'فتحة البوابة (الثروتل)',
      unit: '%',
      normalRange: '11 – 16% idle | up to 90% WOT',
      explanationAr:
          'نسبة فتح بوابة الهواء. في سيفيك 8th Gen قراءة السلانسيه تكون عادة بين 11% و16%؛ إذا تجاوزت 18% فغالباً البوابة تحتاج تنظيف.',
      pid: 0x11,
      chartMin: 0,
      chartMax: 100,
    ),
    'fuel': SensorMetadata(
      key: 'fuel',
      titleEn: 'Fuel Economy',
      titleAr: 'استهلاك الوقود اللحظي',
      unit: 'L/100km',
      normalRange: '6.0 – 8.5 highway | 9.0 – 12.0 city',
      explanationAr:
          'محسوب من قراءة حساس MAF أو معادلة Speed-Density لمحرك 1.6L. كلما قل الرقم L/100km زاد التوفير (وزاد km/L).',
      pid: null,
      chartMin: 0,
      chartMax: 20,
    ),
    'voltage': SensorMetadata(
      key: 'voltage',
      titleEn: 'Battery / Alternator',
      titleAr: 'جهد البطارية والدينامو',
      unit: 'V',
      normalRange: '12.4 – 12.7V off | 13.6 – 14.4V running',
      explanationAr:
          'أثناء التشغيل يجب أن يثبت الشحن بين 13.6 و14.4 فولت. هبوطه عن 12.2V أثناء القيادة يعني ضعف الدينامو أو سير المجموعة.',
      pid: null,
      chartMin: 10,
      chartMax: 16,
    ),
    'stft': SensorMetadata(
      key: 'stft',
      titleEn: 'STFT Bank 1',
      titleAr: 'تعديل الوقود اللحظي',
      unit: '%',
      normalRange: '-7% to +7%',
      explanationAr:
          'التصحيح اللحظي لنسبة الوقود/الهواء. القيم الموجبة تعني خليط فقير (هواء زائد) والسالبة تعني خليط غني (بنزين زائد).',
      pid: 0x06,
      chartMin: -25,
      chartMax: 25,
    ),
    'ltft': SensorMetadata(
      key: 'ltft',
      titleEn: 'LTFT Bank 1',
      titleAr: 'تعديل الوقود طويل المدى',
      unit: '%',
      normalRange: '-7% to +7% (Alert > ±12%)',
      explanationAr:
          'المتوسط التراكمي لتعديل الوقود. إذا تجاوز +12% تحقق من تسريب هواء أو ضعف طرمبة البنزين أو الرشاشات. وإذا قل عن -12% تحقق من الرشاشات أو حساس الشكمان.',
      pid: 0x07,
      chartMin: -25,
      chartMax: 25,
    ),
    'timing': SensorMetadata(
      key: 'timing',
      titleEn: 'Ignition Timing',
      titleAr: 'تقديم الإشعال (الشرارة)',
      unit: '°',
      normalRange: '8 – 16° idle | 20 – 40° cruise',
      explanationAr:
          'تقديم زاوية الشرارة يساعد في كشف جودة البنزين (الأوكتان) أو حدوث الصفع (Knock) عند التسارع.',
      pid: 0x0E,
      chartMin: -10,
      chartMax: 50,
    ),
    'o2s1': SensorMetadata(
      key: 'o2s1',
      titleEn: 'O2 Bank 1 Sensor 1',
      titleAr: 'حساس شكمان أمامي (الخلط)',
      unit: 'V',
      normalRange: '0.10 – 0.90 V oscillating',
      explanationAr:
          'حساس الشكمان العلوي يتذبذب بسرعة بين 0.1V و0.85V عند ثبات السرعة. ثباته على رقم واحد قد يشير لتلف الحساس.',
      pid: 0x14,
      chartMin: 0,
      chartMax: 1.2,
    ),
    'o2s2': SensorMetadata(
      key: 'o2s2',
      titleEn: 'O2 Bank 1 Sensor 2',
      titleAr: 'حساس شكمان خلفي (البيئة)',
      unit: 'V',
      normalRange: '0.60 – 0.78 V steady',
      explanationAr:
          'يقيس كفاءة علبة البيئة (الكتالايزر). يجب أن يكون مستقراً تقريباً حول 0.65–0.75 فولت؛ تذبذبه السريع يشير لضعف الكتالايزر.',
      pid: 0x15,
      chartMin: 0,
      chartMax: 1.2,
    ),
    'runtime': SensorMetadata(
      key: 'runtime',
      titleEn: 'Engine Run Time',
      titleAr: 'مدة تشغيل المحرك',
      unit: 'min',
      normalRange: 'Since start',
      explanationAr: 'الوقت المنقضي منذ تشغيل المحرك في الرحلة الحالية.',
      pid: 0x1F,
      chartMin: 0,
      chartMax: 120,
    ),
    'milDist': SensorMetadata(
      key: 'milDist',
      titleEn: 'Dist. with MIL On',
      titleAr: 'المسافة مع إضاءة لمبة الأعطال',
      unit: 'km',
      normalRange: '0 km ideal',
      explanationAr:
          'المسافة التي قطعتها السيارة منذ إضاءة لمبة Check Engine. القيمة المثالية هي 0 كم.',
      pid: 0x21,
      chartMin: 0,
      chartMax: 500,
    ),
    'clearDist': SensorMetadata(
      key: 'clearDist',
      titleEn: 'Dist. Since Clear',
      titleAr: 'المسافة منذ آخر مسح أكواد',
      unit: 'km',
      normalRange: 'Higher = stable ECU history',
      explanationAr:
          'المسافة المقطوعة منذ آخر مرة تم فيها مسح الأكواد أو فصل البطارية. كلما كبرت دون ظهور أعطال دل ذلك على ثبات حالة المحرك.',
      pid: 0x31,
      chartMin: 0,
      chartMax: 10000,
    ),
  };

  /// Chart-friendly selectable metrics.
  static const List<String> chartMetricKeys = [
    'rpm',
    'speed',
    'coolant',
    'load',
    'throttle',
    'stft',
    'ltft',
    'timing',
    'o2s1',
    'o2s2',
    'iat',
    'voltage',
    'fuel',
  ];
}
