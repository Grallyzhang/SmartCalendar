import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { DailyReview, Event, Prisma, Task, User } from '@prisma/client';
import { DateTime } from 'luxon';
import { PrismaService } from '../../prisma/prisma.service';
import { localDayStart } from '../../utils/time';
import { SchedulingService } from '../ai/scheduling/scheduling.service';
import { EventsService } from '../events/events.service';
import { UpsertReviewDto } from './dto/upsert-review.dto';

interface ScheduleSuggestion {
  type: 'SCHEDULE_TASK';
  taskId: string;
  title: string;
  date: string;
  durationMinutes: number;
  startAt: string;
  endAt: string;
  reason: string;
}

@Injectable()
export class ReviewsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly events: EventsService,
    private readonly scheduling: SchedulingService,
  ) {}

  async getToday(userId: string): Promise<DailyReview> {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });
    const date = DateTime.now().setZone(user.timezone).toFormat('yyyy-MM-dd');
    return this.generateForUser(user, date);
  }

  async getByDate(userId: string, date?: string): Promise<DailyReview> {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });
    const targetDate = date ?? DateTime.now().setZone(user.timezone).toFormat('yyyy-MM-dd');
    return this.generateForUser(user, targetDate);
  }

  async generateForUser(user: User, date: string): Promise<DailyReview> {
    const localDate = this.dateValue(date);
    const existing = await this.prisma.dailyReview.findUnique({
      where: { userId_localDate: { userId: user.id, localDate } },
    });
    if (existing) return existing;

    const data = await this.buildRuleReview(user, date);
    return this.prisma.dailyReview.upsert({
      where: { userId_localDate: { userId: user.id, localDate } },
      create: { userId: user.id, localDate, ...data },
      update: { ...data, deletedAt: null },
    });
  }

  async upsertFromClient(
    userId: string,
    dto: UpsertReviewDto,
    routeDate?: string,
  ): Promise<DailyReview> {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });
    if (routeDate && dto.localDate && routeDate !== dto.localDate) {
      throw new BadRequestException('路径日期与 localDate 不一致');
    }
    const date = routeDate ?? dto.localDate
      ?? DateTime.now().setZone(user.timezone).toFormat('yyyy-MM-dd');
    const localDate = this.dateValue(date);
    const key = { userId_localDate: { userId, localDate } };
    const existing = await this.prisma.dailyReview.findUnique({ where: key });
    if (existing && (existing.source === 'AI' || existing.aiSummary)) {
      return existing;
    }

    const data = {
      plannedCount: dto.plannedCount ?? 0,
      completedCount: dto.completedCount ?? 0,
      unfinishedCount: dto.unfinishedCount ?? 0,
      deferredCount: dto.deferredCount ?? 0,
      estimatedMinutes: dto.estimatedMinutes ?? 0,
      actualMinutes: dto.actualMinutes ?? 0,
      actualTimeBasis: dto.actualTimeBasis ?? 'CLIENT_REPORTED',
      nextDayFirstTask: dto.nextDayFirstTask ?? null,
      advice: dto.advice ?? '',
      suggestions: (dto.suggestions ?? []) as Prisma.JsonArray,
      source: 'CLIENT' as const,
      generatedAt: dto.generatedAt ? new Date(dto.generatedAt) : new Date(),
      deletedAt: null,
    };
    return this.prisma.dailyReview.upsert({
      where: key,
      create: { userId, localDate, ...data },
      update: data,
    });
  }

  async apply(userId: string, date: string) {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });
    if (!user.aiAutoAdjust) {
      throw new ForbiddenException('请先在用户设置中开启 aiAutoAdjust');
    }
    const review = await this.findOwnedReview(userId, date);
    const previous = await this.prisma.adjustmentRecord.findUnique({
      where: { reviewId: review.id },
    });
    if (previous) return this.existingAdjustmentResult(previous);

    const suggestions: unknown[] = Array.isArray(review.suggestions)
      ? review.suggestions as unknown[]
      : [];
    const suggestion = suggestions.find((item): item is ScheduleSuggestion =>
      this.isScheduleSuggestion(item));
    if (!suggestion) return { applied: false, reason: '没有可应用的排程建议' };

    const task = await this.prisma.task.findFirst({
      where: {
        id: suggestion.taskId,
        userId,
        deletedAt: null,
        status: { in: ['TODO', 'IN_PROGRESS'] },
      },
    });
    if (!task) throw new BadRequestException('建议关联的任务不存在或已完成');
    const targetDate = this.dateValue(suggestion.date);
    const targetDateString = DateTime.fromJSDate(targetDate, { zone: 'UTC' }).toFormat('yyyy-MM-dd');
    const slots = await this.scheduling.findFreeSlots({
      user,
      startDate: targetDateString,
      endDate: targetDateString,
      durationMinutes: suggestion.durationMinutes,
      maxResults: 1,
    });
    if (!slots.length) throw new BadRequestException('建议日期已没有可用空档，未修改日程');

    return this.prisma.$transaction(async (tx) => {
      const existing = await tx.adjustmentRecord.findUnique({ where: { reviewId: review.id } });
      if (existing) return this.existingAdjustmentResult(existing);

      const slot = slots[0];
      const event = await tx.event.create({
        data: {
          userId,
          taskId: task.id,
          title: task.title,
          description: task.notes,
          startAt: slot.startUtc,
          endAt: slot.endUtc,
          timeZone: user.timezone,
          source: 'AI',
        },
      });
      const adjustment = await tx.adjustmentRecord.create({
        data: {
          userId,
          reviewId: review.id,
          action: 'SCHEDULE_TASK',
          targetId: event.id,
          before: { event: null },
          after: { event: this.eventSnapshot(event) },
        },
      });
      return { applied: true, idempotent: false, event, adjustment };
    });
  }

  async undo(userId: string, date: string) {
    const review = await this.findOwnedReview(userId, date);
    const adjustment = await this.prisma.adjustmentRecord.findUnique({
      where: { reviewId: review.id },
    });
    if (!adjustment) return { undone: false, idempotent: true, reason: '尚未应用调整' };
    if (adjustment.undoneAt) return { undone: true, idempotent: true, adjustment };
    if (!adjustment.targetId) throw new BadRequestException('调整记录缺少目标日程');

    return this.prisma.$transaction(async (tx) => {
      const current = await tx.adjustmentRecord.findUnique({ where: { reviewId: review.id } });
      if (!current) return { undone: false, idempotent: true, reason: '尚未应用调整' };
      if (current.undoneAt) return { undone: true, idempotent: true, adjustment: current };

      const event = await tx.event.findFirst({
        where: { id: current.targetId as string, userId },
      });
      const before = event ? { event: this.eventSnapshot(event) } : { event: null };
      let after: Prisma.JsonObject = { event: null };
      if (event && !event.deletedAt) {
        const deleted = await tx.event.update({
          where: { id: event.id },
          data: { deletedAt: new Date() },
        });
        after = { event: this.eventSnapshot(deleted) };
      } else if (event) {
        after = { event: this.eventSnapshot(event) };
      }
      const updated = await tx.adjustmentRecord.update({
        where: { id: current.id },
        data: { undoneAt: new Date(), undoBefore: before, undoAfter: after },
      });
      return { undone: true, idempotent: false, adjustment: updated };
    });
  }

  private async buildRuleReview(user: User, date: string) {
    const dayStart = localDayStart(date, user.timezone);
    const dayEnd = dayStart.plus({ days: 1 });
    const occurrences = await this.events.findOccurrences(
      user.id,
      dayStart.toJSDate(),
      dayEnd.toJSDate(),
    );
    const linkedTaskIds = [...new Set(
      occurrences.map((event) => event.taskId).filter((id): id is string => Boolean(id)),
    )];
    const taskConditions: Prisma.TaskWhereInput[] = [
      { dueAt: { gte: dayStart.toJSDate(), lt: dayEnd.toJSDate() } },
      { myDayDate: { gte: dayStart.toJSDate(), lt: dayEnd.toJSDate() } },
    ];
    if (linkedTaskIds.length) taskConditions.push({ id: { in: linkedTaskIds } });
    const tasks = await this.prisma.task.findMany({
      where: { userId: user.id, deletedAt: null, OR: taskConditions },
      orderBy: [{ priority: 'desc' }, { dueAt: 'asc' }, { createdAt: 'asc' }],
    });
    const taskById = new Map(tasks.map((task) => [task.id, task]));
    const results = occurrences.length
      ? await this.prisma.eventInstanceResult.findMany({
          where: {
            userId: user.id,
            OR: occurrences.map((event) => ({
              eventId: event.id,
              instanceStartAt: event.instanceStartAt,
            })),
          },
        })
      : [];
    const resultByInstance = new Map(results.map((result) => [
      `${result.eventId}:${result.instanceStartAt.toISOString()}`,
      result,
    ]));

    let plannedCount = 0;
    let completedCount = 0;
    let unfinishedCount = 0;
    let deferredCount = 0;
    let estimatedMinutes = 0;
    let actualMinutes = 0;
    let hasRecordedMinutes = false;
    const unfinishedEvents: typeof occurrences = [];

    for (const event of occurrences) {
      const result = resultByInstance.get(`${event.id}:${event.instanceStartAt.toISOString()}`);
      const linkedTask = event.taskId ? taskById.get(event.taskId) : undefined;
      const completed = result?.status === 'COMPLETED' || linkedTask?.status === 'DONE';
      const deferred = result?.status === 'DEFERRED';
      const duration = event.isAllDay
        ? 0
        : Math.max(0, Math.round((event.endAt.getTime() - event.startAt.getTime()) / 60000));
      plannedCount += 1;
      estimatedMinutes += duration;
      if (completed) completedCount += 1;
      else if (deferred) deferredCount += 1;
      else {
        unfinishedCount += 1;
        unfinishedEvents.push(event);
      }
      if (result?.actualMinutes != null) {
        actualMinutes += result.actualMinutes;
        hasRecordedMinutes = true;
      } else if (completed) {
        actualMinutes += duration;
      }
    }

    const linkedIds = new Set(linkedTaskIds);
    const plannedTasks = tasks.filter((task) =>
      !linkedIds.has(task.id)
      && task.status !== 'CANCELLED'
      && (this.inRange(task.dueAt, dayStart, dayEnd) || this.inRange(task.myDayDate, dayStart, dayEnd)));
    for (const task of plannedTasks) {
      plannedCount += 1;
      estimatedMinutes += task.estimatedMinutes ?? 0;
      if (task.status === 'DONE') completedCount += 1;
      else unfinishedCount += 1;
    }

    const candidate = plannedTasks.find((task) => task.status === 'TODO' || task.status === 'IN_PROGRESS');
    const nextDayFirstTask = candidate?.title
      ?? (unfinishedEvents[0]?.taskId ? taskById.get(unfinishedEvents[0].taskId)?.title : undefined)
      ?? unfinishedEvents[0]?.title
      ?? null;
    const tomorrow = dayStart.plus({ days: 1 });
    const tomorrowDate = tomorrow.toFormat('yyyy-MM-dd');
    const suggestions: ScheduleSuggestion[] = [];
    if (candidate) {
      const futureEvent = await this.prisma.event.findFirst({
        where: {
          userId: user.id,
          taskId: candidate.id,
          deletedAt: null,
          OR: [{ endAt: { gt: new Date() } }, { recurrenceRule: { not: null } }],
        },
        select: { id: true },
      });
      if (!futureEvent) {
        const durationMinutes = candidate.estimatedMinutes ?? 30;
        const slots = await this.scheduling.findFreeSlots({
          user,
          startDate: tomorrowDate,
          endDate: tomorrowDate,
          durationMinutes,
          maxResults: 1,
        });
        if (slots.length) {
          suggestions.push({
            type: 'SCHEDULE_TASK',
            taskId: candidate.id,
            title: candidate.title,
            date: tomorrowDate,
            durationMinutes,
            startAt: slots[0].startUtc.toISOString(),
            endAt: slots[0].endUtc.toISOString(),
            reason: '昨日未完成，建议作为明日第一件事',
          });
        }
      }
    }

    const advice = unfinishedCount === 0
      ? '今日计划均已完成，明日可先处理最重要的一件事。'
      : `今日有 ${unfinishedCount} 项未完成、${deferredCount} 项延期。${suggestions.length ? '已为明日第一件事找到空闲时段，确认后才会应用。' : '请为未完成事项重新确认时间。'}`;
    return {
      plannedCount,
      completedCount,
      unfinishedCount,
      deferredCount,
      estimatedMinutes,
      actualMinutes,
      actualTimeBasis: hasRecordedMinutes
        ? 'RECORDED_MINUTES_THEN_CONFIRMED_EVENT_DURATION_OTHERWISE_ZERO'
        : 'COMPLETED_CONFIRMED_EVENT_DURATION_OTHERWISE_ZERO',
      nextDayFirstTask,
      advice,
      suggestions: suggestions as unknown as Prisma.JsonArray,
      source: 'RULE' as const,
      generatedAt: new Date(),
      deletedAt: null,
    };
  }

  private async findOwnedReview(userId: string, date: string): Promise<DailyReview> {
    const review = await this.prisma.dailyReview.findFirst({
      where: { userId, localDate: this.dateValue(date), deletedAt: null },
    });
    if (!review) throw new NotFoundException('该日期的回顾不存在');
    return review;
  }

  private existingAdjustmentResult(adjustment: { undoneAt: Date | null }) {
    return adjustment.undoneAt
      ? { applied: false, idempotent: true, reason: '调整已撤销，不会重复应用', adjustment }
      : { applied: true, idempotent: true, adjustment };
  }

  private isScheduleSuggestion(value: unknown): value is ScheduleSuggestion {
    if (!value || typeof value !== 'object') return false;
    const item = value as Record<string, unknown>;
    return item.type === 'SCHEDULE_TASK'
      && typeof item.taskId === 'string'
      && typeof item.title === 'string'
      && typeof item.date === 'string'
      && typeof item.durationMinutes === 'number'
      && Number.isInteger(item.durationMinutes)
      && item.durationMinutes >= 5
      && item.durationMinutes <= 1440
      && typeof item.startAt === 'string'
      && typeof item.endAt === 'string'
      && typeof item.reason === 'string';
  }

  private eventSnapshot(event: Event): Prisma.JsonObject {
    return {
      id: event.id,
      taskId: event.taskId,
      title: event.title,
      startAt: event.startAt.toISOString(),
      endAt: event.endAt.toISOString(),
      recurrenceRule: event.recurrenceRule,
      source: event.source,
      deletedAt: event.deletedAt?.toISOString() ?? null,
    };
  }

  private inRange(value: Date | null, start: DateTime, end: DateTime): boolean {
    return Boolean(value && value >= start.toJSDate() && value < end.toJSDate());
  }

  private dateValue(date: string): Date {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) {
      throw new BadRequestException('日期格式必须为 YYYY-MM-DD');
    }
    const value = localDayStart(date, 'UTC');
    if (value.toFormat('yyyy-MM-dd') !== date) throw new BadRequestException('无效日期');
    return value.toJSDate();
  }
}
