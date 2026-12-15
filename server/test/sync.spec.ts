import { SyncController } from '../src/modules/sync/sync.controller';

describe('SyncController M3 实体', () => {
  it('清单同步使用相同 keyset 游标并返回 tombstone', async () => {
    const updatedAt = new Date('2026-12-14T00:00:00.000Z');
    const prisma: any = {
      taskList: {
        findMany: jest.fn().mockResolvedValue([
          { id: 'list-a', updatedAt, deletedAt: updatedAt },
          { id: 'list-b', updatedAt, deletedAt: null },
        ]),
      },
    };
    const controller = new SyncController(prisma);

    const result = await controller.syncLists(
      { id: 'user-1', email: 'user@example.com' },
      '2026-12-13T00:00:00.000Z',
      'previous-id',
      '1',
    );

    expect(prisma.taskList.findMany).toHaveBeenCalledWith({
      where: {
        userId: 'user-1',
        OR: [
          { updatedAt: { gt: new Date('2026-12-13T00:00:00.000Z') } },
          {
            updatedAt: new Date('2026-12-13T00:00:00.000Z'),
            id: { gt: 'previous-id' },
          },
        ],
      },
      orderBy: [{ updatedAt: 'asc' }, { id: 'asc' }],
      take: 2,
    });
    expect(result.hasMore).toBe(true);
    expect(result.items[0].deletedAt).toEqual(updatedAt);
    expect(result.nextCursor).toEqual({ updatedAt: updatedAt.toISOString(), id: 'list-a' });
  });
});
