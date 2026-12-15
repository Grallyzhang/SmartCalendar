import { IsBoolean, IsInt, IsOptional, IsString, Max, MaxLength, Min, MinLength } from 'class-validator';

export class UpdateProfileDto {
  @IsOptional()
  @IsString()
  @MaxLength(50)
  displayName?: string;

  @IsOptional()
  @IsString()
  @MinLength(1)
  timezone?: string;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(1439)
  workdayStartMinutes?: number;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(1440)
  workdayEndMinutes?: number;

  /** 用户本地每日回顾时间，默认 21:30（1290 分钟） */
  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(1439)
  dailyReviewTimeMinutes?: number;

  @IsOptional()
  @IsBoolean()
  aiAutoAdjust?: boolean;
}
