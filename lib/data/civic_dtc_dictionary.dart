import '../models/diagnostic_models.dart';

class DtcDictionaryEntry {
  final String titleEn;
  final String titleAr;
  final String adviceAr;

  const DtcDictionaryEntry({
    required this.titleEn,
    required this.titleAr,
    required this.adviceAr,
  });
}

/// Local offline bilingual dictionary for Honda Civic 8th Gen (R16A / R18A).
class CivicDtcDictionary {
  CivicDtcDictionary._();

  static const Map<String, DtcDictionaryEntry> _entries = {
    'P0135': DtcDictionaryEntry(
      titleEn: 'O2 Sensor Heater Circuit (Bank 1 Sensor 1)',
      titleAr: 'عطل دائرة سخان حساس الشكمان الأمامي',
      adviceAr: 'افحص فيشة وأسلاك حساس الشكمان العلوي وفيوز السخان قبل الاستبدال.',
    ),
    'P0141': DtcDictionaryEntry(
      titleEn: 'O2 Sensor Heater Circuit (Bank 1 Sensor 2)',
      titleAr: 'عطل دائرة سخان حساس الشكمان الخلفي',
      adviceAr: 'تحقق من أسلاك حساس الشكمان السفلي أسفل السيارة ومن السخان الداخلي.',
    ),
    'P0171': DtcDictionaryEntry(
      titleEn: 'System Too Lean (Bank 1)',
      titleAr: 'خليط الوقود فقير (هواء زائد أو بنزين قليل)',
      adviceAr:
          'افحص خرطوم الهواء بعد الفلتر، تسريب الفاكيوم، حساس MAF، وضغط طرمبة البنزين.',
    ),
    'P0172': DtcDictionaryEntry(
      titleEn: 'System Too Rich (Bank 1)',
      titleAr: 'خليط الوقود غني (بنزين زائد)',
      adviceAr:
          'افحص فلتر الهواء المسدود، تسييل الرشاشات، أو قراءة حساس الشكمان الأمامي.',
    ),
    'P0300': DtcDictionaryEntry(
      titleEn: 'Random/Multiple Cylinder Misfire Detected',
      titleAr: 'تقطيع عشوائي في عدة سلندرات (Misfire)',
      adviceAr:
          'افحص حالة البوجيهات NGK Iridium والمباين (الكويلات) وضغط الوقود وخلوص الصبابات.',
    ),
    'P0301': DtcDictionaryEntry(
      titleEn: 'Cylinder 1 Misfire Detected',
      titleAr: 'تقطيع إشعال في السلندر رقم 1',
      adviceAr: 'بدّل مبينة السلندر 1 مع سلندر آخر لتحديد العطل وافحص البوجيه رقم 1.',
    ),
    'P0302': DtcDictionaryEntry(
      titleEn: 'Cylinder 2 Misfire Detected',
      titleAr: 'تقطيع إشعال في السلندر رقم 2',
      adviceAr: 'بدّل مبينة السلندر 2 مع سلندر آخر لتحديد العطل وافحص البوجيه رقم 2.',
    ),
    'P0303': DtcDictionaryEntry(
      titleEn: 'Cylinder 3 Misfire Detected',
      titleAr: 'تقطيع إشعال في السلندر رقم 3',
      adviceAr: 'بدّل مبينة السلندر 3 مع سلندر آخر لتحديد العطل وافحص البوجيه رقم 3.',
    ),
    'P0304': DtcDictionaryEntry(
      titleEn: 'Cylinder 4 Misfire Detected',
      titleAr: 'تقطيع إشعال في السلندر رقم 4',
      adviceAr: 'بدّل مبينة السلندر 4 مع سلندر آخر لتحديد العطل وافحص البوجيه رقم 4.',
    ),
    'P0420': DtcDictionaryEntry(
      titleEn: 'Catalyst System Efficiency Below Threshold (Bank 1)',
      titleAr: 'كفاءة علبة البيئة (الكتالايزر) أقل من الحد الطبيعي',
      adviceAr:
          'قارن قراءة حساس الشكمان الأمامي بالخلفي؛ قد يكون السبب ضعف الكتالايزر أو تسريب عادم.',
    ),
    'P0505': DtcDictionaryEntry(
      titleEn: 'Idle Air Control System Malfunction',
      titleAr: 'خلل في نظام التحكم بالسلانسيه (IAC / الثروتل)',
      adviceAr: 'نظّف بوابة الهواء (الثروتل) وأعد ضبط السلانسيه وافحص تسريبات الهواء.',
    ),
    'P0113': DtcDictionaryEntry(
      titleEn: 'Intake Air Temp Sensor Circuit High Input',
      titleAr: 'إشارة عالية من حساس حرارة هواء السحب (IAT)',
      adviceAr: 'افحص فيشة حساس MAF/IAT وتأكد من عدم قطع الأسلاك.',
    ),
    'P0118': DtcDictionaryEntry(
      titleEn: 'Engine Coolant Temp Sensor Circuit High Input',
      titleAr: 'إشارة عالية من حساس حرارة المياه (ECT)',
      adviceAr: 'افحص حساس الحرارة وفيشته وتأكد من مستوى سائل التبريد.',
    ),
    'P0128': DtcDictionaryEntry(
      titleEn: 'Coolant Thermostat Below Regulating Temperature',
      titleAr: 'حرارة المحرك أقل من المطلوب (الثرموستات مفتوح)',
      adviceAr: 'غالباً ثرموستات الكوعة عالق في الوضع المفتوح ويحتاج استبدال.',
    ),
    'P0107': DtcDictionaryEntry(
      titleEn: 'MAP Sensor Circuit Low Input',
      titleAr: 'إشارة منخفضة من حساس ضغط المانيفولد (MAP)',
      adviceAr: 'افحص فيشة حساس MAP وخراطيم الهواء.',
    ),
    'P0108': DtcDictionaryEntry(
      titleEn: 'MAP Sensor Circuit High Input',
      titleAr: 'إشارة عالية من حساس ضغط المانيفولد (MAP)',
      adviceAr: 'افحص سلك الإشارة لحساس MAP وجودة التغذية 5V.',
    ),
    'P0122': DtcDictionaryEntry(
      titleEn: 'Throttle Position Sensor A Circuit Low',
      titleAr: 'جهد منخفض لحساس بوابة الهواء (TPS)',
      adviceAr: 'افحص فيشة البوابة وأسلاكها ونظافة الثروتل.',
    ),
    'P0123': DtcDictionaryEntry(
      titleEn: 'Throttle Position Sensor A Circuit High',
      titleAr: 'جهد عالٍ لحساس بوابة الهواء (TPS)',
      adviceAr: 'افحص أسلاك بوابة الهواء واحتمالية وجود قصر كهربائي.',
    ),
    'P0131': DtcDictionaryEntry(
      titleEn: 'O2 Sensor Circuit Low Voltage (Bank 1 Sensor 1)',
      titleAr: 'جهد منخفض في حساس الشكمان الأمامي',
      adviceAr: 'افحص تسريبات الهواء والأسلاك وحساس الشكمان العلوي.',
    ),
    'P0134': DtcDictionaryEntry(
      titleEn: 'O2 Sensor Circuit No Activity (Bank 1 Sensor 1)',
      titleAr: 'توقف استجابة حساس الشكمان الأمامي',
      adviceAr: 'الحساس لا يرسل إشارة متغيرة؛ افحص الفيشة أو استبدل الحساس.',
    ),
    'P0325': DtcDictionaryEntry(
      titleEn: 'Knock Sensor 1 Circuit Malfunction',
      titleAr: 'عطل دائرة حساس الصفع (Knock Sensor)',
      adviceAr: 'افحص حساس الصفع وأسلاكه وتأكد من استخدام بنزين أوكتان مناسب (92 أو 95).',
    ),
    'P0335': DtcDictionaryEntry(
      titleEn: 'Crankshaft Position Sensor A Circuit Malfunction',
      titleAr: 'عطل حساس الكرنك (CKP)',
      adviceAr: 'افحص فيشة وأسلاك حساس الكرنك أسفل المحرك قبل التغيير.',
    ),
    'P0340': DtcDictionaryEntry(
      titleEn: 'Camshaft Position Sensor A Circuit Malfunction',
      titleAr: 'عطل حساس الكامة (CMP)',
      adviceAr: 'افحص فيشة حساس الكامة ومستوى الزيت وتوقيت الجنزير.',
    ),
    'P0401': DtcDictionaryEntry(
      titleEn: 'EGR Flow Insufficient Detected',
      titleAr: 'ضعف تدفق غاز صمام إعادة تدوير العادم (EGR)',
      adviceAr: 'نظّف صمام EGR ومساراته الكربونية.',
    ),
    'P0442': DtcDictionaryEntry(
      titleEn: 'EVAP System Small Leak Detected',
      titleAr: 'تسريب صغير في نظام بخار الوقود (EVAP)',
      adviceAr: 'تأكد من إحكام غطاء التانك وخراطيم الكانستر.',
    ),
    'P0455': DtcDictionaryEntry(
      titleEn: 'EVAP System Large Leak Detected',
      titleAr: 'تسريب كبير في نظام بخار الوقود (EVAP)',
      adviceAr: 'افحص غطاء التانك وصمام البخار (Purge Valve).',
    ),
    'P0507': DtcDictionaryEntry(
      titleEn: 'Idle Air Control System RPM Higher Than Expected',
      titleAr: 'ارتفاع عدد لفات السلانسيه عن الطبيعي',
      adviceAr: 'غالباً تسريب هواء بعد البوابة أو حاجة لإعادة برمجة/تنظيف الثروتل.',
    ),
    'P0562': DtcDictionaryEntry(
      titleEn: 'System Voltage Low',
      titleAr: 'انخفاض جهد النظام الكهربائي',
      adviceAr: 'افحص شحن الدينامو وعمر البطارية وكابلات الأرضي.',
    ),
    'P2646': DtcDictionaryEntry(
      titleEn: 'VTEC Rocker Arm Oil Pressure Switch Circuit Low',
      titleAr: 'انخفاض ضغط/إشارة حساس زيت نظام VTEC',
      adviceAr: 'تحقق فوراً من مستوى ولزوجة زيت المحرك (5W-30/0W-20) وفلتر سولينويد VTEC.',
    ),
  };

  static DtcCode lookup(String rawCode, DtcCategory category) {
    final code = rawCode.trim().toUpperCase();
    final match = _entries[code];
    if (match != null) {
      return DtcCode(
        code: code,
        category: category,
        titleEn: match.titleEn,
        titleAr: match.titleAr,
        adviceAr: match.adviceAr,
      );
    }

    final prefix = code.isNotEmpty ? code[0] : 'P';
    final (groupEn, groupAr) = switch (prefix) {
      'P' => ('Powertrain Diagnostic Code', 'كود عطل في المحرك أو ناقل الحركة'),
      'C' => ('Chassis Diagnostic Code', 'كود عطل في نظام الشاسيه أو ABS'),
      'B' => ('Body Diagnostic Code', 'كود عطل في كهرباء الهيكل'),
      'U' => ('Network Communication Code', 'كود عطل اتصال شبكة CAN'),
      _ => ('Generic OBD-II Code', 'كود تشخيص قياسي'),
    };

    return DtcCode(
      code: code,
      category: category,
      titleEn: groupEn,
      titleAr: groupAr,
      adviceAr: 'راجع الكود عبر فني مختص بهوندا مع الاحتفاظ بقراءات Freeze Frame.',
    );
  }
}
