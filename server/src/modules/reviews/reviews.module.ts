import { Module } from '@nestjs/common';
import { AiModule } from '../ai/ai.module';
import { EventsModule } from '../events/events.module';
import { ReviewsController } from './reviews.controller';
import { ReviewsScheduler } from './reviews.scheduler';
import { ReviewsService } from './reviews.service';

@Module({
  imports: [EventsModule, AiModule],
  controllers: [ReviewsController],
  providers: [ReviewsService, ReviewsScheduler],
  exports: [ReviewsService],
})
export class ReviewsModule {}
