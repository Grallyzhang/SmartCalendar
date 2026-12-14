import { Injectable } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { User } from '@prisma/client';
import OpenAI from 'openai';
import { AiSettingsService } from '../users/ai-settings.service';

@Injectable()
export class OpenAiClientService {
  constructor(
    private readonly config: ConfigService,
    private readonly settings: AiSettingsService,
  ) {}

  isConfigured(user: User): boolean {
    return this.settings.resolveEffectiveConfig(user) !== null;
  }

  get timeoutMs(): number {
    return parseInt(this.config.get<string>('AI_TIMEOUT_MS') ?? '45000', 10);
  }

  get maxToolRounds(): number {
    return parseInt(this.config.get<string>('AI_MAX_TOOL_ROUNDS') ?? '6', 10);
  }

  /** 每次按当前用户配置创建客户端，避免不同账号之间串用 Key */
  createForUser(user: User): { client: OpenAI; model: string } {
    const resolved = this.settings.resolveEffectiveConfig(user);
    if (!resolved) throw new Error('AI 尚未配置');
    return {
      client: new OpenAI({
        apiKey: resolved.apiKey,
        baseURL: resolved.baseUrl,
        timeout: this.timeoutMs,
        maxRetries: 1,
      }),
      model: resolved.model,
    };
  }
}
