import 'package:material_ui/material_ui.dart';

import '../theme/civic_theme.dart';

/// Built-in bilingual Connection Help Guide for ELM327 / Vgate iCar2 adapters.
class ConnectionHelpDialog extends StatelessWidget {
  const ConnectionHelpDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const ConnectionHelpDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.bluetooth_connected, color: CivicTheme.civicBlue),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'OBD2 Connection Guide',
              style: CivicTheme.telemetryNumber(
                size: 20,
                color: CivicTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _step(
              '1',
              'Plug Adapter into Civic OBD2 Port',
              'ركّب قطعة ELM327 أو Vgate iCar2 في فيشة الفحص أسفل الدركسيون على اليسار، وشغّل الكونتاكت (ON) أو المحرك.',
            ),
            const SizedBox(height: 10),
            _step(
              '2',
              'Classic SPP vs BLE Pairing',
              'لنسخ Bluetooth Classic (SPP): اعمل Pair من إعدادات بلوتوث الهاتف أولاً برمز (1234 أو 0000). لنسخ BLE (مثل iCar2 BLE): اضغط Scan BLE داخل التطبيق مباشرة بدون Pair.',
            ),
            const SizedBox(height: 10),
            _step(
              '3',
              'Dual Bluetooth Coexistence (Music & Calls)',
              'التطبيق يستخدم بروفايل البيانات فقط (SPP / BLE) ولا يتدخل في الصوت (A2DP / HFP) — يمكنك سماع الموسيقى وإجراء المكالمات عبر الشاشة في نفس الوقت.',
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: CivicTheme.cardDecoration(
                bgColor: CivicTheme.emeraldHealthy.withValues(alpha: 0.08),
                borderColor: CivicTheme.emeraldHealthy.withValues(alpha: 0.4),
                radius: 10,
              ),
              child: Text(
                'وضع القراءة فقط الآمن: لا يرسل التطبيق أي أوامر مسح أعطال (Mode 04) أو تعديل على كمبيوتر السيارة إطلاقاً.',
                textDirection: TextDirection.rtl,
                style: CivicTheme.arabic(
                  size: 12.5,
                  color: CivicTheme.emeraldHealthy,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('GOT IT / حسناً'),
        ),
      ],
    );
  }

  Widget _step(String numText, String titleEn, String descAr) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: CivicTheme.cardDecoration(
        bgColor: CivicTheme.bgObsidian,
        radius: 10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 11,
                backgroundColor: CivicTheme.civicDeepBlue,
                child: Text(
                  numText,
                  style: CivicTheme.labelEn(
                    size: 12,
                    color: CivicTheme.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  titleEn,
                  style: CivicTheme.telemetryNumber(
                    size: 14,
                    color: CivicTheme.civicBlue,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            descAr,
            textDirection: TextDirection.rtl,
            style: CivicTheme.arabic(
              size: 12,
              color: CivicTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
