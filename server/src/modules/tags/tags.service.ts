import { Injectable, NotFoundException } from '@nestjs/common';
import { Tag } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { CreateTagDto } from './dto/create-tag.dto';
import { UpdateTagDto } from './dto/update-tag.dto';

@Injectable()
export class TagsService {
  constructor(private readonly prisma: PrismaService) {}

  list(userId: string): Promise<Tag[]> {
    return this.prisma.tag.findMany({
      where: { userId, deletedAt: null },
      orderBy: [{ name: 'asc' }, { createdAt: 'asc' }, { id: 'asc' }],
    });
  }

  async findOne(userId: string, id: string): Promise<Tag> {
    const tag = await this.prisma.tag.findFirst({
      where: { id, userId, deletedAt: null },
    });
    if (!tag) throw new NotFoundException('标签不存在');
    return tag;
  }

  create(userId: string, dto: CreateTagDto): Promise<Tag> {
    return this.prisma.tag.create({
      data: { userId, name: dto.name, color: dto.color },
    });
  }

  async update(userId: string, id: string, dto: UpdateTagDto): Promise<Tag> {
    await this.findOne(userId, id);
    return this.prisma.tag.update({
      where: { id },
      data: { name: dto.name, color: dto.color },
    });
  }

  async remove(userId: string, id: string) {
    await this.findOne(userId, id);
    const now = new Date();
    await this.prisma.$transaction([
      this.prisma.tag.update({
        where: { id },
        data: { deletedAt: now },
      }),
      this.prisma.taskTag.updateMany({
        where: { userId, tagId: id, deletedAt: null },
        data: { deletedAt: now },
      }),
    ]);
    return { success: true };
  }
}
