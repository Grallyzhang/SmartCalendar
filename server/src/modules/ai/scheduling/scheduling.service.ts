import { Injectable } from '@nestjs/common';
import { Task, User } from '@prisma/client';
import { DateTime } from 'luxon';
import { PrismaService } from '../../../prisma/prisma.service';
import { EventsService } from '../../events/events.service';
import { localDayStart } from '../../../utils/time';

const STEP_MINUTES = 15;
const DEFAULT_TASK_MINUTES = 30;

export interface Slot {
  startUtc: Date;
  endUtc: Date;
}

export interface ScheduleResult {
  scheduled: { task: Task; eventId: string; startUtc: Date; endUtc: Date }[];
  unscheduled: { task: Task; reason: string }[];
}

interface Interval {
  start: number;
  end: number;
}

@Injectable()
export class SchedulingService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly events: EventsService,
  ) {}

  /**
   * 查询空闲时段：工作时间窗口内，扣除已有日程和过去时间。
   */
  async findFreeSlots(params: {
    user: User;
    startDate: string;
    endDate: string;
    durationMinutes?: number;
    maxResults?: number;
  }): Promise<Slot[]> {
    const { user } = params;
    const duration = params.durationMinutes ?? 60;
    const maxResults = params.maxResults ?? 10;
    const tz = user.timezone;

    const rangeStart = localDayStart(params.startDate, tz);
    const rangeEnd = localDayStart(params.endDate, tz).plus({ days: 1 });
    const busy = await this.getMergedBusy(user.id, rangeStart.toJSDate(), rangeEnd.toJSDate());
    const now = Date.now();

    const slots: Slot[] = [];
    for (let day = rangeStart; day < rangeEnd; day = day.plus({ days: 1 })) {
      const windowStart = day.plus({ minutes: user.workdayStartMinutes });
      const windowEnd = day.plus({ minutes: user.workdayEndMinutes });
      let cursor = windowStart;
      if (cursor.toMillis() < now) {
        cursor = this.ceilToStep(DateTime.fromMillis(now).setZone(tz));
      }

      while (cursor.plus({ minutes: duration }) <= windowEnd) {
        const candidateStart = cursor;
        const candidateEnd = cursor.plus({ minutes: duration });
        const overlap = this.findOverlap(busy, candidateStart.toMillis(), candidateEnd.toMillis());
        if (overlap) {
          cursor = this.ceilToStep(DateTime.fromMillis(overlap.end).setZone(tz));
          continue;
        }
        slots.push({ startUtc: candidateStart.toJSDate(), endUtc: candidateEnd.toJSDate() });
        if (slots.length >= maxResults) return slots;
        cursor = cursor.plus({ minutes: STEP_MINUTES });
      }
    }
    return slots;
  }

  /**
   * 把任务排入日期范围内的空闲时段，批量创建关联日程。
   * planDay 即 startDate = endDate 的特例。
   */
  async scheduleTasks(params: {
    user: User;
    taskIds?: string[];
    startDate: string;
    endDate: string;
  }): Promise<ScheduleResult> {
    const { user } = params;
    const tz = user.timezone;
    const now = new Date();

    const where: any = {
      userId: user.id,
      deletedAt: null,
      status: { in: ['TODO', 'IN_PROGRESS'] },
    };
    if (params.taskIds?.length) {
      where.id = { in: params.taskIds };
    }
    const tasks: Task[] = await this.prisma.task.findMany({
      where,
      orderBy: [{ priority: 'desc' }, { dueAt: 'asc' }, { createdAt: 'asc' }],
      take: 50,
    });

    // 排除已有未来关联日程的任务，避免重复排程
    const scheduledTaskIds = new Set(
      (
        await this.prisma.event.findMany({
          where: {
            userId: user.id,
            deletedAt: null,
            taskId: { not: null },
            endAt: { gt: now },
          },
          select: { taskId: true },
        })
      ).map((e) => e.taskId as string),
    );

    const toSchedule: Task[] = [];
    const unscheduled: ScheduleResult['unscheduled'] = [];
    for (const task of tasks) {
      if (scheduledTaskIds.has(task.id)) {
        unscheduled.push({ task, reason: '已有未来日程，跳过' });
      } else {
        toSchedule.push(task);
      }
    }
    if (params.taskIds?.length) {
      const found = new Set(tasks.map((t) => t.id));
      for (const id of params.taskIds) {
        if (!found.has(id)) {
          unscheduled.push({ task: { id, title: id } as Task, reason: '任务不存在或已完成' });
        }
      }
    }

    const rangeStart = localDayStart(params.startDate, tz);
    const rangeEnd = localDayStart(params.endDate, tz).plus({ days: 1 });
    const busy = await this.getMergedBusy(user.id, rangeStart.toJSDate(), rangeEnd.toJSDate());
    const scheduled: ScheduleResult['scheduled'] = [];

    for (const task of toSchedule) {
      const duration = task.estimatedMinutes ?? DEFAULT_TASK_MINUTES;
      const slot = this.findFirstSlot(user, rangeStart, rangeEnd, busy, duration);
      if (!slot) {
        unscheduled.push({ task, reason: '范围内没有可容纳的空闲时段' });
        continue;
      }
      const { event } = await this.events.create(
        user.id,
        tz,
        {
          title: task.title,
          startAt: slot.startUtc.toISOString(),
          endAt: slot.endUtc.toISOString(),
          taskId: task.id,
          description: task.notes ?? undefined,
        },
        'AI',
      );
      scheduled.push({ task, eventId: event.id, startUtc: slot.startUtc, endUtc: slot.endUtc });
      this.insertInterval(busy, { start: slot.startUtc.getTime(), end: slot.endUtc.getTime() });
    }

    return { scheduled, unscheduled };
  }

  private findFirstSlot(
    user: User,
    rangeStart: DateTime,
    rangeEnd: DateTime,
    busy: Interval[],
    durationMinutes: number,
  ): Slot | null {
    const tz = user.timezone;
    const now = Date.now();
    for (let day = rangeStart; day < rangeEnd; day = day.plus({ days: 1 })) {
      const windowStart = day.plus({ minutes: user.workdayStartMinutes });
      const windowEnd = day.plus({ minutes: user.workdayEndMinutes });
      let cursor = windowStart;
      if (cursor.toMillis() < now) {
        cursor = this.ceilToStep(DateTime.fromMillis(now).setZone(tz));
      }
      while (cursor.plus({ minutes: durationMinutes }) <= windowEnd) {
        const end = cursor.plus({ minutes: durationMinutes });
        const overlap = this.findOverlap(busy, cursor.toMillis(), end.toMillis());
        if (!overlap) {
          return { startUtc: cursor.toJSDate(), endUtc: end.toJSDate() };
        }
        cursor = this.ceilToStep(DateTime.fromMillis(overlap.end).setZone(tz));
      }
    }
    return null;
  }

  private async getMergedBusy(userId: string, rangeStart: Date, rangeEnd: Date): Promise<Interval[]> {
    const events = await this.events.findBusyIntervals(userId, rangeStart, rangeEnd);
    const sorted = events
      .map((e) => ({ start: e.startAt.getTime(), end: e.endAt.getTime() }))
      .sort((a, b) => a.start - b.start);
    const merged: Interval[] = [];
    for (const interval of sorted) {
      const last = merged[merged.length - 1];
      if (last && interval.start <= last.end) {
        last.end = Math.max(last.end, interval.end);
      } else {
        merged.push({ ...interval });
      }
    }
    return merged;
  }

  private findOverlap(busy: Interval[], start: number, end: number): Interval | null {
    for (const interval of busy) {
      if (interval.start >= end) return null;
      if (interval.start < end && interval.end > start) return interval;
    }
    return null;
  }

  private insertInterval(busy: Interval[], interval: Interval) {
    busy.push(interval);
    busy.sort((a, b) => a.start - b.start);
  }

  private ceilToStep(dt: DateTime): DateTime {
    const minutes = dt.minute + dt.second / 60;
    const rounded = Math.ceil(minutes / STEP_MINUTES) * STEP_MINUTES;
    return dt.startOf('hour').plus({ minutes: rounded });
  }
}
