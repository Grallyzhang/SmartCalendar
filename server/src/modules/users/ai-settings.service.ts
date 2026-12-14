import { BadRequestException, Injectable } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { User } from '@prisma/client';
import {
  createCipheriv,
  createDecipheriv,
  createHash,
  randomBytes,
} from 'crypto';
import { PrismaService } from '../../prisma/prisma.service';
import { UpdateAiConfigDto } from './dto/update-ai-config.dto';

export interface EffectiveAiConfig {
  apiKey: string;
  baseUrl: string;
  model: string;
}

@Injectable()
export class AiSettingsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly config: ConfigService,
  ) {}

  async getPublicConfig(userId: string) {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });
    return {
      baseUrl: user.aiBaseUrl ?? this.config.get<string>('AI_BASE_URL') ?? 'https://api.deepseek.com/v1',
      model: user.aiModel ?? this.config.get<string>('AI_MODEL') ?? 'deepseek-chat',
      hasApiKey: !!user.aiApiKeyEncrypted || !!this.config.get<string>('AI_API_KEY'),
      isPersonal: !!user.aiApiKeyEncrypted,
    };
  }

  async updateConfig(userId: string, dto: UpdateAiConfigDto) {
    if (dto.baseUrl !== undefined) {
      const raw = dto.baseUrl.trim();
      let url: URL;
      try {
        url = new URL(raw);
      } catch {
        throw new BadRequestException('Base URL 不是有效地址');
      }
      if (!['http:', 'https:'].includes(url.protocol)) {
        throw new BadRequestException('Base URL 只支持 http/https');
      }
    }
    if (dto.apiKey !== undefined && dto.apiKey.length > 500) {
      throw new BadRequestException('API Key 过长');
    }

    await this.prisma.user.update({
      where: { id: userId },
      data: {
        aiBaseUrl: dto.baseUrl === undefined ? undefined : dto.baseUrl.trim().replace(/\/+$/, ''),
        aiModel: dto.model === undefined ? undefined : dto.model.trim(),
        aiApiKeyEncrypted:
          dto.apiKey === undefined
            ? undefined
            : dto.apiKey.trim() === ''
              ? null
              : this.encrypt(dto.apiKey.trim()),
      },
    });
    return this.getPublicConfig(userId);
  }

  /** 用户配置优先，未配置时回退到服务端环境变量 */
  resolveEffectiveConfig(user: User): EffectiveAiConfig | null {
    const envKey = this.config.get<string>('AI_API_KEY');
    const apiKey = user.aiApiKeyEncrypted ? this.decrypt(user.aiApiKeyEncrypted) : envKey;
    if (!apiKey) return null;
    return {
      apiKey,
      baseUrl: user.aiBaseUrl ?? this.config.get<string>('AI_BASE_URL') ?? 'https://api.deepseek.com/v1',
      model: user.aiModel ?? this.config.get<string>('AI_MODEL') ?? 'deepseek-chat',
    };
  }

  private encrypt(plainText: string): string {
    const iv = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', this.encryptionKey(), iv);
    const encrypted = Buffer.concat([cipher.update(plainText, 'utf8'), cipher.final()]);
    const tag = cipher.getAuthTag();
    return [iv, tag, encrypted].map((part) => part.toString('base64url')).join('.');
  }

  private decrypt(payload: string): string {
    try {
      const [ivText, tagText, encryptedText] = payload.split('.');
      const decipher = createDecipheriv('aes-256-gcm', this.encryptionKey(), Buffer.from(ivText, 'base64url'));
      decipher.setAuthTag(Buffer.from(tagText, 'base64url'));
      return Buffer.concat([
        decipher.update(Buffer.from(encryptedText, 'base64url')),
        decipher.final(),
      ]).toString('utf8');
    } catch {
      throw new BadRequestException('已保存的 API Key 无法解密，请在设置页重新输入');
    }
  }

  private encryptionKey(): Buffer {
    // 复用服务端刷新令牌密钥派生加密密钥，避免新增部署配置。
    const secret = this.config.get<string>('JWT_REFRESH_SECRET');
    if (!secret) throw new Error('缺少 JWT_REFRESH_SECRET，无法加密保存 API Key');
    return createHash('sha256').update(`smart-calendar-ai:${secret}`).digest();
  }
}
