import { IsBoolean, IsOptional, IsString, IsUUID, MaxLength, MinLength } from 'class-validator';

export class ChatDto {
  @IsOptional()
  @IsUUID()
  conversationId?: string;

  /** 客户端生成的请求唯一 ID，用于幂等（网络重试不重复创建日程） */
  @IsString()
  @MinLength(8)
  @MaxLength(64)
  clientRequestId!: string;

  @IsString()
  @MinLength(1)
  @MaxLength(4000)
  message!: string;

  @IsOptional()
  @IsString()
  @MaxLength(12000)
  context?: string;

  @IsOptional()
  @IsBoolean()
  allowWrites?: boolean;
}
