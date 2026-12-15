import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'backup/export_service.dart';
import 'desktop/capsule_service.dart';
import 'desktop/shortcut_service.dart';
import 'desktop/taskbar_service.dart';
import 'network/api_client.dart';
import 'notifications/reminder_service.dart';
import 'notifications/water_reminder_service.dart';
import 'storage/local_db.dart';
import 'storage/token_storage.dart';
import 'sync/sync_service.dart';

final tokenStorageProvider = Provider((ref) => TokenStorage());
final apiClientProvider =
    Provider((ref) => ApiClient(ref.watch(tokenStorageProvider)));
final localDbProvider = Provider((ref) => LocalDb());
final exportServiceProvider =
    Provider((ref) => ExportService(ref.watch(localDbProvider)));
final syncServiceProvider = Provider((ref) =>
    SyncService(ref.watch(apiClientProvider), ref.watch(localDbProvider)));
final reminderServiceProvider =
    Provider((ref) => ReminderService(ref.watch(localDbProvider)));
final taskbarServiceProvider = Provider((ref) => TaskbarService());
final capsuleServiceProvider = Provider((ref) => CapsuleService());
final shortcutServiceProvider = Provider((ref) => DesktopShortcutService());
final waterReminderServiceProvider =
    Provider((ref) => WaterReminderService(ref.watch(reminderServiceProvider)));
final pendingReviewsProvider = StreamProvider(
  (ref) => ref.watch(reminderServiceProvider).pendingReviewsStream,
);
