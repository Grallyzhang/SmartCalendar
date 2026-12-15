import { Body, Controller, Get, Param, Post, Put, Query, UseGuards } from '@nestjs/common';
import { AuthUser, CurrentUser } from '../../common/decorators/current-user.decorator';
import { JwtAuthGuard } from '../../common/guards/jwt-auth.guard';
import { UpsertReviewDto } from './dto/upsert-review.dto';
import { ReviewsService } from './reviews.service';

@UseGuards(JwtAuthGuard)
@Controller('reviews')
export class ReviewsController {
  constructor(private readonly reviews: ReviewsService) {}

  @Get()
  getByQuery(@CurrentUser() user: AuthUser, @Query('date') date?: string) {
    return this.reviews.getByDate(user.id, date);
  }

  @Get('today')
  getToday(@CurrentUser() user: AuthUser) {
    return this.reviews.getToday(user.id);
  }

  @Get(':date')
  getByDate(@CurrentUser() user: AuthUser, @Param('date') date: string) {
    return this.reviews.getByDate(user.id, date);
  }

  @Post()
  upsert(@CurrentUser() user: AuthUser, @Body() dto: UpsertReviewDto) {
    return this.reviews.upsertFromClient(user.id, dto);
  }

  @Put()
  put(@CurrentUser() user: AuthUser, @Body() dto: UpsertReviewDto) {
    return this.reviews.upsertFromClient(user.id, dto);
  }

  @Put(':date')
  putForDate(
    @CurrentUser() user: AuthUser,
    @Param('date') date: string,
    @Body() dto: UpsertReviewDto,
  ) {
    return this.reviews.upsertFromClient(user.id, dto, date);
  }

  @Post(':date/apply')
  apply(@CurrentUser() user: AuthUser, @Param('date') date: string) {
    return this.reviews.apply(user.id, date);
  }

  @Post(':date/undo')
  undo(@CurrentUser() user: AuthUser, @Param('date') date: string) {
    return this.reviews.undo(user.id, date);
  }
}
