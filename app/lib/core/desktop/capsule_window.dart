import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'capsule_ipc.dart';

Future<void> runCapsuleWindow(int port) async {
  await windowManager.ensureInitialized();
  await windowManager.waitUntilReadyToShow(
    const WindowOptions(
      size: Size(38, 176),
      minimumSize: Size(38, 176),
      maximumSize: Size(380, 560),
      skipTaskbar: true,
      titleBarStyle: TitleBarStyle.hidden,
      alwaysOnTop: true,
      backgroundColor: Colors.transparent,
      center: false,
    ),
    () async {},
  );
  await windowManager.setAsFrameless();
  await windowManager.setHasShadow(false);
  runApp(CapsuleWindowApp(port: port));
}

class CapsuleWindowApp extends StatelessWidget {
  final int port;
  const CapsuleWindowApp({super.key, required this.port});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff7c8cff),
          brightness: Brightness.dark,
        ),
      ),
      home: CapsuleView(port: port),
    );
  }
}

class CapsuleView extends StatefulWidget {
  final int port;
  const CapsuleView({super.key, required this.port});

  @override
  State<CapsuleView> createState() => _CapsuleViewState();
}

class _CapsuleViewState extends State<CapsuleView> {
  static const _collapsedSize = Size(38, 176);
  static const _expandedSize = Size(360, 500);
  final _quickAddController = TextEditingController();
  CapsuleIpcPeer? _peer;
  Map<String, dynamic> _snapshot = const {};
  bool _expanded = false;
  bool _pinned = false;
  bool _locked = false;
  bool _dragging = false;
  bool _adding = false;
  double _opacity = 0.96;
  String _colorPreset = 'traffic';
  Rect? _collapsedBounds;
  late final Future<void> _positionRestored;
  int _resizeRevision = 0;

  @override
  void initState() {
    super.initState();
    _positionRestored = _restorePosition();
    unawaited(_connect());
  }

  Future<void> _connect() async {
    final peer = await CapsuleIpcPeer.connect(widget.port);
    peer.onMethod = _handleMethod;
    peer.onClosed = () {
      _peer = null;
      unawaited(windowManager.close());
    };
    peer.listen();
    _peer = peer;
  }

  Future<dynamic> _handleMethod(String method, dynamic arguments) async {
    if (method == 'show') {
      await _positionRestored;
      if (!mounted) return false;
      await _ensureVisible();
      await windowManager.show();
      return true;
    }
    if (method == 'hide') {
      await windowManager.hide();
      return true;
    }
    if (method == 'window_close') {
      await windowManager.close();
      return true;
    }
    await _positionRestored;
    if (!mounted) return false;
    if (method == 'update') {
      final payload = (arguments as Map).cast<String, dynamic>();
      final settings = (payload['settings'] as Map).cast<String, dynamic>();
      final pinned = settings['pinned'] as bool? ?? false;
      final shouldExpand = pinned && !_pinned;
      setState(() {
        _snapshot = (payload['snapshot'] as Map).cast<String, dynamic>();
        _pinned = pinned;
        _locked = settings['locked'] as bool? ?? false;
        _opacity = (settings['opacity'] as num?)?.toDouble() ?? 0.96;
        _colorPreset = settings['color'] as String? ?? 'traffic';
      });
      if (shouldExpand) {
        await _setExpanded(true);
      } else {
        await _ensureVisible();
      }
      return true;
    }
    if (method == 'toggleExpanded') {
      await _setExpanded(!_expanded);
      return true;
    }
    return null;
  }

  Future<T?> _invoke<T>(String method, [dynamic arguments]) async {
    final peer = _peer;
    if (peer == null) throw StateError('Capsule IPC is not connected');
    return await peer.invoke(method, arguments) as T?;
  }

  @override
  void dispose() {
    _quickAddController.dispose();
    final peer = _peer;
    if (peer != null) unawaited(peer.close());
    super.dispose();
  }

