import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { Event } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { CreateEventDto } from './dto/create-event.dto';
import { UpdateEventDto } from './dto/update-event.dto';

@Injectable()
export class EventsService {
  constructor(private readonly prisma: PrismaService) {}

  /** 范围重叠查询：startAt < rangeEnd && endAt > rangeStart */
  async findRange(userId: string, rangeStart: Date, rangeEnd: Date): Promise<Event[]> {
    return this.prisma.event.findMany({
      where: {
        userId,
        deletedAt: null,
        startAt: { lt: rangeEnd },
        endAt: { gt: rangeStart },
      },
      orderBy: { startAt: 'asc' },
      take: 500,
    });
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

  /** 返回与指定时段重叠的其他日程（仅提示，不阻止保存） */
  async findConflicts(userId: string, startAt: Date, endAt: Date, excludeId?: string) {
    return this.prisma.event.findMany({
      where: {
        userId,
        deletedAt: null,
        isAllDay: false,
        id: excludeId ? { not: excludeId } : undefined,
        startAt: { lt: endAt },
        endAt: { gt: startAt },
      },
      select: { id: true, title: true, startAt: true, endAt: true },
      take: 10,
    });
  }

  /** AI 排程用：范围内全部非全天日程（含忙碌区间合并的原始数据） */
  async findBusyIntervals(userId: string, rangeStart: Date, rangeEnd: Date) {
    const events = await this.prisma.event.findMany({
      where: {
        userId,
        deletedAt: null,
        isAllDay: false,
        startAt: { lt: rangeEnd },
        endAt: { gt: rangeStart },
      },
      select: { startAt: true, endAt: true },
      orderBy: { startAt: 'asc' },
    });
    return events;
  }

  private async assertTaskOwned(userId: string, taskId: string) {
    const task = await this.prisma.task.findFirst({
      where: { id: taskId, userId, deletedAt: null },
      select: { id: true },
    });
    if (!task) throw new BadRequestException('关联的任务不存在');
  }
}
