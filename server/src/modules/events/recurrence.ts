import { BadRequestException } from '@nestjs/common';
import { ValidateBy, ValidationOptions } from 'class-validator';
import { DateTime } from 'luxon';

const WEEKDAYS: Record<string, number> = {
  MO: 1,
  TU: 2,
  WE: 3,
  TH: 4,
  FR: 5,
  SA: 6,
  SU: 7,
};

export interface RecurrenceRule {
  frequency: 'DAILY' | 'WEEKLY';
  interval: number;
  byDay: number[];
  count?: number;
  until?: string;
}

export interface RecurringEventLike {
  startAt: Date;
  endAt: Date;
  timeZone: string;
  recurrenceRule?: string | null;
}

export type EventOccurrence<T extends RecurringEventLike> = T & {
  instanceStartAt: Date;
};

export function IsRecurrenceRule(validationOptions?: ValidationOptions) {
  return ValidateBy({
    name: 'isRecurrenceRule',
    validator: {
      validate(value: unknown) {
        if (typeof value !== 'string') return false;
        try {
          parseRecurrenceRule(value);
          return true;
        } catch {
          return false;
        }
      },
      defaultMessage() {
        return 'recurrenceRule 仅支持 FREQ=DAILY/WEEKLY、INTERVAL、BYDAY、COUNT 和 UNTIL';
      },
    },
  }, validationOptions);
}

export function parseRecurrenceRule(value: string): RecurrenceRule {
  if (typeof value !== 'string' || !value.trim()) {
    throw new BadRequestException('重复规则不能为空');
  }
  const normalized = value.trim().toUpperCase().replace(/^RRULE:/, '');
  const entries = normalized.split(';');
  const values = new Map<string, string>();
  for (const entry of entries) {
    const [key, val, ...rest] = entry.split('=');
    if (!key || !val || rest.length > 0 || values.has(key)) {
      throw new BadRequestException('无效的 RRULE 重复规则');
    }
    values.set(key, val);
  }
  for (const key of values.keys()) {
    if (!['FREQ', 'INTERVAL', 'BYDAY', 'COUNT', 'UNTIL'].includes(key)) {
      throw new BadRequestException(`不支持的 RRULE 属性: ${key}`);
    }
  }

  const frequency = values.get('FREQ');
  if (frequency !== 'DAILY' && frequency !== 'WEEKLY') {
    throw new BadRequestException('首版仅支持 FREQ=DAILY 或 WEEKLY');
  }
  const interval = parseInteger(values.get('INTERVAL'), 1, 365, 1, 'INTERVAL');
  const countValue = values.get('COUNT');
  const count = countValue === undefined
    ? undefined
    : parseInteger(countValue, 1, 10000, 1, 'COUNT');

  const byDayValue = values.get('BYDAY');
  if (byDayValue && frequency !== 'WEEKLY') {
    throw new BadRequestException('BYDAY 仅支持 WEEKLY 重复规则');
  }
  const byDay = byDayValue
    ? [...new Set(byDayValue.split(',').map((day) => {
        const weekday = WEEKDAYS[day];
        if (!weekday) throw new BadRequestException('BYDAY 仅支持 MO 至 SU');
        return weekday;
      }))].sort((a, b) => a - b)
    : [];

  const until = values.get('UNTIL');
  if (until) parseUntil(until, 'UTC');
  return { frequency, interval, byDay, count, until };
}

export function normalizeRecurrenceRule(value: string): string {
  const rule = parseRecurrenceRule(value);
  const parts = [`FREQ=${rule.frequency}`];
  if (rule.interval !== 1) parts.push(`INTERVAL=${rule.interval}`);
  if (rule.byDay.length) {
    const names = Object.entries(WEEKDAYS);
    parts.push(`BYDAY=${rule.byDay.map((day) => names.find(([, value]) => value === day)?.[0]).join(',')}`);
  }
  if (rule.count !== undefined) parts.push(`COUNT=${rule.count}`);
  if (rule.until) parts.push(`UNTIL=${rule.until}`);
  return parts.join(';');
}