  Future<void> _restorePosition() async {
    final displays = await screenRetriever.getAllDisplays();
    final primary = await screenRetriever.getPrimaryDisplay();
    final available = displays.isEmpty ? [primary] : displays;
    final primaryDisplay = available.firstWhere((item) => item.id == primary.id,
        orElse: () => available.first);
    final preferences = await SharedPreferences.getInstance();
    final lastDisplay = preferences.getString('capsule_last_display');
    final display = available.firstWhere((item) => item.id == lastDisplay,
        orElse: () => primaryDisplay);
    final saved = preferences.getString('capsule_position_${display.id}');
    Offset? position;
    if (saved != null) {
      final values = (jsonDecode(saved) as List).cast<num>();
      position = Offset(values[0].toDouble(), values[1].toDouble());
    }
    final area = _workArea(display);
    position ??= Offset(area.right - _collapsedSize.width,
        area.top + (area.height - _collapsedSize.height) / 2);
    final fitted = _fit(position, _collapsedSize, display);
    _collapsedBounds = fitted;
    await windowManager.setBounds(fitted);
    await _rememberPosition(display, fitted.topLeft);
  }

  Future<void> _savePosition() async {
    final bounds = await windowManager.getBounds();
    final cursor = await screenRetriever.getCursorScreenPoint();
    final displays = await screenRetriever.getAllDisplays();
    if (displays.isEmpty) return;
    final display = _displayAt(displays, cursor);
    final area = _workArea(display);
    final snapLeft = cursor.dx < area.center.dx;
    final size = _expanded ? _expandedSize : _collapsedSize;
    final x = snapLeft ? area.left : area.right - size.width;
    final fitted = _fit(Offset(x, bounds.top), size, display);
    final collapsedX = snapLeft ? area.left : area.right - _collapsedSize.width;
    _collapsedBounds =
        _fit(Offset(collapsedX, bounds.top), _collapsedSize, display);
    await windowManager.setBounds(fitted);
    await _rememberPosition(display, _collapsedBounds!.topLeft);
  }

  Future<void> _ensureVisible() async {
    if (_dragging) return;
    final bounds = await windowManager.getBounds();
    final displays = await screenRetriever.getAllDisplays();
    if (displays.isEmpty) return;
    final display = _displayAt(displays, bounds.center);
    final fitted = _fit(
        bounds.topLeft, _expanded ? _expandedSize : _collapsedSize, display);
    if (fitted != bounds) await windowManager.setBounds(fitted);
    if (_expanded) {
      final previous = _collapsedBounds;
      if (previous != null) {
        _collapsedBounds = _fit(previous.topLeft, _collapsedSize, display);
      }
    } else {
      _collapsedBounds = fitted;
      await _rememberPosition(display, fitted.topLeft);
    }
  }

