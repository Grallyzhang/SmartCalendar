import { BadRequestException, Controller, Get, Query, UseGuards } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { AuthUser, CurrentUser } from '../../common/decorators/current-user.decorator';
import { JwtAuthGuard } from '../../common/guards/jwt-auth.guard';
import { PrismaService } from '../../prisma/prisma.service';

const DEFAULT_LIMIT = 200;
const MAX_LIMIT = 500;

/**
 * keyset 游标增量同步：
 * where (updatedAt > cursor.updatedAt) or (updatedAt = cursor.updatedAt and id > cursor.id)
 * 包含软删除记录（tombstone），客户端据此删除本地行。
 */
@UseGuards(JwtAuthGuard)
@Controller('sync')
export class SyncController {
  constructor(private readonly prisma: PrismaService) {}

  @Get('events')
  syncEvents(
    @CurrentUser() user: AuthUser,
    @Query('cursorUpdatedAt') cursorUpdatedAt?: string,
    @Query('cursorId') cursorId?: string,
    @Query('limit') limit?: string,
  ) {
    return this.syncEntity('event', user.id, cursorUpdatedAt, cursorId, limit);
  }

  @Get('tasks')
  syncTasks(
    @CurrentUser() user: AuthUser,
    @Query('cursorUpdatedAt') cursorUpdatedAt?: string,
    @Query('cursorId') cursorId?: string,
    @Query('limit') limit?: string,
  ) {
    return this.syncEntity('task', user.id, cursorUpdatedAt, cursorId, limit);
  }

  @Get('lists')
  syncLists(
    @CurrentUser() user: AuthUser,
    @Query('cursorUpdatedAt') cursorUpdatedAt?: string,
    @Query('cursorId') cursorId?: string,
    @Query('limit') limit?: string,
  ) {
    return this.syncEntity('taskList', user.id, cursorUpdatedAt, cursorId, limit);
  }

  @Get('tags')
  syncTags(
    @CurrentUser() user: AuthUser,
    @Query('cursorUpdatedAt') cursorUpdatedAt?: string,
    @Query('cursorId') cursorId?: string,
    @Query('limit') limit?: string,
  ) {
    return this.syncEntity('tag', user.id, cursorUpdatedAt, cursorId, limit);
  }

  @Get('task-tags')
  syncTaskTags(
    @CurrentUser() user: AuthUser,
    @Query('cursorUpdatedAt') cursorUpdatedAt?: string,
    @Query('cursorId') cursorId?: string,
    @Query('limit') limit?: string,
  ) {
    return this.syncEntity('taskTag', user.id, cursorUpdatedAt, cursorId, limit);
  }

  @Get('reviews')
  syncReviews(
    @CurrentUser() user: AuthUser,
    @Query('cursorUpdatedAt') cursorUpdatedAt?: string,
    @Query('cursorId') cursorId?: string,
    @Query('limit') limit?: string,
  ) {
    return this.syncEntity('dailyReview', user.id, cursorUpdatedAt, cursorId, limit);
  }

  private async syncEntity(
    entity: 'event' | 'task' | 'taskList' | 'tag' | 'taskTag' | 'dailyReview',
    userId: string,
    cursorUpdatedAt?: string,
    cursorId?: string,
    limitStr?: string,
  ) {
    const limit = Math.min(parseInt(limitStr ?? `${DEFAULT_LIMIT}`, 10) || DEFAULT_LIMIT, MAX_LIMIT);

    let cursorFilter:
      | Prisma.EventWhereInput
      | Prisma.TaskWhereInput
      | Prisma.TaskListWhereInput
      | Prisma.TagWhereInput
      | Prisma.TaskTagWhereInput
      | Prisma.DailyReviewWhereInput = {};
    if (cursorUpdatedAt && cursorId) {
      const cursorDate = new Date(cursorUpdatedAt);
      if (isNaN(cursorDate.getTime())) {
        throw new BadRequestException('无效的 cursorUpdatedAt');
      }
      cursorFilter = {
        OR: [
          { updatedAt: { gt: cursorDate } },
          { updatedAt: cursorDate, id: { gt: cursorId } },
        ],
      };
    }

    const delegate = this.prisma[entity];
    // 各实体的同步查询结构一致，且不过滤 deletedAt，以返回 tombstone
    const items = await (delegate as any).findMany({
      where: { userId, ...cursorFilter },
      orderBy: [{ updatedAt: 'asc' }, { id: 'asc' }],
      take: limit + 1,
    });

    const hasMore = items.length > limit;
    const page = hasMore ? items.slice(0, limit) : items;
    const last = page[page.length - 1];
    return {
      items: page,
      hasMore,
      nextCursor: last
        ? { updatedAt: (last.updatedAt as Date).toISOString(), id: last.id as string }
        : null,
    };
  }
}
