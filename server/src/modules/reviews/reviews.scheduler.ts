import { Injectable, Logger } from '@nestjs/common';
import { Cron, CronExpression } from '@nestjs/schedule';
import { DateTime } from 'luxon';
import { PrismaService } from '../../prisma/prisma.service';
import { ReviewsService } from './reviews.service';

@Injectable()
export class ReviewsScheduler {
  private readonly logger = new Logger(ReviewsScheduler.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly reviews: ReviewsService,
  ) {}

  @Cron(CronExpression.EVERY_MINUTE)
  async generateScheduledReviews() {
    const users = await this.prisma.user.findMany();
    for (const user of users) {
      const now = DateTime.now().setZone(user.timezone);
      if (now.hour * 60 + now.minute !== user.dailyReviewTimeMinutes) continue;
      try {
        await this.reviews.generateForUser(user, now.toFormat('yyyy-MM-dd'));
      } catch (error) {
        this.logger.error(
          `生成用户 ${user.id} 的每日回顾失败: ${error instanceof Error ? error.message : '未知错误'}`,
        );
      }
    }
  }
}
