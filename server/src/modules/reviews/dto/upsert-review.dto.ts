import {
  IsArray,
  IsDateString,
  IsInt,
  IsOptional,
  IsString,
  Matches,
  Max,
  MaxLength,
  Min,
} from 'class-validator';

export class UpsertReviewDto {
  @IsOptional()
  @Matches(/^\d{4}-\d{2}-\d{2}$/)
  localDate?: string;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(100000)
  plannedCount?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(100000)
  completedCount?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(100000)
  unfinishedCount?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(100000)
  deferredCount?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(10000000)
  estimatedMinutes?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(10000000)
  actualMinutes?: number;

  @IsOptional()
  @IsString()
  @MaxLength(100)
  actualTimeBasis?: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  nextDayFirstTask?: string | null;

  @IsOptional()
  @IsString()
  @MaxLength(4000)
  advice?: string;

  @IsOptional()
  @IsArray()
  suggestions?: unknown[];

  @IsOptional()
  @IsDateString()
  generatedAt?: string;
}
