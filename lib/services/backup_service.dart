import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../models/maintenance_models.dart';
import 'storage_service.dart';

class BackupResult {
  final bool success;
  final String messageEn;
  final String messageAr;
  final String? path;

  const BackupResult({
    required this.success,
    required this.messageEn,
    required this.messageAr,
    this.path,
  });
}

/// Strictly LOCAL file backup & restore (`civic_backup.json`).
/// NO cloud storage, NO Google Sign-In, NO network calls.
class BackupService {
  final StorageService storage;

  BackupService(this.storage);

  Future<BackupResult> exportLocalBackup() async {
    try {
      final payload = storage.buildBackupPayload();
      final jsonText = const JsonEncoder.withIndent('  ').convert(payload.toJson());
      final bytes = Uint8List.fromList(utf8.encode(jsonText));

      Uri? savedUri;
      try {
        savedUri = await FilePicker.saveFile(
          fileName: 'civic_backup.json',
          bytes: bytes,
          mimeType: 'application/json',
          dialogTitle: 'حفظ نسخة احتياطية — civic_backup.json',
        );
      } catch (_) {
        savedUri = null;
      }

      if (savedUri != null) {
        return BackupResult(
          success: true,
          path: savedUri.toString(),
          messageEn: 'Backup exported successfully',
          messageAr: 'تم حفظ النسخة الاحتياطية بنجاح على الهاتف.',
        );
      }

      // Fallback: save directly to app documents directory if picker unsupported/cancelled
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/civic_backup.json');
      await file.writeAsBytes(bytes, flush: true);

      return BackupResult(
        success: true,
        path: file.path,
        messageEn: 'Saved to local app storage',
        messageAr: 'تم حفظ الملف محلياً داخل مجلد التطبيق: civic_backup.json',
      );
    } catch (e) {
      return BackupResult(
        success: false,
        messageEn: 'Export failed: $e',
        messageAr: 'تعذر حفظ النسخة الاحتياطية.',
      );
    }
  }

  Future<BackupResult> importLocalBackup() async {
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: 'استعادة نسخة احتياطية — civic_backup.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );

      if (files.isEmpty) {
        return const BackupResult(
          success: false,
          messageEn: 'Import cancelled',
          messageAr: 'تم إلغاء الاستعادة.',
        );
      }

      final bytes = await files.first.readAsBytes();
      final jsonText = utf8.decode(bytes);
      final map = jsonDecode(jsonText) as Map<String, dynamic>;
      final payload = CivicBackupPayload.fromJson(map);
      storage.restoreFromBackup(payload);

      return BackupResult(
        success: true,
        path: files.first.name,
        messageEn:
            'Restored ${payload.maintenanceItems.length} maintenance items, ${payload.tripHistory.length} trips, ${payload.faultHistory.length} DTC logs.',
        messageAr:
            'تمت استعادة البيانات بنجاح (العداد: ${payload.odometerKm.toStringAsFixed(0)} كم، الرحلات: ${payload.tripHistory.length}، سجل الأعطال: ${payload.faultHistory.length}).',
      );
    } catch (e) {
      return BackupResult(
        success: false,
        messageEn: 'Import failed: $e',
        messageAr: 'ملف النسخة الاحتياطية غير صالح أو تعذرت قراءته.',
      );
    }
  }
}
