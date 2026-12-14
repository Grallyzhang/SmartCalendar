import { localToUtc, utcToLocalWallClock } from '../src/utils/time';

describe('时区转换', () => {
  it('Asia/Shanghai 本地 15:00 应转为 UTC 07:00', () => {
    const utc = localToUtc('2026-12-11T15:00:00', 'Asia/Shanghai');
    expect(utc.toISOString()).toBe('2026-12-11T07:00:00.000Z');
  });

  it('支持空格分隔的墙钟格式', () => {
    const utc = localToUtc('2026-12-11 15:00:00', 'Asia/Shanghai');
    expect(utc.toISOString()).toBe('2026-12-11T07:00:00.000Z');
  });

  it('UTC 转回本地墙钟', () => {
    const local = utcToLocalWallClock(new Date('2026-12-11T07:00:00.000Z'), 'Asia/Shanghai');
    expect(local).toBe('2026-12-11 15:00:00');
  });

  it('无效时间抛出异常', () => {
    expect(() => localToUtc('not-a-date', 'Asia/Shanghai')).toThrow();
  });

  it('跨时区转换一致', () => {
    const utc = localToUtc('2026-12-11T15:00:00', 'America/New_York');
    expect(utcToLocalWallClock(utc, 'America/New_York')).toBe('2026-12-11 15:00:00');
  });
});
