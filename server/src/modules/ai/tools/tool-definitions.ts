import OpenAI from 'openai';

/**
 * 工具参数中的日期时间一律使用用户本地墙钟格式 "yyyy-MM-dd HH:mm:ss"（或日期 "yyyy-MM-dd"），
 * 不带时区偏移，由后端按用户时区转换为 UTC。
 */
const LOCAL_DATETIME = {
  type: 'string',
  description: '本地时间，格式 yyyy-MM-dd HH:mm:ss（不带时区）',
} as const;
const LOCAL_DATE = { type: 'string', description: '本地日期，格式 yyyy-MM-dd' } as const;

export const AI_TOOLS: OpenAI.Chat.Completions.ChatCompletionTool[] = [
  {
    type: 'function',
    function: {
      name: 'create_event',
      description: '创建日程。非全天必须给 start_local，未给 end_local 时默认 60 分钟。',
      parameters: {
        type: 'object',
        properties: {
          title: { type: 'string', description: '日程标题' },
          start_local: LOCAL_DATETIME,
          end_local: LOCAL_DATETIME,
          is_all_day: { type: 'boolean', description: '是否全天日程，全天时 start_local 只需日期部分有效' },
          date: LOCAL_DATE,
          location: { type: 'string' },
          description: { type: 'string' },
          reminder_minutes: {
            type: 'array',
            items: { type: 'integer' },
            description: '提前多少分钟提醒，例如 [10, 60]',
          },
          task_id: { type: 'string', description: '关联任务 ID（可选）' },
        },
        required: ['title'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'update_event',
      description: '修改已有日程。必须先查询取得 event_id，只传需要修改的字段；调整时段时同时传 start_local 和 end_local。',
      parameters: {
        type: 'object',
        properties: {
          event_id: { type: 'string', description: '要修改的日程 ID' },
          title: { type: 'string', description: '日程标题' },
          start_local: LOCAL_DATETIME,
          end_local: LOCAL_DATETIME,
          location: { type: 'string' },
          description: { type: 'string' },
          reminder_minutes: {
            type: 'array',
            items: { type: 'integer' },
            description: '提前多少分钟提醒，例如 [10, 60]',
          },
          task_id: { type: 'string', description: '关联任务 ID' },
        },
        required: ['event_id'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'delete_event',
      description: '删除已有日程。必须先查询取得 event_id；重复日程会删除整个系列。',
      parameters: {
        type: 'object',
        properties: {
          event_id: { type: 'string', description: '要删除的日程 ID' },
        },
        required: ['event_id'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'list_events',
      description: '查询时间范围内的日程。回答日程相关问题前必须先调用此工具，不得凭记忆捏造。',
      parameters: {
        type: 'object',
        properties: {
          start_local: LOCAL_DATETIME,
          end_local: LOCAL_DATETIME,
          keyword: { type: 'string', description: '标题关键词过滤（可选）' },
        },
        required: ['start_local', 'end_local'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'create_task',
      description: '创建任务，可设置截止时间、优先级和预计时长。',
      parameters: {
        type: 'object',
        properties: {
          title: { type: 'string', description: '任务标题' },
          notes: { type: 'string', description: '任务备注' },
          priority: { type: 'integer', minimum: 0, maximum: 3, description: '0 无 1 低 2 中 3 高' },
          due_local: LOCAL_DATETIME,
          estimated_minutes: { type: 'integer', minimum: 5, maximum: 1440, description: '预计耗时（分钟）' },
          parent_id: { type: 'string', description: '父任务 ID（可选）' },
          list_id: { type: 'string', description: '任务清单 ID（可选）' },
          my_day_date: { type: 'string', description: '加入“我的一天”的日期，格式 yyyy-MM-dd' },
        },
        required: ['title'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'update_task',
      description: '修改已有任务。必须先查询取得 task_id，只传需要修改的字段。',
      parameters: {
        type: 'object',
        properties: {
          task_id: { type: 'string', description: '要修改的任务 ID' },
          title: { type: 'string', description: '任务标题' },
          notes: { type: 'string', description: '任务备注' },
          status: { type: 'string', enum: ['TODO', 'IN_PROGRESS', 'DONE', 'CANCELLED'] },
          priority: { type: 'integer', minimum: 0, maximum: 3, description: '0 无 1 低 2 中 3 高' },
          due_local: LOCAL_DATETIME,
          estimated_minutes: { type: 'integer', minimum: 5, maximum: 1440, description: '预计耗时（分钟）' },
          parent_id: { type: 'string', description: '父任务 ID' },
          list_id: { type: 'string', description: '任务清单 ID' },
          my_day_date: { type: 'string', description: '加入“我的一天”的日期，格式 yyyy-MM-dd' },
        },
        required: ['task_id'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'list_tasks',
      description: '查询任务列表，用于任务问答、任务拆解和规划排程。',
      parameters: {
        type: 'object',
        properties: {
          status: { type: 'string', enum: ['TODO', 'IN_PROGRESS', 'DONE', 'CANCELLED'] },
          keyword: { type: 'string' },
        },
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'find_free_slots',
      description: '查询指定日期范围内的空闲时段（已扣除已有日程和工作时间之外的时间）。',
      parameters: {
        type: 'object',
        properties: {
          start_date: LOCAL_DATE,
          end_date: LOCAL_DATE,
          duration_minutes: { type: 'integer', description: '需要的连续时长，默认 60' },
        },
        required: ['start_date', 'end_date'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'plan_day',
      description: '把待办任务自动排入指定日期的空闲时间，批量创建日程。已有未来日程的任务不会重复排。',
      parameters: {
        type: 'object',
        properties: {
          date: LOCAL_DATE,
          task_ids: {
            type: 'array',
            items: { type: 'string' },
            description: '指定要排程的任务 ID；不传则排所有未完成任务',
          },
        },
        required: ['date'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'break_down_task',
      description: '把大任务拆解为子任务。子任务内容由你生成并作为参数传入，可选自动排入日历。',
      parameters: {
        type: 'object',
        properties: {
          task_id: { type: 'string', description: '要拆解的任务 ID' },
          subtasks: {
            type: 'array',
            items: {
              type: 'object',
              properties: {
                title: { type: 'string' },
                estimated_minutes: { type: 'integer' },
                priority: { type: 'integer', description: '0 无 1 低 2 中 3 高' },
              },
              required: ['title'],
            },
          },
          auto_schedule: { type: 'boolean', description: '是否把子任务自动排入日历' },
          schedule_start_date: LOCAL_DATE,
          schedule_end_date: LOCAL_DATE,
        },
        required: ['task_id', 'subtasks'],
      },
    },
  },
];
