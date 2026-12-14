import { BadRequestException } from '@nestjs/common';
import { DateTime } from 'luxon';

const WALL_CLOCK_FORMAT = 'yyyy-MM-dd HH:mm:ss';

export function assertValidTimezone(timezone: string): string {
  const dt = DateTime.now().setZone(timezone);
  if (!dt.isValid) {
    throw new BadRequestException(`无效时区: ${timezone}`);
  }
  return timezone;
}

/**
 * 模型/客户端传入的本地墙钟时间（如 2026-12-11T15:00:00 或 2026-12-11 15:00:00）
 * 按用户时区转换为 UTC Date。
 */
export function localToUtc(local: string, timezone: string): Date {
  const normalized = local.replace('T', ' ').trim();
  const dt = DateTime.fromFormat(normalized, WALL_CLOCK_FORMAT, { zone: timezone });
  const isoDt = dt.isValid ? dt : DateTime.fromISO(local, { zone: timezone });
  const result = isoDt.isValid ? isoDt : dt;
  if (!result.isValid) {
    throw new BadRequestException(`无法解析时间: ${local}`);
  }
  return result.toUTC().toJSDate();
}

export function utcToLocalWallClock(date: Date, timezone: string): string {
  return DateTime.fromJSDate(date).setZone(timezone).toFormat(WALL_CLOCK_FORMAT);
}

export function utcToLocalIso(date: Date, timezone: string): string {
  return DateTime.fromJSDate(date).setZone(timezone).toISO() ?? date.toISOString();
}

/** 当地某天的零点（UTC Date） */
export function localDayStart(dateStr: string, timezone: string): DateTime {
  const dt = DateTime.fromISO(dateStr, { zone: timezone }).startOf('day');
  if (!dt.isValid) {
    throw new BadRequestException(`无法解析日期: ${dateStr}`);
  }
  return dt;
}

export function nowUtc(): Date {
  return new Date();
}

export function addMinutes(date: Date, minutes: number): Date {
  return new Date(date.getTime() + minutes * 60_000);
}
