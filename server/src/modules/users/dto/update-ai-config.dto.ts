import { IsBoolean, IsOptional, IsString, MaxLength, MinLength } from 'class-validator';

export class UpdateAiConfigDto {
  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(300)
  baseUrl?: string;

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(100)
  model?: string;

  /** 不传表示保留原 Key；传空字符串表示清除 */
  @IsOptional()
  @IsString()
  @MaxLength(500)
  apiKey?: string;
}
