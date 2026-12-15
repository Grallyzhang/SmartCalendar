import { SchedulingService } from '../src/modules/ai/scheduling/scheduling.service';
import { EventsService } from '../src/modules/events/events.service';
import { expandEventOccurrences, normalizeRecurrenceRule } from '../src/modules/events/recurrence';

const USER: any = {
  id: 'user-1',
  timezone: 'Asia/Shanghai',
  workdayStartMinutes: 540,
  workdayEndMinutes: 1080,
};

function recurringEvent(overrides: any = {}): any {
  return {
    id: 'event-mwf',
    userId: USER.id,
    title: '每周一三五例会',
    startAt: new Date('2027-01-04T01:00:00.000Z'),
    endAt: new Date('2027-01-04T02:00:00.000Z'),
    timeZone: 'Asia/Shanghai',
    recurrenceRule: 'FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT=6',
    isAllDay: false,
    deletedAt: null,
    ...overrides,
  };
}

describe('重复日程展开与 AI 避让', () => {
  it('展开每周一三五实例并遵守 COUNT', () => {
    const occurrences = expandEventOccurrences(
      recurringEvent(),
      new Date('2027-01-03T16:00:00.000Z'),
      new Date('2027-01-17T16:00:00.000Z'),
    );
    expect(occurrences.map((item) => item.instanceStartAt.toISOString())).toEqual([
      '2027-01-04T01:00:00.000Z',
      '2027-01-06T01:00:00.000Z',
      '2027-01-08T01:00:00.000Z',
      '2027-01-11T01:00:00.000Z',
      '2027-01-13T01:00:00.000Z',
      '2027-01-15T01:00:00.000Z',
    ]);
  });

  it('findBusyIntervals 与 AI 找空档都把重复实例视为固定占用', async () => {
    const event = recurringEvent();
    const prisma: any = {
      event: { findMany: jest.fn().mockResolvedValue([event]) },
    };
    const events = new EventsService(prisma);
    const scheduling = new SchedulingService(prisma, events);
    const monday = new Date('2027-01-03T16:00:00.000Z');
    const saturday = new Date('2027-01-08T16:00:00.000Z');

    const busy = await events.findBusyIntervals(USER.id, monday, saturday);
    expect(busy.map((item) => item.startAt.toISOString())).toEqual([
      '2027-01-04T01:00:00.000Z',
      '2027-01-06T01:00:00.000Z',
      '2027-01-08T01:00:00.000Z',
    ]);

    const slots = await scheduling.findFreeSlots({
      user: USER,
      startDate: '2027-01-04',
      endDate: '2027-01-04',
      durationMinutes: 60,
      maxResults: 1,
    });
    expect(slots[0].startUtc.toISOString()).toBe('2027-01-04T02:00:00.000Z');
  });

  it('DAILY 支持 INTERVAL 与本地日期 UNTIL 的包含边界', () => {
    const event = recurringEvent({
      startAt: new Date('2027-01-01T01:00:00.000Z'),
      endAt: new Date('2027-01-01T01:30:00.000Z'),
      recurrenceRule: 'FREQ=DAILY;INTERVAL=2;UNTIL=20270105',
    });
    const occurrences = expandEventOccurrences(
      event,
      new Date('2026-12-31T16:00:00.000Z'),
      new Date('2027-01-06T16:00:00.000Z'),
    );
    expect(occurrences.map((item) => item.startAt.toISOString())).toEqual([
      '2027-01-01T01:00:00.000Z',
      '2027-01-03T01:00:00.000Z',
      '2027-01-05T01:00:00.000Z',
    ]);
  });

  it('规范化规则并拒绝不支持的频率', () => {
    expect(normalizeRecurrenceRule('RRULE:freq=weekly;interval=2;byday=MO,FR')).toBe(
      'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,FR',
    );
    expect(() => normalizeRecurrenceRule('FREQ=MONTHLY')).toThrow();
  });
});
