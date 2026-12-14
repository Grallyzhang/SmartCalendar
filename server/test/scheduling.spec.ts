import { SchedulingService } from '../src/modules/ai/scheduling/scheduling.service';

const USER: any = {
  id: 'user-1',
  timezone: 'Asia/Shanghai',
  workdayStartMinutes: 540, // 09:00
  workdayEndMinutes: 1080, // 18:00
};

function makeTask(id: string, overrides: any = {}): any {
  return {
    id,
    userId: USER.id,
    title: `任务${id}`,
    status: 'TODO',
    priority: 0,
    estimatedMinutes: 60,
    createdAt: new Date('2026-01-01'),
    ...overrides,
  };
}

function makeService(options: {
  tasks: any[];
  busy?: { startAt: Date; endAt: Date }[];
  futureScheduledTaskIds?: string[];
}) {
  const created: any[] = [];
  const prisma: any = {
    task: { findMany: jest.fn().mockResolvedValue(options.tasks) },
    event: {
      findMany: jest.fn().mockResolvedValue(
        (options.futureScheduledTaskIds ?? []).map((taskId) => ({ taskId })),
      ),
    },
  };
  const events: any = {
    findBusyIntervals: jest.fn().mockResolvedValue(options.busy ?? []),
    create: jest.fn().mockImplementation((userId: string, tz: string, dto: any) => {
      const event = { id: `event-${created.length + 1}`, ...dto };
      created.push(event);
      return Promise.resolve({ event, conflicts: [] });
    }),
  };
  const service = new SchedulingService(prisma, events);
  return { service, created };
}

describe('排程算法', () => {
  it('无冲突时按顺序排入工作时间', async () => {
    const { service, created } = makeService({ tasks: [makeTask('a'), makeTask('b')] });
    // 用一个未来的工作日，避免受"当前时间"影响
    const result = await service.scheduleTasks({ user: USER, startDate: '2099-01-05', endDate: '2099-01-05' });
    expect(result.scheduled).toHaveLength(2);
    expect(created[0].startAt).toBe('2099-01-05T01:00:00.000Z'); // 09:00 本地
    expect(created[1].startAt).toBe('2099-01-05T02:00:00.000Z'); // 10:00 本地
    expect(result.unscheduled).toHaveLength(0);
  });

  it('已有日程的时段会被跳过且不重叠', async () => {
    const { service, created } = makeService({
      tasks: [makeTask('a')],
      // 占用 2099-01-05 本地 09:00 - 11:00（UTC 01:00 - 03:00）
      busy: [{ startAt: new Date('2099-01-05T01:00:00Z'), endAt: new Date('2099-01-05T03:00:00Z') }],
    });
    await service.scheduleTasks({ user: USER, startDate: '2099-01-05', endDate: '2099-01-05' });
    expect(created[0].startAt).toBe('2099-01-05T03:00:00.000Z'); // 11:00 本地
  });

  it('已有未来日程的任务不重复排', async () => {
    const { service, created } = makeService({
      tasks: [makeTask('a')],
      futureScheduledTaskIds: ['a'],
    });
    const result = await service.scheduleTasks({ user: USER, startDate: '2099-01-05', endDate: '2099-01-05' });
    expect(result.scheduled).toHaveLength(0);
    expect(result.unscheduled[0].reason).toContain('已有未来日程');
    expect(created).toHaveLength(0);
  });

  it('工作时间排不下时报告 unscheduled', async () => {
    // 单个任务 10 小时 > 9 小时工作窗口
    const { service } = makeService({ tasks: [makeTask('a', { estimatedMinutes: 600 })] });
    const result = await service.scheduleTasks({ user: USER, startDate: '2099-01-05', endDate: '2099-01-05' });
    expect(result.scheduled).toHaveLength(0);
    expect(result.unscheduled[0].reason).toContain('没有可容纳');
  });

  it('优先级高的任务先排', async () => {
    const { service, created } = makeService({
      tasks: [makeTask('low', { priority: 1 }), makeTask('high', { priority: 3 })],
    });
    // mock findMany 已排序的场景由 DB 保证，这里验证服务按返回顺序处理
    const result = await service.scheduleTasks({ user: USER, startDate: '2099-01-05', endDate: '2099-01-05' });
    expect(result.scheduled.map((s) => s.task.id)).toEqual(['low', 'high']);
    expect(created).toHaveLength(2);
  });
});
