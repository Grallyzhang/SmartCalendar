import { BadRequestException, Body, Controller, Get, Patch, UseGuards } from '@nestjs/common';
import { AuthUser, CurrentUser } from '../../common/decorators/current-user.decorator';
import { JwtAuthGuard } from '../../common/guards/jwt-auth.guard';
import { PrismaService } from '../../prisma/prisma.service';
import { assertValidTimezone } from '../../utils/time';
import { AiSettingsService } from './ai-settings.service';
import { UpdateAiConfigDto } from './dto/update-ai-config.dto';
import { UpdateProfileDto } from './dto/update-profile.dto';

@UseGuards(JwtAuthGuard)
@Controller('users')
export class UsersController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly aiSettings: AiSettingsService,
  ) {}

  @Get('me/ai-config')
  getAiConfig(@CurrentUser() user: AuthUser) {
    return this.aiSettings.getPublicConfig(user.id);
  }

  @Patch('me/ai-config')
  updateAiConfig(@CurrentUser() user: AuthUser, @Body() dto: UpdateAiConfigDto) {
    return this.aiSettings.updateConfig(user.id, dto);
  }

  @Patch('me')
  async updateProfile(@CurrentUser() user: AuthUser, @Body() dto: UpdateProfileDto) {
    if (dto.timezone) {
      assertValidTimezone(dto.timezone);
    }
    if (
      dto.workdayStartMinutes !== undefined &&
      dto.workdayEndMinutes !== undefined &&
      dto.workdayStartMinutes >= dto.workdayEndMinutes
    ) {
      throw new BadRequestException('工作开始时间必须早于结束时间');
    }
    return this.prisma.user.update({
      where: { id: user.id },
      data: dto,
      select: {
        id: true,
        email: true,
        displayName: true,
        timezone: true,
        workdayStartMinutes: true,
        workdayEndMinutes: true,
        dailyReviewTimeMinutes: true,
        aiAutoAdjust: true,
      },
    });
  }
}
