import { Module } from '@nestjs/common';
import { AiSettingsService } from './ai-settings.service';
import { UsersController } from './users.controller';

@Module({
  controllers: [UsersController],
  providers: [AiSettingsService],
  exports: [AiSettingsService],
})
export class UsersModule {}
