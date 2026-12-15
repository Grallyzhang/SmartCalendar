import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';

const _eventColorOptions = <String?>[
  null,
  '#4F46E5',
  '#059669',
  '#DC2626',
  '#D97706',
  '#7C3AED',
];
const _eventReminderOptions = <int, String>{
  0: '准时',
  5: '提前5分钟',
  10: '提前10分钟',
  30: '提前30分钟',
  60: '提前1小时',
  1440: '提前1天',
};

Future<void> showEventEditor(BuildContext context,
    [CalendarEvent? event]) async {
  if (Platform.isWindows) {
    final height = (MediaQuery.sizeOf(context).height - 64).clamp(480.0, 760.0);
    await showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 640,
          height: height,
          child: EventEditPage(event: event),
        ),
      ),
    );
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => EventEditPage(event: event)),
  );
}

Future<bool> showBatchEventEditor(
    BuildContext context, List<String> eventIds) async {
  if (Platform.isWindows) {
    final height = (MediaQuery.sizeOf(context).height - 64).clamp(420.0, 680.0);
    return await showDialog<bool>(
          context: context,
          builder: (_) => Dialog(
            insetPadding: const EdgeInsets.all(24),
            child: SizedBox(
              width: 520,
              height: height,
              child: BatchEventEditPage(eventIds: eventIds),
            ),
          ),
        ) ??
        false;
  }
  return await Navigator.of(context).push(
        MaterialPageRoute<bool>(
          builder: (_) => BatchEventEditPage(eventIds: eventIds),
        ),
      ) ??
      false;
}

class BatchEventEditPage extends ConsumerStatefulWidget {
  final List<String> eventIds;
  const BatchEventEditPage({super.key, required this.eventIds});

  @override
  ConsumerState<BatchEventEditPage> createState() => _BatchEventEditPageState();
}

class _BatchEventEditPageState extends ConsumerState<BatchEventEditPage> {
  final _locationController = TextEditingController();
  final Set<int> _reminders = {};
  bool _updateLocation = false;
  bool _updateColor = false;
  bool _updateReminders = false;
  String? _color;
  bool _saving = false;

  bool get _hasChanges => _updateLocation || _updateColor || _updateReminders;

  @override
  void dispose() {
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final location = _locationController.text.trim();
    final ok =
        await ref.read(calendarControllerProvider.notifier).batchUpdateEvents(
              ids: widget.eventIds,
              updateLocation: _updateLocation,
              location: location.isEmpty ? null : location,
              updateColor: _updateColor,
              color: _color,
              reminderMinutes:
                  _updateReminders ? (_reminders.toList()..sort()) : null,
            );
    if (mounted) {
      setState(() => _saving = false);
      if (ok) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('批量编辑 ${widget.eventIds.length} 项日程')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('开启需要修改的字段，其余字段保持不变。重复日程会修改整个系列。'),
          const SizedBox(height: 8),
          SwitchListTile(
            title: const Text('修改地点'),
            value: _updateLocation,
            onChanged: (value) => setState(() => _updateLocation = value),
          ),
          if (_updateLocation)
            TextField(
              controller: _locationController,
              decoration: const InputDecoration(
                labelText: '地点（留空清除）',
                border: OutlineInputBorder(),
              ),
            ),
          SwitchListTile(
            title: const Text('修改颜色'),
            value: _updateColor,
            onChanged: (value) => setState(() => _updateColor = value),
          ),
          if (_updateColor)
            Wrap(
              spacing: 8,
              children: _eventColorOptions.map((hex) {
                final color = hex == null
                    ? Theme.of(context).colorScheme.primary
                    : Color(0xFF000000 |
                        int.parse(hex.replaceFirst('#', ''), radix: 16));
                return ChoiceChip(
                  label: Text(hex == null ? '默认' : ' '),
                  selected: _color == hex,
                  selectedColor: color.withValues(alpha: 0.3),
                  avatar: CircleAvatar(backgroundColor: color, radius: 10),
                  onSelected: (_) => setState(() => _color = hex),
                );
              }).toList(),
            ),
          SwitchListTile(
            title: const Text('修改提醒'),
            value: _updateReminders,
            onChanged: (value) => setState(() => _updateReminders = value),
          ),
          if (_updateReminders) ...[
            Wrap(
              spacing: 8,
              children: _eventReminderOptions.entries.map((entry) {
                return FilterChip(
                  label: Text(entry.value),
                  selected: _reminders.contains(entry.key),
                  onSelected: (selected) => setState(() {
                    if (selected) {
                      _reminders.add(entry.key);
                    } else {
                      _reminders.remove(entry.key);
                    }
                  }),
                );
              }).toList(),
            ),
            const SizedBox(height: 4),
            Text(
              '不选择任何提醒将清除所选日程的原有提醒。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving || !_hasChanges ? null : _save,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _saving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('保存修改'),
            ),
          ),
        ],
      ),
    );
  }
}