export function expandEventOccurrences<T extends RecurringEventLike>(
  event: T,
  rangeStart: Date,
  rangeEnd: Date,
): EventOccurrence<T>[] {
  const durationMs = event.endAt.getTime() - event.startAt.getTime();
  if (durationMs <= 0 || rangeEnd <= rangeStart) return [];
  if (!event.recurrenceRule) {
    return event.startAt < rangeEnd && event.endAt > rangeStart
      ? [{ ...event, instanceStartAt: event.startAt }]
      : [];
  }

  const rule = parseRecurrenceRule(event.recurrenceRule);
  const zone = event.timeZone || 'UTC';
  const start: DateTime = DateTime.fromJSDate(event.startAt).setZone(zone);
  const startBoundary: DateTime = DateTime.fromJSDate(rangeStart).setZone(zone);
  const endBoundary: DateTime = DateTime.fromJSDate(rangeEnd).setZone(zone);
  if (!start.isValid || !startBoundary.isValid || !endBoundary.isValid) return [];

  const untilMs = rule.until ? parseUntil(rule.until, zone).toMillis() : Number.POSITIVE_INFINITY;
  const selectedWeekdays = rule.byDay.length ? rule.byDay : [start.weekday];
  const baseWeek: DateTime = start.startOf('week');
  let cursor: DateTime = start;

  // 没有 COUNT 时可以安全跳过范围之前的完整周期；有 COUNT 时需从头计数。
  if (rule.count === undefined) {
    if (rule.frequency === 'DAILY') {
      const days = Math.floor(startBoundary.startOf('day').diff(start.startOf('day'), 'days').days);
      const steps = Math.floor(days / rule.interval);
      if (steps > 0) cursor = start.plus({ days: steps * rule.interval });
    } else {
      const weeks = Math.floor(startBoundary.startOf('week').diff(baseWeek, 'weeks').weeks);
      const alignedWeeks = Math.floor(weeks / rule.interval) * rule.interval;
      if (alignedWeeks > 0) {
        cursor = withTimeOfDay(baseWeek.plus({ weeks: alignedWeeks }), start);
      }
    }
  }

  const occurrences: EventOccurrence<T>[] = [];
  let occurrenceCount = 0;
  let scannedDays = 0;
  while (cursor < endBoundary && cursor.toMillis() <= untilMs && scannedDays <= 100000) {
    const matches = rule.frequency === 'DAILY'
      || (selectedWeekdays.includes(cursor.weekday)
        && Math.floor(cursor.startOf('week').diff(baseWeek, 'weeks').weeks) % rule.interval === 0);
    if (matches && cursor >= start) {
      occurrenceCount += 1;
      if (rule.count !== undefined && occurrenceCount > rule.count) break;
      const occurrenceEnd = cursor.plus({ milliseconds: durationMs });
      if (cursor < endBoundary && occurrenceEnd > startBoundary) {
        occurrences.push({
          ...event,
          startAt: cursor.toUTC().toJSDate(),
          endAt: occurrenceEnd.toUTC().toJSDate(),
          instanceStartAt: cursor.toUTC().toJSDate(),
        });
      }
    }
    if (rule.count !== undefined && occurrenceCount >= rule.count) break;
    const next = rule.frequency === 'DAILY'
      ? cursor.plus({ days: rule.interval })
      : cursor.plus({ days: 1 });
    scannedDays += next.diff(cursor, 'days').days;
    cursor = next;
  }
  return occurrences;
}

function withTimeOfDay(day: DateTime, time: DateTime): DateTime {
  return day.set({
    hour: time.hour,
    minute: time.minute,
    second: time.second,
    millisecond: time.millisecond,
  });
}

function parseInteger(
  value: string | undefined,
  min: number,
  max: number,
  fallback: number,
  name: string,
): number {
  if (value === undefined) return fallback;
  if (!/^\d+$/.test(value)) throw new BadRequestException(`${name} 必须是正整数`);
  const parsed = Number(value);
  if (parsed < min || parsed > max) {
    throw new BadRequestException(`${name} 必须在 ${min} 至 ${max} 之间`);
  }
  return parsed;
}

function parseUntil(value: string, zone: string): DateTime {
  let result: DateTime;
  if (/^\d{8}$/.test(value)) {
    result = DateTime.fromFormat(value, 'yyyyMMdd', { zone }).endOf('day');
  } else if (/^\d{8}T\d{6}Z$/.test(value)) {
    result = DateTime.fromFormat(value, "yyyyMMdd'T'HHmmss'Z'", { zone: 'UTC' });
  } else {
    result = DateTime.fromISO(value, { zone, setZone: true });
  }
  if (!result.isValid) throw new BadRequestException('UNTIL 必须是 YYYYMMDD、UTC 基本格式或 ISO 日期时间');
  return result;
}
