import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/network/api_client.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/features/auth/application/auth_controller.dart';

class TasksState {
  final List<TaskItem> tasks;
  final bool loading;
  final String? error;

  const TasksState({this.tasks = const [], this.loading = false, this.error});

  List<TaskItem> get rootTasks {
    final roots = tasks.where((t) => t.parentId == null).toList();
    roots.sort((a, b) {
      if (a.isDone != b.isDone) return a.isDone ? 1 : -1;
      if (a.priority != b.priority) return b.priority.compareTo(a.priority);
      return a.updatedAt.compareTo(b.updatedAt);
    });
    return roots;
  }

  List<TaskItem> childrenOf(String parentId) =>
      tasks.where((t) => t.parentId == parentId && !t.isDeleted).toList();

  TasksState copyWith({List<TaskItem>? tasks, bool? loading, String? error, bool clearError = false}) =>
      TasksState(
        tasks: tasks ?? this.tasks,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
      );
}

final tasksControllerProvider = NotifierProvider<TasksController, TasksState>(TasksController.new);

class TasksController extends Notifier<TasksState> {
  @override
  TasksState build() {
    Future.microtask(reload);
    return const TasksState();
  }

  String? get _userId => ref.read(authControllerProvider).user?.id;

  Future<void> reload() async {
    final userId = _userId;
    if (userId == null) return;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final tasks = await ref.read(localDbProvider).allTasks(userId);
      state = state.copyWith(tasks: tasks, loading: false);
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  Future<bool> saveTask({
    String? id,
    required String title,
    String? notes,
    int priority = 0,
    DateTime? dueAt,
    int? estimatedMinutes,
    String? parentId,
    String? status,
  }) async {
    final userId = _userId;
    if (userId == null) return false;
    final payload = <String, dynamic>{
      'title': title,
      'notes': notes,
      'priority': priority,
      if (dueAt != null) 'dueAt': dueAt.toUtc().toIso8601String(),
      if (estimatedMinutes != null) 'estimatedMinutes': estimatedMinutes,
      if (parentId != null) 'parentId': parentId,
      if (status != null) 'status': status,
    };
    try {
      final response = id == null
          ? await ref.read(apiClientProvider).dio.post('/tasks', data: payload)
          : await ref.read(apiClientProvider).dio.patch('/tasks/$id', data: payload);
      final task = TaskItem.fromJson(response.data as Map<String, dynamic>);
      await ref.read(localDbProvider).upsertTasks(userId, [task]);
      await reload();
      return true;
    } catch (e) {
      state = state.copyWith(error: ApiClient.errorMessage(e));
      return false;
    }
  }

  Future<bool> toggleDone(TaskItem task) async {
    return saveTask(
      id: task.id,
      title: task.title,
      notes: task.notes,
      priority: task.priority,
      estimatedMinutes: task.estimatedMinutes,
      status: task.isDone ? 'TODO' : 'DONE',
    );
  }

  Future<bool> deleteTask(String id) async {
    try {
      await ref.read(apiClientProvider).dio.delete('/tasks/$id');
      final userId = _userId;
      if (userId != null) {
        await ref.read(syncServiceProvider).syncAll(userId);
      }
      await reload();
      return true;
    } catch (e) {
      state = state.copyWith(error: ApiClient.errorMessage(e));
      return false;
    }
  }
}
