import { Injectable, NotFoundException } from '@nestjs/common';
import { TaskList } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { CreateListDto } from './dto/create-list.dto';
import { UpdateListDto } from './dto/update-list.dto';

const DEFAULT_LISTS = ['个人备忘', '购物清单', '锻炼计划'];

@Injectable()
export class ListsService {
  constructor(private readonly prisma: PrismaService) {}

  async list(userId: string): Promise<TaskList[]> {
    await this.ensureDefaultLists(userId);
    return this.prisma.taskList.findMany({
      where: { userId, deletedAt: null },
      orderBy: [{ sortOrder: 'asc' }, { createdAt: 'asc' }, { id: 'asc' }],
    });
  }

  async findOne(userId: string, id: string): Promise<TaskList> {
    const list = await this.prisma.taskList.findFirst({
      where: { id, userId, deletedAt: null },
    });
    if (!list) throw new NotFoundException('清单不存在');
    return list;
  }

  create(userId: string, dto: CreateListDto): Promise<TaskList> {
    return this.prisma.taskList.create({
      data: {
        userId,
        name: dto.name,
        icon: dto.icon,
        color: dto.color,
        sortOrder: dto.sortOrder ?? 0,
      },
    });
  }

  async update(userId: string, id: string, dto: UpdateListDto): Promise<TaskList> {
    await this.findOne(userId, id);
    return this.prisma.taskList.update({
      where: { id },
      data: {
        name: dto.name,
        icon: dto.icon,
        color: dto.color,
        sortOrder: dto.sortOrder,
        archivedAt:
          dto.archivedAt === undefined
            ? undefined
            : dto.archivedAt === null
              ? null
              : new Date(dto.archivedAt),
      },
    });
  }

  async remove(userId: string, id: string) {
    await this.findOne(userId, id);
    await this.prisma.taskList.update({
      where: { id },
      data: { deletedAt: new Date() },
    });
    return { success: true };
  }

  private async ensureDefaultLists(userId: string) {
    await this.prisma.$transaction(async (tx) => {
      const existing = await tx.taskList.findMany({
        where: { userId, name: { in: DEFAULT_LISTS } },
        select: { name: true },
      });
      const existingNames = new Set(existing.map((list) => list.name));
      const missing = DEFAULT_LISTS.filter((name) => !existingNames.has(name));
      if (missing.length > 0) {
        await tx.taskList.createMany({
          data: missing.map((name) => ({
            userId,
            name,
            sortOrder: DEFAULT_LISTS.indexOf(name),
          })),
        });
      }
    });
  }
}
