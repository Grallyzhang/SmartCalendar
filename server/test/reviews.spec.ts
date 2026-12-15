import { ForbiddenException } from '@nestjs/common';
import { ReviewsService } from '../src/modules/reviews/reviews.service';
import { SyncController } from '../src/modules/sync/sync.controller';

const USER: any = {
  id: 'user-1',
  email: 'user@example.com',
  timezone: 'Asia/Shanghai',
  workdayStartMinutes: 540,
  workdayEndMinutes: 1080,
  dailyReviewTimeMinutes: 1290,
  aiAutoAdjust: false,
};

function occurrence(id: string, startAt: string, endAt: string): any {
  return {
    id,
    taskId: null,
    title: id,
    startAt: new Date(startAt),
    endAt: new Date(endAt),
    instanceStartAt: new Date(startAt),
    isAllDay: false,
  };
}

describe('每日回顾', () => {
  it('规则版统计完成、用时并复用排程服务生成明日建议', async () => {
    const task: any = {
      id: 'task-1',
      title: '整理周报',
      status: 'TODO',
      estimatedMinutes: 30,
      dueAt: new Date('2027-01-03T16:00:00.000Z'),
      myDayDate: null,
    };
    const prisma: any = {
      dailyReview: {
        findUnique: jest.fn().mockResolvedValue(null),
        upsert: jest.fn().mockImplementation((args) => Promise.resolve({ id: 'review-1', ...args.create })),
      },
      task: { findMany: jest.fn().mockResolvedValue([task]) },
      eventInstanceResult: {
        findMany: jest.fn().mockResolvedValue([
          {
            eventId: 'done',
            instanceStartAt: new Date('2027-01-04T01:00:00.000Z'),
            status: 'COMPLETED',
            actualMinutes: null,
          },
          {
            eventId: 'pending',
            instanceStartAt: new Date('2027-01-04T03:00:00.000Z'),
            status: 'UNFINISHED',
            actualMinutes: 15,
          },
        ]),
      },
      event: { findFirst: jest.fn().mockResolvedValue(null) },
    };
    const events: any = {
      findOccurrences: jest.fn().mockResolvedValue([
        occurrence('done', '2027-01-04T01:00:00.000Z', '2027-01-04T02:00:00.000Z'),
        occurrence('pending', '2027-01-04T03:00:00.000Z', '2027-01-04T03:30:00.000Z'),
      ]),
    };
    const scheduling: any = {
      findFreeSlots: jest.fn().mockResolvedValue([{
        startUtc: new Date('2027-01-05T01:00:00.000Z'),
        endUtc: new Date('2027-01-05T01:30:00.000Z'),
      }]),
    };
    const service = new ReviewsService(prisma, events, scheduling);

    const review: any = await service.generateForUser(USER, '2027-01-04');

    expect(review.plannedCount).toBe(3);
    expect(review.completedCount).toBe(1);
    expect(review.unfinishedCount).toBe(2);
    expect(review.estimatedMinutes).toBe(120);
    expect(review.actualMinutes).toBe(75);
    expect(review.nextDayFirstTask).toBe('整理周报');
    expect(review.source).toBe('RULE');
    expect(scheduling.findFreeSlots).toHaveBeenCalledWith(expect.objectContaining({
      startDate: '2027-01-05',
      endDate: '2027-01-05',
      durationMinutes: 30,
    }));
    expect(review.suggestions[0]).toEqual(expect.objectContaining({
      type: 'SCHEDULE_TASK',
      taskId: 'task-1',
      date: '2027-01-05',
    }));
  });

  it('客户端 upsert 不覆盖已有 AI 回顾', async () => {
    const existing: any = { id: 'review-ai', source: 'AI', aiSummary: 'AI 摘要' };
    const prisma: any = {
      user: { findUniqueOrThrow: jest.fn().mockResolvedValue(USER) },
      dailyReview: {
        findUnique: jest.fn().mockResolvedValue(existing),
        upsert: jest.fn(),
      },
    };
    const service = new ReviewsService(prisma, {} as any, {} as any);

    const result = await service.upsertFromClient(USER.id, {
      localDate: '2027-01-04',
      plannedCount: 1,
    });

    expect(result).toBe(existing);
    expect(prisma.dailyReview.upsert).not.toHaveBeenCalled();
  });

  it('默认只允许建议，禁止静默应用调整', async () => {
    const prisma: any = {
      user: { findUniqueOrThrow: jest.fn().mockResolvedValue(USER) },
    };
    const service = new ReviewsService(prisma, {} as any, {} as any);
    await expect(service.apply(USER.id, '2027-01-04')).rejects.toBeInstanceOf(ForbiddenException);
  });

  it('apply 与 undo 幂等，保存 before/after 且不会重复创建日程', async () => {
    const user = { ...USER, aiAutoAdjust: true };
    const review: any = {
      id: 'review-1',
      userId: USER.id,
      localDate: new Date('2027-01-04T00:00:00.000Z'),
      deletedAt: null,
      suggestions: [{
        type: 'SCHEDULE_TASK',
        taskId: 'task-1',
        title: '整理周报',
        date: '2099-01-06',
        durationMinutes: 30,
        startAt: '2099-01-06T01:00:00.000Z',
        endAt: '2099-01-06T01:30:00.000Z',
        reason: '测试建议',
      }],
    };
    let adjustment: any = null;
    let event: any = null;
    const prisma: any = {
      user: { findUniqueOrThrow: jest.fn().mockResolvedValue(user) },
      dailyReview: { findFirst: jest.fn().mockResolvedValue(review) },
      task: {
        findFirst: jest.fn().mockResolvedValue({
          id: 'task-1',
          title: '整理周报',
          notes: null,
          status: 'TODO',
        }),
      },
      adjustmentRecord: {
        findUnique: jest.fn().mockImplementation(() => Promise.resolve(adjustment)),
        create: jest.fn().mockImplementation(({ data }) => {
          adjustment = {
            id: 'adjustment-1',
            appliedAt: new Date('2027-01-04T14:00:00.000Z'),
            undoneAt: null,
            ...data,
          };
          return Promise.resolve(adjustment);
        }),
        update: jest.fn().mockImplementation(({ data }) => {
          adjustment = { ...adjustment, ...data };
          return Promise.resolve(adjustment);
        }),
      },
      event: {
        create: jest.fn().mockImplementation(({ data }) => {
          event = {
            id: 'event-created',
            recurrenceRule: null,
            deletedAt: null,
            ...data,
          };
          return Promise.resolve(event);
        }),
        findFirst: jest.fn().mockImplementation(() => Promise.resolve(event)),
        update: jest.fn().mockImplementation(({ data }) => {
          event = { ...event, ...data };
          return Promise.resolve(event);
        }),
      },
    };
    prisma.$transaction = jest.fn().mockImplementation((callback) => callback(prisma));
    const scheduling: any = {
      findFreeSlots: jest.fn().mockResolvedValue([{
        startUtc: new Date('2099-01-06T01:00:00.000Z'),
        endUtc: new Date('2099-01-06T01:30:00.000Z'),
      }]),
    };
    const service = new ReviewsService(prisma, {} as any, scheduling);

    const applied: any = await service.apply(USER.id, '2027-01-04');
    const repeated: any = await service.apply(USER.id, '2027-01-04');
    expect(applied.applied).toBe(true);
    expect(repeated.idempotent).toBe(true);
    expect(prisma.event.create).toHaveBeenCalledTimes(1);
    expect(adjustment.before).toEqual({ event: null });
    expect(adjustment.after.event.id).toBe('event-created');

    const undone = await service.undo(USER.id, '2027-01-04');
    const repeatedUndo = await service.undo(USER.id, '2027-01-04');
    expect(undone.undone).toBe(true);
    expect(repeatedUndo.idempotent).toBe(true);
    expect(prisma.event.update).toHaveBeenCalledTimes(1);
    expect(event.deletedAt).toBeInstanceOf(Date);
    expect(adjustment.undoBefore.event.deletedAt).toBeNull();
    expect(adjustment.undoAfter.event.deletedAt).not.toBeNull();

    const afterUndo = await service.apply(USER.id, '2027-01-04');
    expect(afterUndo.applied).toBe(false);
    expect(prisma.event.create).toHaveBeenCalledTimes(1);
  });
});

describe('reviews 增量同步', () => {
  it('使用 keyset 游标并返回 tombstone', async () => {
    const updatedAt = new Date('2027-01-04T14:00:00.000Z');
    const prisma: any = {
      dailyReview: {
        findMany: jest.fn().mockResolvedValue([
          { id: 'review-a', updatedAt, deletedAt: updatedAt },
        ]),
      },
    };
    const controller = new SyncController(prisma);
    const result = await controller.syncReviews(
      { id: USER.id, email: USER.email },
      '2027-01-03T00:00:00.000Z',
      'previous-id',
      '10',
    );
    expect(prisma.dailyReview.findMany).toHaveBeenCalledWith(expect.objectContaining({
      where: expect.objectContaining({ userId: USER.id }),
      orderBy: [{ updatedAt: 'asc' }, { id: 'asc' }],
      take: 11,
    }));
    expect(result.items[0].deletedAt).toEqual(updatedAt);
    expect(result.nextCursor).toEqual({ updatedAt: updatedAt.toISOString(), id: 'review-a' });
  });
});
