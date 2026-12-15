import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/network/api_client.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/core/storage/local_db.dart';
import 'package:smart_calendar/core/storage/token_storage.dart';
import 'package:smart_calendar/features/auth/application/auth_controller.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';
import 'package:smart_calendar/features/tasks/presentation/tasks_page.dart';
import 'package:sqflite/sqflite.dart';

TaskItem buildTask(
  String id, {
  String? parentId,
  String status = 'TODO',
  int priority = 0,
  DateTime? dueAt,
  DateTime? myDayDate,
  String? listId,
  int sortOrder = 0,
  List<String> tagIds = const [],
  DateTime? updatedAt,
}) =>
    TaskItem(
      id: id,
      parentId: parentId,
      title: id,
      status: status,
      priority: priority,
      dueAt: dueAt,
      myDayDate: myDayDate,
      listId: listId,
      sortOrder: sortOrder,
      tagIds: tagIds,
      updatedAt: updatedAt ?? DateTime.utc(2026, 12, 14),
    );

List<String> taskIds(Iterable<TaskItem> tasks) =>
    tasks.map((task) => task.id).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TasksState 筛选与排序', () {
    final now = DateTime(2026, 12, 14, 12);

    test('我的一天只包含显式加入当地当天的根任务', () {
      final state = TasksState(
        view: TaskView.myDay,
        tasks: [
          buildTask('unscheduled'),
          buildTask('due-today', dueAt: DateTime(2026, 12, 14, 18)),
          buildTask('long-list', listId: 'long'),
          buildTask(
            'my-day',
            listId: 'long',
            myDayDate: DateTime(2026, 12, 14).toUtc(),
          ),
          buildTask(
            'tomorrow',
            myDayDate: DateTime(2026, 12, 15).toUtc(),
          ),
          buildTask(
            'child',
            parentId: 'my-day',
            myDayDate: DateTime(2026, 12, 14).toUtc(),
          ),
        ],
      );

      expect(taskIds(state.rootTasksFor(now)), ['my-day']);
    });

    test('收集箱、清单和标签筛选彼此独立', () {
      final tasks = [
        buildTask('inbox', tagIds: const ['focus']),
        buildTask('listed', listId: 'work', tagIds: const ['focus']),
        buildTask('other', listId: 'home'),
      ];
      expect(taskIds(TasksState(tasks: tasks).rootTasksFor(now)), ['inbox']);
      expect(
        taskIds(TasksState(
          tasks: tasks,
          view: TaskView.list,
          selectedListId: 'work',
        ).rootTasksFor(now)),
        ['listed'],
      );
      expect(
        taskIds(TasksState(
          tasks: tasks,
          view: TaskView.tag,
          selectedTagId: 'focus',
        ).rootTasksFor(now)),
        ['inbox', 'listed'],
      );
    });

    test('支持排序值、优先级、截止时间，已完成始终置后', () {
      final tasks = [
        buildTask('later', sortOrder: 2, priority: 3),
        buildTask('low', sortOrder: 1, priority: 1),
        buildTask('high', sortOrder: 1, priority: 3),
        buildTask(
          'done',
          status: 'DONE',
          sortOrder: -10,
          priority: 3,
        ),
      ];
      expect(
        taskIds(TasksState(tasks: tasks).rootTasksFor(now)),
        ['high', 'low', 'later', 'done'],
      );
      expect(
        taskIds(TasksState(tasks: tasks, sort: TaskSort.priority)
            .rootTasksFor(now)),
        ['high', 'later', 'low', 'done'],
      );

      final dated = [
        buildTask('none'),
        buildTask('late', dueAt: DateTime(2026, 12, 15), priority: 3),
        buildTask('early', dueAt: DateTime(2026, 12, 13)),
      ];
      expect(
        taskIds(
            TasksState(tasks: dated, sort: TaskSort.dueAt).rootTasksFor(now)),
        ['early', 'late', 'none'],
      );
    });
  });

  group('LocalDb v2', () {
    late LocalDb db;
    const userId = 'user-1';

    setUp(() async {
      db = LocalDb();
      await db.init(path: inMemoryDatabasePath);
    });

    tearDown(() => db.db.close());

    test('任务标签由 TaskTag 缓存聚合，tombstone 会移除关联', () async {
      final task = buildTask('task-1', tagIds: const ['stale-response-tag']);
      final link = TaskTag(
        id: 'link-1',
        taskId: task.id,
        tagId: 'focus',
        updatedAt: DateTime.utc(2026, 12, 14),
      );
      await db.upsertTasks(userId, [task]);
      await db.upsertTaskTags(userId, [link]);

      expect((await db.allTasks(userId)).single.tagIds, ['focus']);

      await db.upsertTaskTags(userId, [
        TaskTag(
          id: link.id,
          taskId: link.taskId,
          tagId: link.tagId,
          updatedAt: DateTime.utc(2026, 12, 14, 1),
          deletedAt: DateTime.utc(2026, 12, 14, 1),
        ),
      ]);
      expect((await db.allTasks(userId)).single.tagIds, isEmpty);
      expect(await db.db.getVersion(), 4);
    });

    test('清单标签 tombstone、用户清库和全部游标完整生效', () async {
      final list = TaskList(
        id: 'list-1',
        name: '工作',
        updatedAt: DateTime.utc(2026, 12, 14),
      );
      final tag = Tag(
        id: 'tag-1',
        name: '重点',
        updatedAt: DateTime.utc(2026, 12, 14),
      );
      await db.upsertLists(userId, [list]);
      await db.upsertTags(userId, [tag]);
      await db.upsertTasks(userId, [buildTask('task-1')]);
      await db.upsertTasks('user-2', [buildTask('task-2')]);
      for (final name in ['events', 'tasks', 'lists', 'tags', 'task_tags']) {
        await db.setMeta('${name}_cursor_$userId', 'cursor');
      }

      await db.upsertLists(userId, [
        TaskList(
          id: list.id,
          name: list.name,
          updatedAt: DateTime.utc(2026, 12, 14, 1),
          deletedAt: DateTime.utc(2026, 12, 14, 1),
        ),
      ]);
      await db.upsertTags(userId, [
        Tag(
          id: tag.id,
          name: tag.name,
          updatedAt: DateTime.utc(2026, 12, 14, 1),
          deletedAt: DateTime.utc(2026, 12, 14, 1),
        ),
      ]);
      expect(await db.allLists(userId), isEmpty);
      expect(await db.allTags(userId), isEmpty);

      await db.clearUser(userId);
      expect(await db.allTasks(userId), isEmpty);
      expect(taskIds(await db.allTasks('user-2')), ['task-2']);
      for (final name in ['events', 'tasks', 'lists', 'tags', 'task_tags']) {
        expect(await db.getMeta('${name}_cursor_$userId'), isNull);
      }
    });
  });

  group('TasksController 服务端写入', () {
    late LocalDb db;
    late _FakeServerAdapter server;
    late ProviderContainer container;

    setUp(() async {
      db = LocalDb();
      await db.init(path: inMemoryDatabasePath);
      final api = ApiClient(TokenStorage());
      api.dio.interceptors.clear();
      server = _FakeServerAdapter();
      api.dio.httpClientAdapter = server;
      container = ProviderContainer(overrides: [
        authControllerProvider.overrideWith(_FakeAuthController.new),
        localDbProvider.overrideWithValue(db),
        apiClientProvider.overrideWithValue(api),
      ]);
    });

    tearDown(() async {
      container.dispose();
      await db.db.close();
    });

    test('编辑显式发送 null 以清空 dueAt、listId 和 myDayDate', () async {
      final original = buildTask(
        'task-1',
        dueAt: DateTime.utc(2026, 12, 15),
        myDayDate: DateTime.utc(2026, 12, 13, 16),
        listId: 'list-1',
        tagIds: const ['tag-1'],
      );
      server.tasks[original.id] = original.toJson();
      await db.upsertTasks('user-1', [original]);

      final ok = await container
          .read(tasksControllerProvider.notifier)
          .saveTask(id: original.id, title: 'cleared');

      expect(ok, isTrue);
      final request =
          server.requests.where((request) => request.method == 'PATCH').single;
      expect(request.method, 'PATCH');
      expect(request.path, '/tasks/task-1');
      expect(request.data, containsPair('dueAt', null));
      expect(request.data, containsPair('listId', null));
      expect(request.data, containsPair('myDayDate', null));
      expect(request.data, containsPair('tagIds', isEmpty));
      expect(server.tasks[original.id], containsPair('dueAt', null));
      expect(server.tasks[original.id], containsPair('listId', null));
      expect(server.tasks[original.id], containsPair('myDayDate', null));
    });

    test('清除已完成及撤销都写服务端并恢复原 DONE 状态', () async {
      final original = buildTask('task-1', status: 'DONE');
      server.tasks[original.id] = original.toJson();
      await db.upsertTasks('user-1', [original]);
      await container.read(tasksControllerProvider.notifier).reload();

      final cleared = await container
          .read(tasksControllerProvider.notifier)
          .clearCompleted();
      expect(taskIds(cleared), ['task-1']);
      expect(server.tasks[original.id]?['status'], 'CANCELLED');
      expect(await db.allTasks('user-1'), isEmpty);

      final restored = await container
          .read(tasksControllerProvider.notifier)
          .restoreTasks(cleared);
      expect(restored, isTrue);
      final lastPatch =
          server.requests.lastWhere((request) => request.method == 'PATCH');
      expect(lastPatch.data['status'], 'DONE');
      expect(server.tasks[original.id]?['status'], 'DONE');
      expect((await db.allTasks('user-1')).single.status, 'DONE');
    });

    testWidgets('完成提示即使鼠标悬停也会自动关闭', (tester) async {
      final original = buildTask('task-1');
      final fake = _FakeTasksController(original);
      final uiContainer = ProviderContainer(overrides: [
        tasksControllerProvider.overrideWith(() => fake),
      ]);
      addTearDown(uiContainer.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: uiContainer,
        child: const MaterialApp(home: TasksPage()),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(find.text('已完成「task-1」'), findsOneWidget);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(find.text('撤销')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      expect(find.text('已完成「task-1」'), findsNothing);
      await mouse.removePointer();
    });

    testWidgets('撤销立即关闭完成提示并恢复任务', (tester) async {
      final original = buildTask('task-1');
      final fake = _FakeTasksController(original);
      final uiContainer = ProviderContainer(overrides: [
        tasksControllerProvider.overrideWith(() => fake),
      ]);
      addTearDown(uiContainer.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: uiContainer,
        child: const MaterialApp(home: TasksPage()),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();

      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();

      expect(find.text('已完成「task-1」'), findsNothing);
      expect(find.text('已撤销'), findsOneWidget);
      expect(fake.restored, isTrue);
      expect(fake.state.tasks.single.isDone, isFalse);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });
  });
}

class _FakeTasksController extends TasksController {
  _FakeTasksController(this.task);

  final TaskItem task;
  bool restored = false;

  @override
  TasksState build() => TasksState(tasks: [task]);

  @override
  Future<bool> toggleDone(TaskItem item) async {
    state = state.copyWith(tasks: [_withStatus(item, 'DONE')]);
    return true;
  }

  @override
  Future<bool> restoreTask(TaskItem item) async {
    restored = true;
    state = state.copyWith(tasks: [_withStatus(item, 'TODO')]);
    return true;
  }

  TaskItem _withStatus(TaskItem item, String status) =>
      TaskItem.fromJson({...item.toJson(), 'status': status});
}

class _FakeAuthController extends AuthController {
  @override
  AuthState build() => const AuthState(
        restoring: false,
        user: UserProfile(id: 'user-1', email: 'user@example.com'),
      );
}

class _RecordedRequest {
  final String method;
  final String path;
  final Map<String, dynamic> data;
  const _RecordedRequest(this.method, this.path, this.data);
}

class _FakeServerAdapter implements HttpClientAdapter {
  final Map<String, Map<String, dynamic>> tasks = {};
  final List<_RecordedRequest> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final data = options.data is Map
        ? Map<String, dynamic>.from(options.data as Map)
        : <String, dynamic>{};
    requests.add(_RecordedRequest(options.method, options.path, data));
    dynamic result;
    if (options.path == '/sync/task-tags') {
      result = {'items': [], 'hasMore': false, 'nextCursor': null};
    } else if (options.method == 'PATCH' &&
        options.path.startsWith('/tasks/')) {
      final id = options.path.substring('/tasks/'.length);
      final current = tasks[id]!;
      data.forEach((key, value) => current[key] = value);
      result = current;
    } else {
      throw StateError('未处理的请求 ${options.method} ${options.path}');
    }
    return ResponseBody.fromString(
      jsonEncode(result),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
