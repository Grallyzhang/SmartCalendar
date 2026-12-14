import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { EventSource, Task, TaskStatus } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { CreateTaskDto } from './dto/create-task.dto';
import { UpdateTaskDto } from './dto/update-task.dto';

@Injectable()
export class TasksService {
  constructor(private readonly prisma: PrismaService) {}

  async list(userId: string, status?: TaskStatus): Promise<Task[]> {
    return this.prisma.task.findMany({
      where: { userId, deletedAt: null, status: status ?? undefined },
      orderBy: [{ parentId: 'asc' }, { priority: 'desc' }, { createdAt: 'asc' }],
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
    return this.prisma.task.create({
      data: {
        userId,
        title: dto.title,
        notes: dto.notes,
        priority: dto.priority ?? 0,
        dueAt: dto.dueAt ? new Date(dto.dueAt) : undefined,
        estimatedMinutes: dto.estimatedMinutes,
        parentId: dto.parentId,
        source,
      },
    });
  }

  async update(userId: string, id: string, dto: UpdateTaskDto): Promise<Task> {
    await this.findOne(userId, id);
    if (dto.parentId) {
      if (dto.parentId === id) throw new BadRequestException('任务不能作为自己的父任务');
      await this.assertValidParent(userId, dto.parentId);
    }
    return this.prisma.task.update({
      where: { id },
      data: {
        title: dto.title,
        notes: dto.notes,
        priority: dto.priority,
        dueAt: dto.dueAt ? new Date(dto.dueAt) : undefined,
        estimatedMinutes: dto.estimatedMinutes,
        parentId: dto.parentId,
        status: dto.status,
      },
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
