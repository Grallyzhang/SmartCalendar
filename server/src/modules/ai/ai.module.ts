import { Module } from '@nestjs/common';
import { EventsModule } from '../events/events.module';
import { TasksModule } from '../tasks/tasks.module';
import { UsersModule } from '../users/users.module';
import { AiController } from './ai.controller';
import { AiService } from './ai.service';
import { OpenAiClientService } from './openai-client.service';
import { SchedulingService } from './scheduling/scheduling.service';
import { ToolExecutorService } from './tools/tool-executor.service';

@Module({
  imports: [EventsModule, TasksModule, UsersModule],
  controllers: [AiController],
  providers: [AiService, OpenAiClientService, ToolExecutorService, SchedulingService],
  exports: [SchedulingService],
})
export class AiModule {}
