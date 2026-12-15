import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { Event } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { CreateEventDto } from './dto/create-event.dto';
import { UpdateEventDto } from './dto/update-event.dto';
import {
  EventOccurrence,
  expandEventOccurrences,
  normalizeRecurrenceRule,
} from './recurrence';

@Injectable()
export class EventsService {
  constructor(private readonly prisma: PrismaService) {}

  /** 范围重叠查询；重复日程展开为实例，但不额外写入多行。 */
  async findRange(userId: string, rangeStart: Date, rangeEnd: Date): Promise<EventOccurrence<Event>[]> {
    return this.findOccurrences(userId, rangeStart, rangeEnd);
  }

  async findOccurrences(
    userId: string,
    rangeStart: Date,
    rangeEnd: Date,
  ): Promise<EventOccurrence<Event>[]> {
    const events = await this.findRangeEvents(userId, rangeStart, rangeEnd, false);
    return events
      .flatMap((event) => expandEventOccurrences(event, rangeStart, rangeEnd))
      .sort((a, b) => a.startAt.getTime() - b.startAt.getTime());
  }

  async findOne(userId: string, id: string): Promise<Event> {
    const event = await this.prisma.event.findFirst({
      where: { id, userId, deletedAt: null },
    });
    if (!event) throw new NotFoundException('日程不存在');
    return event;
  }

  async create(userId: string, timezone: string, dto: CreateEventDto, source: 'MANUAL' | 'AI' = 'MANUAL') {
    const startAt = new Date(dto.startAt);
    const endAt = new Date(dto.endAt);
    if (endAt <= startAt) {
      throw new BadRequestException('结束时间必须晚于开始时间');
    }
    if (dto.taskId) {
      await this.assertTaskOwned(userId, dto.taskId);
    }
    const event = await this.prisma.event.create({
      data: {
        userId,
        title: dto.title,
        description: dto.description,
        location: dto.location,
        startAt,
        endAt,
        isAllDay: dto.isAllDay ?? false,
        timeZone: timezone,
        color: dto.color,
        reminderMinutes: JSON.stringify(dto.reminderMinutes ?? []),
        recurrenceRule: dto.recurrenceRule == null ? null : normalizeRecurrenceRule(dto.recurrenceRule),
        taskId: dto.taskId,
        source,
      },
    });
    const conflicts = await this.findConflicts(userId, startAt, endAt, event.id);
    return { event, conflicts };
  }

  async update(userId: string, id: string, dto: UpdateEventDto) {
    const existing = await this.findOne(userId, id);
    const startAt = dto.startAt ? new Date(dto.startAt) : existing.startAt;
    const endAt = dto.endAt ? new Date(dto.endAt) : existing.endAt;
    if (endAt <= startAt) {
      throw new BadRequestException('结束时间必须晚于开始时间');
    }
    if (dto.taskId) {
      await this.assertTaskOwned(userId, dto.taskId);
    }
    const event = await this.prisma.event.update({
      where: { id },
      data: {
        title: dto.title,
        description: dto.description,
        location: dto.location,
        startAt,
        endAt,
        isAllDay: dto.isAllDay,
        color: dto.color,
        reminderMinutes: dto.reminderMinutes != null ? JSON.stringify(dto.reminderMinutes) : undefined,
        recurrenceRule: dto.recurrenceRule === undefined
          ? undefined
          : dto.recurrenceRule === null
            ? null
            : normalizeRecurrenceRule(dto.recurrenceRule),
        taskId: dto.taskId,
      },
    });
    const conflicts = await this.findConflicts(userId, startAt, endAt, id);
    return { event, conflicts };
  }

  async remove(userId: string, id: string) {
    await this.findOne(userId, id);
    await this.prisma.event.update({
      where: { id },
      data: { deletedAt: new Date() },
    });
    return { success: true };
  }

  /** 返回与指定时段重叠的其他日程实例（仅提示，不阻止保存） */
  async findConflicts(userId: string, startAt: Date, endAt: Date, excludeId?: string) {
    const occurrences = await this.findBusyIntervals(userId, startAt, endAt);
    return occurrences
      .filter((event) => event.id !== excludeId)
      .slice(0, 10)
      .map((event) => ({
        id: event.id,
        title: event.title,
        startAt: event.startAt,
        endAt: event.endAt,
        instanceStartAt: event.instanceStartAt,
      }));
  }

  /** AI 排程用：展开普通及重复日程，范围内的非全天实例均为固定占用。 */
  async findBusyIntervals(userId: string, rangeStart: Date, rangeEnd: Date) {
    const events = await this.findRangeEvents(userId, rangeStart, rangeEnd, true);
    return events
      .flatMap((event) => expandEventOccurrences(event, rangeStart, rangeEnd))
      .sort((a, b) => a.startAt.getTime() - b.startAt.getTime());
  }

  private findRangeEvents(
    userId: string,
    rangeStart: Date,
    rangeEnd: Date,
    excludeAllDay: boolean,
  ): Promise<Event[]> {
    return this.prisma.event.findMany({
      where: {
        userId,
        deletedAt: null,
        isAllDay: excludeAllDay ? false : undefined,
        OR: [
          {
            recurrenceRule: null,
            startAt: { lt: rangeEnd },
            endAt: { gt: rangeStart },
          },
          {
            recurrenceRule: { not: null },
            startAt: { lt: rangeEnd },
          },
        ],
      },
      orderBy: { startAt: 'asc' },
      take: 500,
    });
  }

  private async assertTaskOwned(userId: string, taskId: string) {
    const task = await this.prisma.task.findFirst({
      where: { id: taskId, userId, deletedAt: null },
      select: { id: true },
    });
    if (!task) throw new BadRequestException('关联的任务不存在');
  }
}