class EventEditPage extends ConsumerStatefulWidget {
  final CalendarEvent? event;
  const EventEditPage({super.key, this.event});

  @override
  ConsumerState<EventEditPage> createState() => _EventEditPageState();
}

class _EventEditPageState extends ConsumerState<EventEditPage> {
  final _titleController = TextEditingController();
  final _locationController = TextEditingController();
  final _descriptionController = TextEditingController();
  late DateTime _startLocal;
  late DateTime _endLocal;
  bool _isAllDay = false;
  String? _color;
  final Set<int> _reminders = {};
  String _recurrence = 'none';
  bool _saving = false;

  bool get _isEdit => widget.event != null;

  @override
  void initState() {
    super.initState();
    final event = widget.event;
    final now = DateTime.now();
    final defaultStart = DateTime(now.year, now.month, now.day, now.hour + 1);
    _startLocal = event?.localStart ?? defaultStart;
    _endLocal = event?.localEnd ?? defaultStart.add(const Duration(hours: 1));
    if (event != null) {
      _titleController.text = event.title;
      _locationController.text = event.location ?? '';
      _descriptionController.text = event.description ?? '';
      _isAllDay = event.isAllDay;
      _color = event.color;
      _reminders.addAll(event.reminderMinutes);
      final rule = event.recurrenceRule;
      if (rule == 'FREQ=DAILY') {
        _recurrence = 'daily';
      } else if (rule == 'FREQ=WEEKLY;BYDAY=MO,WE,FR') {
        _recurrence = 'mwf';
      } else if (rule != null) {
        _recurrence = 'weekly';
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _locationController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime({required bool isStart}) async {
    final initial = isStart ? _startLocal : _endLocal;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (date == null || !mounted) return;
    if (_isAllDay) {
      _setDateTime(isStart, DateTime(date.year, date.month, date.day));
      return;
    }
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    _setDateTime(isStart,
        DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  void _setDateTime(bool isStart, DateTime value) {
    setState(() {
      if (isStart) {
        _startLocal = value;
        if (!_endLocal.isAfter(_startLocal)) {
          _endLocal = _isAllDay
              ? _startLocal.add(const Duration(days: 1))
              : _startLocal.add(const Duration(hours: 1));
        }
      } else {
        _endLocal = value;
      }
    });
  }

  Future<void> _save() async {
    if (_titleController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请输入日程标题')));
      return;
    }
    DateTime start = _startLocal;
    DateTime end = _endLocal;
    if (_isAllDay) {
      start = DateTime(start.year, start.month, start.day);
      end = DateTime(end.year, end.month, end.day);
      if (!end.isAfter(start)) end = start.add(const Duration(days: 1));
    } else if (!end.isAfter(start)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('结束时间必须晚于开始时间')));
      return;
    }
    setState(() => _saving = true);
    final ok = await ref.read(calendarControllerProvider.notifier).saveEvent(
          id: widget.event?.id,
          title: _titleController.text.trim(),
          description: _descriptionController.text.trim().isEmpty
              ? null
              : _descriptionController.text.trim(),
          location: _locationController.text.trim().isEmpty
              ? null
              : _locationController.text.trim(),
          startLocal: start,
          endLocal: end,
          isAllDay: _isAllDay,
          color: _color,
          reminderMinutes: _reminders.toList()..sort(),
          recurrenceRule: _recurrenceRule(),
        );
    if (mounted) {
      setState(() => _saving = false);
      if (ok) Navigator.of(context).pop();
    }
  }

  String? _recurrenceRule() {
    const weekdays = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
    return switch (_recurrence) {
      'daily' => 'FREQ=DAILY',
      'weekly' => 'FREQ=WEEKLY;BYDAY=${weekdays[_startLocal.weekday - 1]}',
      'mwf' => 'FREQ=WEEKLY;BYDAY=MO,WE,FR',
      _ => null,
    };
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除日程'),
        content: Text('确定删除「${widget.event!.title}」吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      final ok = await ref
          .read(calendarControllerProvider.notifier)
          .deleteEvent(widget.event!.id);
      if (ok && mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateTimeFormat = DateFormat('yyyy-MM-dd HH:mm');
    final dateFormat = DateFormat('yyyy-MM-dd');
    String fmt(DateTime dt) =>
        _isAllDay ? dateFormat.format(dt) : dateTimeFormat.format(dt);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? '编辑日程' : '新建日程'),
        actions: [
          if (_isEdit)
            IconButton(
                icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
                labelText: '标题', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            title: const Text('全天'),
            value: _isAllDay,
            onChanged: (v) => setState(() => _isAllDay = v),
          ),
          ListTile(
            leading: const Icon(Icons.play_arrow_outlined),
            title: const Text('开始'),
            subtitle: Text(fmt(_startLocal)),
            onTap: () => _pickDateTime(isStart: true),
          ),
          ListTile(
            leading: const Icon(Icons.stop_outlined),
            title: Text(_isAllDay ? '结束（不含当天）' : '结束'),
            subtitle: Text(fmt(_endLocal)),
            onTap: () => _pickDateTime(isStart: false),
          ),
          ListTile(
            leading: const Icon(Icons.repeat),
            title: const Text('重复'),
            subtitle: _isEdit && widget.event?.recurrenceRule != null
                ? const Text('修改会应用于整个重复系列')
                : null,
            trailing: DropdownButton<String>(
              value: _recurrence,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: 'none', child: Text('不重复')),
                DropdownMenuItem(value: 'daily', child: Text('每天')),
                DropdownMenuItem(value: 'weekly', child: Text('每周（按开始日）')),
                DropdownMenuItem(value: 'mwf', child: Text('每周一、三、五')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _recurrence = value);
              },
            ),
          ),
          const Divider(),
          TextField(
            controller: _locationController,
            decoration: const InputDecoration(
                labelText: '地点（可选）', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _descriptionController,
            maxLines: 3,
            decoration: const InputDecoration(
                labelText: '备注（可选）', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          Text('提醒', style: Theme.of(context).textTheme.titleSmall),
          Wrap(
            spacing: 8,
            children: _eventReminderOptions.entries.map((entry) {
              return FilterChip(
                label: Text(entry.value),
                selected: _reminders.contains(entry.key),
                onSelected: (selected) => setState(() {
                  if (selected) {
                    _reminders.add(entry.key);
                  } else {
                    _reminders.remove(entry.key);
                  }
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          Text('颜色', style: Theme.of(context).textTheme.titleSmall),
          Wrap(
            spacing: 8,
            children: _eventColorOptions.map((hex) {
              final color = hex == null
                  ? Theme.of(context).colorScheme.primary
                  : Color(0xFF000000 |
                      int.parse(hex.replaceFirst('#', ''), radix: 16));
              return ChoiceChip(
                label: Text(hex == null ? '默认' : ' '),
                selected: _color == hex,
                selectedColor: color.withValues(alpha: 0.3),
                avatar: CircleAvatar(backgroundColor: color, radius: 10),
                onSelected: (_) => setState(() => _color = hex),
              );
            }).toList(),
          ),
          const SizedBox(height: 32),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _saving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('保存'),
            ),
          ),
        ],
      ),
    );
  }
}