  Future<void> _rememberPosition(dynamic display, Offset position) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('capsule_position_${display.id}',
        jsonEncode([position.dx, position.dy]));
    await preferences.setString('capsule_last_display', '${display.id}');
  }

  Rect _workArea(dynamic display) {
    final origin = display.visiblePosition ?? Offset.zero;
    final size = display.visibleSize ?? display.size;
    return Rect.fromLTWH(origin.dx, origin.dy, size.width, size.height);
  }

  dynamic _displayAt(List<dynamic> displays, Offset point) {
    dynamic nearest = displays.first;
    var nearestDistance = double.infinity;
    for (final display in displays) {
      final area = _workArea(display);
      if (area.contains(point)) return display;
      final dx = point.dx < area.left
          ? area.left - point.dx
          : point.dx > area.right
              ? point.dx - area.right
              : 0.0;
      final dy = point.dy < area.top
          ? area.top - point.dy
          : point.dy > area.bottom
              ? point.dy - area.bottom
              : 0.0;
      final distance = dx * dx + dy * dy;
      if (distance < nearestDistance) {
        nearest = display;
        nearestDistance = distance;
      }
    }
    return nearest;
  }

  Rect _fit(Offset position, Size windowSize, dynamic display) {
    final area = _workArea(display);
    final width = windowSize.width.clamp(0.0, area.width).toDouble();
    final height = windowSize.height.clamp(0.0, area.height).toDouble();
    final x = position.dx.clamp(area.left, area.right - width).toDouble();
    final y = position.dy.clamp(area.top, area.bottom - height).toDouble();
    return Rect.fromLTWH(x, y, width, height);
  }

  Future<void> _setExpanded(bool expanded) async {
    if (_expanded == expanded || !mounted) return;
    final revision = ++_resizeRevision;
    setState(() => _expanded = expanded);
    final currentBounds = await windowManager.getBounds();
    if (!mounted || revision != _resizeRevision) return;

    final previous = _collapsedBounds ?? currentBounds;
    final displays = await screenRetriever.getAllDisplays();
    if (!mounted || revision != _resizeRevision) return;
    var targetBounds = Rect.fromLTWH(previous.left, previous.top,
        _collapsedSize.width, _collapsedSize.height);
    if (expanded) {
      _collapsedBounds = currentBounds;
      targetBounds = Rect.fromLTWH(currentBounds.left, currentBounds.top,
          _expandedSize.width, _expandedSize.height);
    }
    if (displays.isNotEmpty) {
      final display = _displayAt(
          displays, expanded ? currentBounds.center : previous.center);
      targetBounds = _fit(targetBounds.topLeft,
          expanded ? _expandedSize : _collapsedSize, display);
    }

    await windowManager.setBounds(targetBounds);
    if (!expanded) _collapsedBounds = targetBounds;
    try {
      await _invoke('expanded', expanded);
    } catch (_) {
      // 主窗口可能在胶囊首次展开时仍在注册通道。
    }
  }

  void _onEnter() {
    if (_expanded || _dragging) return;
    unawaited(_setExpanded(true));
  }

  void _onExit() {
    if (_pinned || !_expanded || _dragging) return;
    unawaited(_setExpanded(false));
  }

  void _startDragging() {
    if (_locked || _dragging) return;
    _dragging = true;
    windowManager.startDragging();
  }

  Future<void> _endDragging() async {
    if (!_dragging) return;
    _dragging = false;
    await _savePosition();
    if (!mounted || _pinned || !_expanded) return;
    final cursor = await screenRetriever.getCursorScreenPoint();
    final bounds = await windowManager.getBounds();
    if (!bounds.contains(cursor)) await _setExpanded(false);
  }

  Future<void> _quickAdd() async {
    final title = _quickAddController.text.trim();
    if (title.isEmpty || _adding) return;
    setState(() => _adding = true);
    final added = await _invoke<bool>('quickAdd', title) ?? false;
    if (!mounted) return;
    setState(() => _adding = false);
    if (added) _quickAddController.clear();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _onEnter(),
      onExit: (_) => _onExit(),
      child: Opacity(
        opacity: _opacity,
        child: Material(
          color: const Color(0xf51d2029),
          elevation: 0,
          shadowColor: Colors.transparent,
          borderRadius: BorderRadius.circular(_expanded ? 22 : 19),
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth >= 280
                ? _buildExpanded()
                : _buildCollapsed(),
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsed() {
    final current = _snapshot['current'] as Map?;
    final next = _snapshot['next'] as Map?;
    final progress =
        (current?['progress'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.0;
    final remaining = (current?['remainingMinutes'] as num?)?.toInt();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: _locked ? null : (_) => _startDragging(),
      onPanEnd: _locked ? null : (_) => _endDragging(),
      onDoubleTap: () => _setExpanded(true),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 14),
        child: Column(
          children: [
            Icon(
                current != null
                    ? Icons.play_circle_fill
                    : Icons.self_improvement_outlined,
                size: 20,
                color: _progressColor(progress)),
            const SizedBox(height: 12),
            Expanded(
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Container(
                    width: 7,
                    decoration: BoxDecoration(
                        color: Colors.white12,
                        borderRadius: BorderRadius.circular(6)),
                  ),
                  FractionallySizedBox(
                    heightFactor: current == null ? 0 : progress,
                    child: Container(
                      width: 7,
                      decoration: BoxDecoration(
                          color: _progressColor(progress),
                          borderRadius: BorderRadius.circular(6)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              current != null
                  ? '${remaining ?? 0}m'
                  : next != null
                      ? '待办'
                      : '空闲',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            Text('${(progress * 100).round()}%',
                style: const TextStyle(fontSize: 10, color: Colors.white60)),
          ],
        ),
      ),
    );
  }

  Widget _buildExpanded() {
    final current = _snapshot['current'] as Map?;
    final next = _snapshot['next'] as Map?;
    final tasks = (_snapshot['tasks'] as List? ?? const []).cast<Map>();
    final progress =
        (current?['progress'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.0;
    final currentTaskId = current?['taskId'] as String?;
    final currentTaskDone = current?['taskDone'] as bool? ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: _locked ? null : (_) => _startDragging(),
          onPanEnd: _locked ? null : (_) => _endDragging(),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                const SizedBox(width: 16),
                const Text('今天',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const Spacer(),
                IconButton(
                  tooltip: _locked ? '解锁位置' : '锁定位置',
                  icon: Icon(_locked ? Icons.lock : Icons.lock_open, size: 18),
                  onPressed: () => _invoke('setLocked', !_locked),
                ),
                IconButton(
                  tooltip: _pinned ? '取消固定' : '固定展开',
                  icon: Icon(_pinned ? Icons.push_pin : Icons.push_pin_outlined,
                      size: 18),
                  onPressed: () => _invoke('setPinned', !_pinned),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _progressColor(progress).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(current != null ? '进行中' : '当前空闲',
                            style: TextStyle(
                                color: _progressColor(progress), fontSize: 12)),
                        const Spacer(),
                        if (currentTaskId != null)
                          IconButton(
                            tooltip: currentTaskDone ? '已完成' : '完成关联任务',
                            visualDensity: VisualDensity.compact,
                            onPressed: currentTaskDone
                                ? null
                                : () => _invoke('toggleTask', currentTaskId),
                            icon: Icon(
                              currentTaskDone
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                              size: 20,
                              color: _progressColor(progress),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(current?['title'] as String? ?? '现在没有进行中的日程',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    if (current != null) ...[
                      const SizedBox(height: 12),
                      LinearProgressIndicator(value: progress, minHeight: 6),
                      const SizedBox(height: 8),
                      Text(
                          '剩余 ${current['remainingMinutes']} 分钟 · ${(progress * 100).round()}%'),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (next != null) ...[
                const Text('接下来',
                    style: TextStyle(color: Colors.white60, fontSize: 12)),
                const SizedBox(height: 6),
                Text(next['title'] as String,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(_formatTime(next['startAt'] as String),
                    style:
                        const TextStyle(color: Colors.white60, fontSize: 12)),
                const SizedBox(height: 16),
              ],
              const Text('今日未完成',
                  style: TextStyle(color: Colors.white60, fontSize: 12)),
              const SizedBox(height: 4),
              if (tasks.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('今天的事项都处理完了'),
                )
              else
                ...tasks.map((task) => InkWell(
                      onTap: () => _invoke('toggleTask', task['id']),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(children: [
                          const Icon(Icons.radio_button_unchecked, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text(task['title'] as String,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis)),
                        ]),
                      ),
                    )),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _quickAddController,
                enabled: !_adding,
                onSubmitted: (_) => _quickAdd(),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '快速添加任务',
                  suffixIcon: IconButton(
                      onPressed: _quickAdd,
                      icon: const Icon(Icons.arrow_forward, size: 18)),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => _invoke('openApp'),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('打开完整应用'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Color _progressColor(double progress) {
    if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(_colorPreset)) {
      return Color(
          0xff000000 | int.parse(_colorPreset.substring(1), radix: 16));
    }
    if (_colorPreset == 'single') return const Color(0xff8b9dff);
    if (_colorPreset == 'blue') {
      return progress < 0.55
          ? Color.lerp(const Color(0xff54a8ff), const Color(0xffa778ff),
              progress / 0.55)!
          : Color.lerp(const Color(0xffa778ff), const Color(0xffff6577),
              (progress - 0.55) / 0.45)!;
    }
    return progress < 0.55
        ? Color.lerp(
            const Color(0xff54d89a), const Color(0xffffc857), progress / 0.55)!
        : Color.lerp(const Color(0xffffc857), const Color(0xffff6577),
            (progress - 0.55) / 0.45)!;
  }

  String _formatTime(String value) {
    final time = DateTime.parse(value);
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }
}
