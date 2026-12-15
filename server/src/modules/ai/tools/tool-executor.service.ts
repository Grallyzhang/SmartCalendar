import { BadRequestException, Injectable } from '@nestjs/common';
import { TaskStatus, User } from '@prisma/client';
import { DateTime } from 'luxon';
import { PrismaService } from '../../../prisma/prisma.service';
import { localToUtc, utcToLocalWallClock } from '../../../utils/time';
import { EventsService } from '../../events/events.service';
import { UpdateEventDto } from '../../events/dto/update-event.dto';
import { CreateTaskDto } from '../../tasks/dto/create-task.dto';
import { UpdateTaskDto } from '../../tasks/dto/update-task.dto';
import { TasksService } from '../../tasks/tasks.service';
import { SchedulingService } from '../scheduling/scheduling.service';

const WRITE_TOOLS = new Set([
  'create_event',
  'update_event',
  'delete_event',
  'create_task',
  'update_task',
  'plan_day',
  'break_down_task',
]);

/**
 * 执行模型发起的工具调用。所有操作强制绑定当前用户。
 * 返回给模型的时间一律转回用户本地墙钟格式。
 */
@Injectable()
export class ToolExecutorService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly events: EventsService,
    private readonly tasks: TasksService,
    private readonly scheduling: SchedulingService,
  ) {}

  async execute(user: User, name: string, argsJson: string, preview = false): Promise<string> {
    let args: any;
    try {
      args = JSON.parse(argsJson || '{}');
    } catch {
      throw new BadRequestException('工具参数不是有效 JSON');
    }
    if (preview && WRITE_TOOLS.has(name)) {
      return JSON.stringify({
        requiresConfirmation: true,
        preview: { action: name, arguments: args },
      });
    }
    switch (name) {
      case 'create_event':
        return this.createEvent(user, args);
      case 'update_event':
        return this.updateEvent(user, args);
      case 'delete_event':
        return this.deleteEvent(user, args);
      case 'create_task':
        return this.createTask(user, args);
      case 'update_task':
        return this.updateTask(user, args);
      case 'list_events':
        return this.listEvents(user, args);
      case 'list_tasks':
        return this.listTasks(user, args);
      case 'find_free_slots':
        return this.findFreeSlots(user, args);
      case 'plan_day':
        return this.planDay(user, args);
      case 'break_down_task':
        return this.breakDownTask(user, args);
      default:
        throw new BadRequestException(`未知工具: ${name}`);
    }
  }

  private async createEvent(user: User, args: any): Promise<string> {
    const tz = user.timezone;
    let startAt: Date;
    let endAt: Date;
    const isAllDay = args.is_all_day === true;

    if (isAllDay) {
      const dateStr = args.date ?? args.start_local?.slice(0, 10);
      if (!dateStr) throw new BadRequestException('全天日程需要 date');
      const start = DateTime.fromISO(dateStr, { zone: tz }).startOf('day');
      if (!start.isValid) throw new BadRequestException('无效日期');
      startAt = start.toJSDate();
      endAt = start.plus({ days: 1 }).toJSDate();
    } else {
      if (!args.start_local) throw new BadRequestException('缺少 start_local');
      startAt = localToUtc(args.start_local, tz);
      endAt = args.end_local ? localToUtc(args.end_local, tz) : new Date(startAt.getTime() + 3600_000);
    }

    const { event, conflicts } = await this.events.create(
      user.id,
      tz,
      {
        title: String(args.title ?? '').slice(0, 200),
        startAt: startAt.toISOString(),
        endAt: endAt.toISOString(),
        isAllDay,
        location: args.location,
        description: args.description,
        reminderMinutes: Array.isArray(args.reminder_minutes) ? args.reminder_minutes : undefined,
        taskId: args.task_id,
      },
      'AI',
    );
    return JSON.stringify({
      event: this.serializeEvent(event, tz),
      conflicts: conflicts.map((c) => ({ id: c.id, title: c.title })),
    });
  }

  private async updateEvent(user: User, args: any): Promise<string> {
    const dto: UpdateEventDto = {
      title: args.title === undefined ? undefined : String(args.title).slice(0, 200),
      startAt: args.start_local === undefined ? undefined : localToUtc(args.start_local, user.timezone).toISOString(),
      endAt: args.end_local === undefined ? undefined : localToUtc(args.end_local, user.timezone).toISOString(),
      location: args.location,
      description: args.description,
      reminderMinutes: Array.isArray(args.reminder_minutes) ? args.reminder_minutes : undefined,
      taskId: args.task_id,
    };
    const { event, conflicts } = await this.events.update(user.id, args.event_id, dto);
    return JSON.stringify({
      event: this.serializeEvent(event, user.timezone),
      conflicts: conflicts.map((c) => ({ id: c.id, title: c.title })),
    });
  }

  private async deleteEvent(user: User, args: any): Promise<string> {
    await this.events.remove(user.id, args.event_id);
    return JSON.stringify({ success: true, deletedEventId: args.event_id });
  }

  private async createTask(user: User, args: any): Promise<string> {
    const dto: CreateTaskDto = {
      title: String(args.title ?? '').slice(0, 200),
      notes: args.notes,
      priority: args.priority,
      dueAt: args.due_local === undefined ? undefined : localToUtc(args.due_local, user.timezone).toISOString(),
      estimatedMinutes: args.estimated_minutes,
      parentId: args.parent_id,
      listId: args.list_id,
      myDayDate: args.my_day_date,
    };
    const task = await this.tasks.create(user.id, dto, 'AI');
    return JSON.stringify({ task: this.serializeTask(task, user.timezone) });
  }

  private async updateTask(user: User, args: any): Promise<string> {
    const dto: UpdateTaskDto = {
      title: args.title === undefined ? undefined : String(args.title).slice(0, 200),
      notes: args.notes,
      status: args.status,
      priority: args.priority,
      dueAt: args.due_local === undefined ? undefined : localToUtc(args.due_local, user.timezone).toISOString(),
      estimatedMinutes: args.estimated_minutes,
      parentId: args.parent_id,
      listId: args.list_id,
      myDayDate: args.my_day_date,
    };
    const task = await this.tasks.update(user.id, args.task_id, dto);
    return JSON.stringify({ task: this.serializeTask(task, user.timezone) });
  }

  private async listEvents(user: User, args: any): Promise<string> {
    const tz = user.timezone;
    const start = localToUtc(args.start_local, tz);
    const end = localToUtc(args.end_local, tz);
    let events = await this.events.findRange(user.id, start, end);
    if (args.keyword) {
      const kw = String(args.keyword).toLowerCase();
      events = events.filter((e) => e.title.toLowerCase().includes(kw));
    }
    return JSON.stringify({
      count: events.length,
      events: events.slice(0, 50).map((e) => this.serializeEvent(e, tz)),
    });
  }

  private async listTasks(user: User, args: any): Promise<string> {
    let tasks = await this.tasks.list(
      user.id,
      args.status && ['TODO', 'IN_PROGRESS', 'DONE', 'CANCELLED'].includes(args.status)
        ? (args.status as TaskStatus)
        : undefined,
    );
    if (args.keyword) {
      const kw = String(args.keyword).toLowerCase();
      tasks = tasks.filter((t) => t.title.toLowerCase().includes(kw));
    }
    return JSON.stringify({
      count: tasks.length,
      tasks: tasks.slice(0, 50).map((t) => this.serializeTask(t, user.timezone)),
    });
  }

  private async findFreeSlots(user: User, args: any): Promise<string> {
    const slots = await this.scheduling.findFreeSlots({
      user,
      startDate: args.start_date,
      endDate: args.end_date,
      durationMinutes: args.duration_minutes,
    });
    return JSON.stringify({
      slots: slots.map((s) => ({
        start: utcToLocalWallClock(s.startUtc, user.timezone),
        end: utcToLocalWallClock(s.endUtc, user.timezone),
      })),
    });
  }

  private async planDay(user: User, args: any): Promise<string> {
    const result = await this.scheduling.scheduleTasks({
      user,
      taskIds: args.task_ids,
      startDate: args.date,
      endDate: args.date,
    });
    return this.serializeScheduleResult(result, user.timezone);
  }

  private async breakDownTask(user: User, args: any): Promise<string> {
    const parent = await this.tasks.findOne(user.id, args.task_id);
    if (parent.parentId) throw new BadRequestException('只能拆解根任务');
    if (!Array.isArray(args.subtasks) || args.subtasks.length === 0) {
      throw new BadRequestException('subtasks 不能为空');
    }
    if (args.subtasks.length > 20) throw new BadRequestException('一次最多拆解 20 个子任务');

    const created = await this.prisma.$transaction(
      args.subtasks.map((sub: any) =>
        this.prisma.task.create({
          data: {
            userId: user.id,
            parentId: parent.id,
            title: String(sub.title ?? '').slice(0, 200),
            estimatedMinutes: sub.estimated_minutes,
            priority: sub.priority ?? 0,
            source: 'AI',
          },
        }),
      ),
    );

    let scheduleResult: string | null = null;
    if (args.auto_schedule) {
      const today = DateTime.now().setZone(user.timezone);
      const startDate = args.schedule_start_date ?? today.toFormat('yyyy-MM-dd');
      const endDate = args.schedule_end_date ?? today.plus({ days: 7 }).toFormat('yyyy-MM-dd');
      const result = await this.scheduling.scheduleTasks({
        user,
        taskIds: created.map((t) => t.id),
        startDate,
        endDate,
      });
      scheduleResult = this.serializeScheduleResult(result, user.timezone);
    }

    return JSON.stringify({
      parent: { id: parent.id, title: parent.title },
      subtasks: created.map((t) => ({ id: t.id, title: t.title })),
      schedule: scheduleResult ? JSON.parse(scheduleResult) : null,
    });
  }

  private serializeScheduleResult(
    result: { scheduled: any[]; unscheduled: any[] },
    tz: string,
  ): string {
    return JSON.stringify({
      scheduled: result.scheduled.map((s) => ({
        taskId: s.task.id,
        title: s.task.title,
        eventId: s.eventId,
        start: utcToLocalWallClock(s.startUtc, tz),
        end: utcToLocalWallClock(s.endUtc, tz),
      })),
      unscheduled: result.unscheduled.map((u) => ({
        taskId: u.task.id,
        title: u.task.title,
        reason: u.reason,
      })),
    });
  }

  private serializeTask(t: any, tz: string) {
    return {
      id: t.id,
      title: t.title,
      status: t.status,
      priority: t.priority,
      parentId: t.parentId,
      dueAt: t.dueAt ? utcToLocalWallClock(t.dueAt, tz) : null,
      estimatedMinutes: t.estimatedMinutes,
    };
  }

  private serializeEvent(e: any, tz: string) {
    return {
      id: e.id,
      title: e.title,
      start: utcToLocalWallClock(e.startAt, tz),
      end: utcToLocalWallClock(e.endAt, tz),
      isAllDay: e.isAllDay,
      location: e.location,
      taskId: e.taskId,
    };
  }
}
