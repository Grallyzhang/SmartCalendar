import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/network/api_client.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/features/auth/application/auth_controller.dart';
import 'package:smart_calendar/features/today/application/today_logs_controller.dart';

enum TaskView { inbox, myDay, list, tag }

enum TaskSort { sortOrder, priority, dueAt }

const _notProvided = Object();

class TasksState {
  final List<TaskItem> tasks;
  final List<TaskList> lists;
  final List<Tag> tags;
  final bool loading;
  final String? error;
  final TaskView view;
  final String? selectedListId;
  final String? selectedTagId;
  final TaskSort sort;
  final bool showCompleted;

  const TasksState({
    this.tasks = const [],
    this.lists = const [],
    this.tags = const [],
    this.loading = false,
    this.error,
    this.view = TaskView.inbox,
    this.selectedListId,
    this.selectedTagId,
    this.sort = TaskSort.sortOrder,
    this.showCompleted = false,
  });

  List<TaskList> get activeLists =>
      lists.where((list) => !list.isArchived).toList();

  List<TaskList> get archivedLists =>
      lists.where((list) => list.isArchived).toList();

  /// Android 的简单任务列表继续使用未筛选的根任务。
  List<TaskItem> get rootTasks =>
      rootTasksFor(DateTime.now(), applyFilter: false);

  List<TaskItem> get filteredRootTasks => rootTasksFor(DateTime.now());

  List<TaskItem> get activeRootTasks =>
      filteredRootTasks.where((task) => !task.isDone).toList();

  List<TaskItem> get completedRootTasks =>
      filteredRootTasks.where((task) => task.isDone).toList();

  List<TaskItem> rootTasksFor(DateTime now, {bool applyFilter = true}) {
    final roots = tasks.where((task) {
      if (task.parentId != null || task.isDeleted || task.isCancelled) {
        return false;
      }
      if (!applyFilter) return true;
      switch (view) {
        case TaskView.inbox:
          return task.listId == null;
        case TaskView.myDay:
          return task.isInMyDayOn(now);
        case TaskView.list:
          return selectedListId != null && task.listId == selectedListId;
        case TaskView.tag:
          return selectedTagId != null && task.tagIds.contains(selectedTagId);
      }
    }).toList();
    return _sortTasks(roots, sort);
  }

  List<TaskItem> childrenOf(String parentId) => _sortTasks(
      tasks
          .where((task) =>
              task.parentId == parentId && !task.isDeleted && !task.isCancelled)
          .toList(),
      sort);

  TasksState copyWith({
    List<TaskItem>? tasks,
    List<TaskList>? lists,
    List<Tag>? tags,
    bool? loading,
    String? error,
    bool clearError = false,
    TaskView? view,
    Object? selectedListId = _notProvided,
    Object? selectedTagId = _notProvided,
    TaskSort? sort,
    bool? showCompleted,
  }) =>
      TasksState(
        tasks: tasks ?? this.tasks,
        lists: lists ?? this.lists,
        tags: tags ?? this.tags,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        view: view ?? this.view,
        selectedListId: identical(selectedListId, _notProvided)
            ? this.selectedListId
            : selectedListId as String?,
        selectedTagId: identical(selectedTagId, _notProvided)
            ? this.selectedTagId
            : selectedTagId as String?,
        sort: sort ?? this.sort,
        showCompleted: showCompleted ?? this.showCompleted,
      );
}

List<TaskItem> _sortTasks(List<TaskItem> tasks, TaskSort sort) {
  tasks.sort((a, b) {
    if (a.isDone != b.isDone) return a.isDone ? 1 : -1;
    switch (sort) {
      case TaskSort.sortOrder:
        final order = a.sortOrder.compareTo(b.sortOrder);
        if (order != 0) return order;
        final priority = b.priority.compareTo(a.priority);
        if (priority != 0) return priority;
        break;
      case TaskSort.priority:
        final priority = b.priority.compareTo(a.priority);
        if (priority != 0) return priority;
        final due = _compareNullableDates(a.dueAt, b.dueAt);
        if (due != 0) return due;
        break;
      case TaskSort.dueAt:
        final due = _compareNullableDates(a.dueAt, b.dueAt);
        if (due != 0) return due;
        final priority = b.priority.compareTo(a.priority);
        if (priority != 0) return priority;
        break;
    }
    final order = a.sortOrder.compareTo(b.sortOrder);
    if (order != 0) return order;
    return a.updatedAt.compareTo(b.updatedAt);
  });
  return tasks;
}

