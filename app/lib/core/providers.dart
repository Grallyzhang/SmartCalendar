import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'network/api_client.dart';
import 'notifications/reminder_service.dart';
import 'storage/local_db.dart';
import 'storage/token_storage.dart';
import 'sync/sync_service.dart';

final tokenStorageProvider = Provider((ref) => TokenStorage());
final apiClientProvider = Provider((ref) => ApiClient(ref.watch(tokenStorageProvider)));
final localDbProvider = Provider((ref) => LocalDb());
final syncServiceProvider =
    Provider((ref) => SyncService(ref.watch(apiClientProvider), ref.watch(localDbProvider)));
final reminderServiceProvider = Provider((ref) => ReminderService());
