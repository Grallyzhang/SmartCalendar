# 智能日历（Smart Calendar）

Windows 桌面 + Android 双端智能日历，支持自然语言 AI 日程安排。

## 架构

- `app/`：Flutter 客户端（Riverpod + Dio + sqflite + table_calendar）
- `server/`：NestJS + Prisma + JWT，OpenAI 兼容 AI 代理

## 前置条件

1. **Node.js 18+**（已安装 v24）
2. **Flutter SDK**（已克隆到 `C:\dev\flutter`，需加入 PATH 或使用完整路径）
3. **Windows 开发者模式**：设置 → 隐私和安全性 → 开发者选项 → 打开"开发人员模式"（Flutter 插件 symlink 必需）
4. **大模型 API Key（可选）**：运行后在“设置 → 大模型”按账号输入，支持 DeepSeek、Kimi、通义、OpenAI 等兼容端点

## 快速启动（本地开发）

### 1. 配置环境变量

编辑 `server/.env`：

```env
DATABASE_URL=file:./dev.db
JWT_ACCESS_SECRET=<随机字符串>
JWT_REFRESH_SECRET=<随机字符串>
```

大模型在客户端“设置 → 大模型”中按账号配置，配置保存在服务端数据库，换电脑登录后仍可使用。API Key 使用 AES-256-GCM 加密存储，接口只返回是否已配置，不回显完整 Key。

`AI_BASE_URL / AI_API_KEY / AI_MODEL` 环境变量仍可作为服务端默认配置；用户自己的配置优先。没有 Key 时日历功能不受影响，AI 接口会返回 503 提示。

### 2. 初始化数据库

```powershell
cd server
npx prisma migrate dev --name init
```

### 3. 启动服务端

```powershell
cd server
npm install
npm run start:dev
# 或生产模式：npm run build && npm run start:prod
```

### 4. 启动客户端

```powershell
cd app
flutter pub get
flutter run -d windows --dart-define=API_BASE_URL=http://localhost:3000/api/v1
```

## 构建 Release

### Windows exe

```powershell
cd app
flutter build windows --release --dart-define=API_BASE_URL=http://localhost:3000/api/v1
# 产物：app/build/windows/x64/runner/Release/
# 整个目录打包分发（含 DLL 和 data，不能只拷 exe）
```

本机已补齐 Visual Studio ATL/MFC 组件。若重新构建时引擎下载较慢，可先设置镜像：

```powershell
$env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'
```

Flutter AOT 编译器不能读取含中文的项目路径。本机已建立入口 `C:\dev\smart_calendar_app` 指向当前 `app/`，重新构建时请在该目录执行命令。

### Android APK

```powershell
cd app
flutter build apk --release --dart-define=API_BASE_URL=https://<你的域名>/api/v1
# 产物：app/build/app/outputs/flutter-apk/app-release.apk
```

> Android 构建需要 Android SDK（`flutter doctor` 检测）。手机连接云端服务端时，把 `API_BASE_URL` 换成公网地址。

## 云端部署（Zeabur + PostgreSQL）

本地开发用 SQLite，云端部署切回 PostgreSQL：

1. Zeabur 创建 PostgreSQL 服务（仅内网）
2. 修改 `server/prisma/schema.prisma`：`provider = "postgresql"`
3. 修改 `server/.env`：`DATABASE_URL=postgresql://...`
4. 重新生成迁移：`npx prisma migrate dev --name init`
5. Zeabur 创建 NestJS 服务，Root Directory = `server`，监听 `0.0.0.0`，读 `PORT` 环境变量
6. 环境变量：`DATABASE_URL / JWT_ACCESS_SECRET / JWT_REFRESH_SECRET / AI_BASE_URL / AI_API_KEY / AI_MODEL`
7. 发布迁移：`npx prisma migrate deploy`
8. 客户端构建时 `API_BASE_URL=https://<zeabur域名>/api/v1`

## AI 功能

在客户端“设置 → 大模型”中填写 Base URL、API Key 和模型，保存后绑定当前账号。然后到“AI 助手”标签页输入自然语言：

- "明天下午3点和张三开会1小时" → 自动创建日程
- "我这周有什么安排" → 查询并回答
- "帮我规划今天" → 自动排程未安排任务
- "把写报告拆成子任务" → 任务拆解并可选自动排程

支持 OpenAI 兼容协议，不同账号可使用不同的 Base URL、模型和 API Key。

## 项目结构

```
app/lib/
  core/           # 配置、模型、网络、存储、同步、提醒
  features/
    auth/         # 登录注册
    calendar/     # 日历月视图、日程编辑
    tasks/        # 任务/子任务
    ai_chat/      # AI 对话
    settings/     # 设置
server/src/
  modules/
    auth/         # JWT 双令牌
    events/       # 日程 CRUD
    tasks/        # 任务 CRUD
    sync/         # 增量同步（keyset 游标）
    ai/           # OpenAI 兼容客户端 + 6 个工具 + 排程算法
    users/        # 用户设置
    health/       # 健康检查
```

## 验证

服务端冒烟测试（需服务端已启动）：

```powershell
cd server
powershell -ExecutionPolicy Bypass -File scripts/smoke-test.ps1
```

覆盖：健康检查 → 注册 → 登录 → 建日程 → 列表查询 → 增量同步 → AI 未配置 503 → 删除与 tombstone。