int _compareNullableDates(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

final tasksControllerProvider =
    NotifierProvider<TasksController, TasksState>(TasksController.new);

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
      final db = ref.read(localDbProvider);
      final tasks = await db.allTasks(userId);
      final lists = await db.allLists(userId);
      final tags = await db.allTags(userId);
      state = state.copyWith(
          tasks: tasks, lists: lists, tags: tags, loading: false);
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  void selectView(TaskView view, {String? listId, String? tagId}) {
    state = state.copyWith(
      view: view,
      selectedListId: listId,
      selectedTagId: tagId,
      showCompleted: false,
    );
  }

  void setSort(TaskSort sort) => state = state.copyWith(sort: sort);

  void setShowCompleted(bool show) =>
      state = state.copyWith(showCompleted: show);

  Future<bool> saveTask({
    String? id,
    required String title,
    String? notes,
    int priority = 0,
    DateTime? dueAt,
    DateTime? myDayDate,
    int? estimatedMinutes,
    String? parentId,
    String? status,
    String? listId,
    int sortOrder = 0,
    List<String> tagIds = const [],
  }) async {
    final userId = _userId;
    if (userId == null) return false;
    final payload = <String, dynamic>{
      'title': title,
      'notes': notes,
      'priority': priority,
      'dueAt': dueAt?.toUtc().toIso8601String(),
      'myDayDate': myDayDate?.toUtc().toIso8601String(),
      'estimatedMinutes': estimatedMinutes,
      if (parentId != null) 'parentId': parentId,
      if (status != null) 'status': status,
      'listId': listId,
      'sortOrder': sortOrder,
      'tagIds': tagIds,
    };
    try {
      final response = id == null
          ? await ref.read(apiClientProvider).dio.post('/tasks', data: payload)
          : await ref
              .read(apiClientProvider)
              .dio
              .patch('/tasks/$id', data: payload);
      final task = TaskItem.fromJson(response.data as Map<String, dynamic>);
      final db = ref.read(localDbProvider);
      await db.upsertTasks(userId, [task]);
      await ref.read(syncServiceProvider).syncTaskTags(userId);
      await reload();
      return true;
    } catch (e) {
      state = state.copyWith(error: ApiClient.errorMessage(e));
      return false;
    }
  }

  Future<bool> toggleDone(TaskItem task) async {
    final completing = !task.isDone;
    final succeeded = await _updateTask(
      task,
      status: completing ? 'DONE' : 'TODO',
    );
    if (succeeded && completing) {
      await ref
          .read(todayLogsControllerProvider.notifier)
          .recordTaskCompleted(task);
    }
    return succeeded;
  }

  Future<bool> restoreTask(TaskItem task) =>
      _updateTask(task, status: task.status);

  Future<bool> restoreTasks(List<TaskItem> tasks) async {
    var success = true;
    for (final task in tasks) {
      if (!await restoreTask(task)) success = false;
    }
    return success;
  }

  Future<bool> setMyDay(TaskItem task, bool enabled) {
    final now = DateTime.now();
    return _updateTask(
      task,
      myDayDate: enabled ? DateTime(now.year, now.month, now.day) : null,
      updateMyDay: true,
    );
  }

  Future<bool> toggleMyDay(TaskItem task) =>
      setMyDay(task, !task.isInMyDayOn(DateTime.now()));

  Future<List<TaskItem>> clearCompleted() async {
    final completed = List<TaskItem>.of(state.completedRootTasks);
    final cleared = <TaskItem>[];
    for (final task in completed) {
      // CANCELLED 在本地隐藏且可通过 PATCH 恢复，避免软删除无法撤销。
      if (await _updateTask(task, status: 'CANCELLED')) cleared.add(task);
    }
    return cleared;
  }

  Future<bool> _updateTask(
    TaskItem task, {
    String? status,
    DateTime? myDayDate,
    bool updateMyDay = false,
  }) =>
      saveTask(
        id: task.id,
        title: task.title,
        notes: task.notes,
        priority: task.priority,
        dueAt: task.dueAt,
        myDayDate: updateMyDay ? myDayDate : task.myDayDate,
        estimatedMinutes: task.estimatedMinutes,
        parentId: task.parentId,
        status: status,
        listId: task.listId,
        sortOrder: task.sortOrder,
        tagIds: task.tagIds,
      );

  Future<bool> createList(String name) async {
    final userId = _userId;
    if (userId == null || name.trim().isEmpty) return false;
    try {
      final response = await ref.read(apiClientProvider).dio.post(
        '/lists',
        data: {'name': name.trim(), 'sortOrder': state.lists.length},
      );
      final list = TaskList.fromJson(response.data as Map<String, dynamic>);
      await ref.read(localDbProvider).upsertLists(userId, [list]);
      await reload();
      selectView(TaskView.list, listId: list.id);
      return true;
    } catch (e) {
      state = state.copyWith(error: ApiClient.errorMessage(e));
      return false;
    }
  }

  Future<bool> createTag(String name) async {
    final userId = _userId;
    if (userId == null || name.trim().isEmpty) return false;
    try {
      final response = await ref
          .read(apiClientProvider)
          .dio
          .post('/tags', data: {'name': name.trim()});
      final tag = Tag.fromJson(response.data as Map<String, dynamic>);
      await ref.read(localDbProvider).upsertTags(userId, [tag]);
      await reload();
      selectView(TaskView.tag, tagId: tag.id);
      return true;
    } catch (e) {
      state = state.copyWith(error: ApiClient.errorMessage(e));
      return false;
    }
  }

  Future<bool> setListArchived(TaskList list, bool archived) async {
    final userId = _userId;
    if (userId == null) return false;
    try {
      final response = await ref.read(apiClientProvider).dio.patch(
        '/lists/${list.id}',
        data: {
          'archivedAt':
              archived ? DateTime.now().toUtc().toIso8601String() : null
        },
      );
      final updated = TaskList.fromJson(response.data as Map<String, dynamic>);
      await ref.read(localDbProvider).upsertLists(userId, [updated]);
      await reload();
      return true;
    } catch (e) {
      state = state.copyWith(error: ApiClient.errorMessage(e));
      return false;
    }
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
