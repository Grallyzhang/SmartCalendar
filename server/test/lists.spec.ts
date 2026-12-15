import { ListsService } from '../src/modules/lists/lists.service';

const DEFAULT_LISTS = ['个人备忘', '购物清单', '锻炼计划'];

describe('ListsService', () => {
  it('重复获取清单时只补齐缺失的默认清单', async () => {
    const tx: any = {
      taskList: {
        findMany: jest
          .fn()
          .mockResolvedValueOnce([])
          .mockResolvedValueOnce(DEFAULT_LISTS.map((name) => ({ name }))),
        createMany: jest.fn().mockResolvedValue({ count: 3 }),
      },
    };
    const prisma: any = {
      $transaction: jest.fn().mockImplementation((callback: any) => callback(tx)),
      taskList: { findMany: jest.fn().mockResolvedValue([]) },
    };
    const service = new ListsService(prisma);

    await service.list('user-1');
    await service.list('user-1');

    expect(tx.taskList.createMany).toHaveBeenCalledTimes(1);
    expect(tx.taskList.createMany).toHaveBeenCalledWith({
      data: DEFAULT_LISTS.map((name, sortOrder) => ({ userId: 'user-1', name, sortOrder })),
    });
  });

  it('通过 archivedAt null 恢复已归档清单', async () => {
    const prisma: any = {
      taskList: {
        findFirst: jest.fn().mockResolvedValue({ id: 'list-1', userId: 'user-1' }),
        update: jest.fn().mockImplementation(({ data }: any) => Promise.resolve(data)),
      },
    };
    const service = new ListsService(prisma);

    await service.update('user-1', 'list-1', { archivedAt: null });

    expect(prisma.taskList.update).toHaveBeenCalledWith({
      where: { id: 'list-1' },
      data: expect.objectContaining({ archivedAt: null }),
    });
  });
});
