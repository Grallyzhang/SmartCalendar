import { BadRequestException } from '@nestjs/common';
import { TasksService } from '../src/modules/tasks/tasks.service';

describe('TasksService 标签关联', () => {
  it('事务内恢复软删关联、移除失效关联并创建新关联', async () => {
    const tx: any = {
      task: { update: jest.fn().mockResolvedValue({ id: 'task-1' }) },
      taskTag: {
        findMany: jest.fn().mockResolvedValue([
          { id: 'link-a', tagId: 'tag-a', deletedAt: new Date('2026-01-01') },
          { id: 'link-b', tagId: 'tag-b', deletedAt: null },
        ]),
        updateMany: jest.fn().mockResolvedValue({ count: 1 }),
        update: jest.fn().mockResolvedValue({}),
        create: jest.fn().mockResolvedValue({}),
      },
    };
    const prisma: any = {
      task: { findFirst: jest.fn().mockResolvedValue({ id: 'task-1', userId: 'user-1' }) },
      tag: { findMany: jest.fn().mockResolvedValue([{ id: 'tag-a' }, { id: 'tag-c' }]) },
      $transaction: jest.fn().mockImplementation((callback: any) => callback(tx)),
    };
    const service = new TasksService(prisma);

    await service.update('user-1', 'task-1', { tagIds: ['tag-a', 'tag-c'] });

    expect(tx.taskTag.updateMany).toHaveBeenCalledWith({
      where: { id: { in: ['link-b'] } },
      data: { deletedAt: expect.any(Date) },
    });
    expect(tx.taskTag.update).toHaveBeenCalledWith({
      where: { id: 'link-a' },
      data: { deletedAt: null },
    });
    expect(tx.taskTag.create).toHaveBeenCalledWith({
      data: { userId: 'user-1', taskId: 'task-1', tagId: 'tag-c' },
    });
  });

  it('拒绝关联其他用户或已删除的标签', async () => {
    const prisma: any = {
      task: { findFirst: jest.fn().mockResolvedValue({ id: 'task-1', userId: 'user-1' }) },
      tag: { findMany: jest.fn().mockResolvedValue([]) },
      $transaction: jest.fn(),
    };
    const service = new TasksService(prisma);

    await expect(
      service.update('user-1', 'task-1', { tagIds: ['another-users-tag'] }),
    ).rejects.toBeInstanceOf(BadRequestException);
    expect(prisma.$transaction).not.toHaveBeenCalled();
  });
});
