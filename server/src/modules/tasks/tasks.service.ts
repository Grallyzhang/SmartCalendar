import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { EventSource, Prisma, Task, TaskStatus } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { CreateTaskDto } from './dto/create-task.dto';
import { UpdateTaskDto } from './dto/update-task.dto';

@Injectable()
export class TasksService {
  constructor(private readonly prisma: PrismaService) {}

  async list(userId: string, status?: TaskStatus): Promise<Task[]> {
    return this.prisma.task.findMany({
      where: { userId, deletedAt: null, status: status ?? undefined },
      orderBy: [
        { parentId: 'asc' },
        { sortOrder: 'asc' },
        { priority: 'desc' },
        { createdAt: 'asc' },
      ],
      take: 500,
    });
  }

  async findOne(userId: string, id: string): Promise<Task> {
    const task = await this.prisma.task.findFirst({
      where: { id, userId, deletedAt: null },
    });
    if (!task) throw new NotFoundException('任务不存在');
    return task;
  }

  async create(userId: string, dto: CreateTaskDto, source: EventSource = 'MANUAL'): Promise<Task> {
    if (dto.parentId) {
      await this.assertValidParent(userId, dto.parentId);
    }
    if (dto.listId) {
      await this.assertValidList(userId, dto.listId);
    }
    const tagIds = await this.validateTagIds(userId, dto.tagIds);
    return this.prisma.$transaction(async (tx) => {
      const task = await tx.task.create({
        data: {
          userId,
          title: dto.title,
          notes: dto.notes,
          priority: dto.priority ?? 0,
          dueAt: dto.dueAt ? new Date(dto.dueAt) : undefined,
          myDayDate: dto.myDayDate ? new Date(dto.myDayDate) : undefined,
          estimatedMinutes: dto.estimatedMinutes,
          parentId: dto.parentId,
          listId: dto.listId ?? undefined,
          sortOrder: dto.sortOrder ?? 0,
          source,
        },
      });
      if (tagIds !== undefined) {
        await this.replaceTaskTags(tx, userId, task.id, tagIds);
      }
      return task;
    });
  }

  async update(userId: string, id: string, dto: UpdateTaskDto): Promise<Task> {
    await this.findOne(userId, id);
    if (dto.parentId) {
      if (dto.parentId === id) throw new BadRequestException('任务不能作为自己的父任务');
      await this.assertValidParent(userId, dto.parentId);
    }
    if (dto.listId) {
      await this.assertValidList(userId, dto.listId);
    }
    const tagIds = await this.validateTagIds(userId, dto.tagIds);
    return this.prisma.$transaction(async (tx) => {
      const task = await tx.task.update({
        where: { id },
        data: {
          title: dto.title,
          notes: dto.notes,
          priority: dto.priority,
          dueAt:
            dto.dueAt === undefined
              ? undefined
              : dto.dueAt === null
                ? null
                : new Date(dto.dueAt),
          myDayDate:
            dto.myDayDate === undefined
              ? undefined
              : dto.myDayDate === null
                ? null
                : new Date(dto.myDayDate),
          estimatedMinutes: dto.estimatedMinutes,
          parentId: dto.parentId,
          listId: dto.listId,
          sortOrder: dto.sortOrder,
          status: dto.status,
        },
      });
      if (tagIds !== undefined) {
        await this.replaceTaskTags(tx, userId, id, tagIds);
      }
      return task;
    });
  }

  async remove(userId: string, id: string) {
    await this.findOne(userId, id);
    await this.prisma.$transaction([
      this.prisma.task.updateMany({
        where: { parentId: id, userId },
        data: { deletedAt: new Date() },
      }),
      this.prisma.task.update({
        where: { id },
        data: { deletedAt: new Date() },
      }),
    ]);
    return { success: true };
  }

  private async assertValidList(userId: string, listId: string) {
    const list = await this.prisma.taskList.findFirst({
      where: { id: listId, userId, deletedAt: null },
      select: { id: true },
    });
    if (!list) throw new BadRequestException('清单不存在或不属于当前用户');
  }

  private async validateTagIds(userId: string, tagIds?: string[]) {
    if (tagIds === undefined) return undefined;
    const uniqueIds = [...new Set(tagIds)];
    if (uniqueIds.length === 0) return uniqueIds;
    const tags = await this.prisma.tag.findMany({
      where: { userId, id: { in: uniqueIds }, deletedAt: null },
      select: { id: true },
    });
    if (tags.length !== uniqueIds.length) {
      throw new BadRequestException('标签不存在或不属于当前用户');
    }
    return uniqueIds;
  }

  private async replaceTaskTags(
    tx: Prisma.TransactionClient,
    userId: string,
    taskId: string,
    tagIds: string[],
  ) {
    const existing = await tx.taskTag.findMany({ where: { userId, taskId } });
    const existingByTagId = new Map(existing.map((taskTag) => [taskTag.tagId, taskTag]));
    const desired = new Set(tagIds);
    const removedIds = existing
      .filter((taskTag) => taskTag.deletedAt === null && !desired.has(taskTag.tagId))
      .map((taskTag) => taskTag.id);

    if (removedIds.length > 0) {
      await tx.taskTag.updateMany({
        where: { id: { in: removedIds } },
        data: { deletedAt: new Date() },
      });
    }

    for (const tagId of tagIds) {
      const taskTag = existingByTagId.get(tagId);
      if (!taskTag) {
        await tx.taskTag.create({ data: { userId, taskId, tagId } });
      } else if (taskTag.deletedAt !== null) {
        await tx.taskTag.update({
          where: { id: taskTag.id },
          data: { deletedAt: null },
        });
      }
    }
  }

  /** 限制两层结构：父任务必须是根任务 */
  private async assertValidParent(userId: string, parentId: string) {
    const parent = await this.prisma.task.findFirst({
      where: { id: parentId, userId, deletedAt: null },
      select: { id: true, parentId: true },
    });
    if (!parent) throw new BadRequestException('父任务不存在');
    if (parent.parentId) throw new BadRequestException('只支持两层任务结构');
  }
}
