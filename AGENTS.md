# AGENTS.md

## 快速入门：如何阅读本项目

本项目是一个端到端加密聊天 MVP，Flutter 前端 + Cloudflare Workers 后端。

### 推荐阅读顺序

1. **`docs/PROJECT_CONTEXT.md`** — 项目概览、技术栈、架构图、密码学方案、数据流、权限系统、安全边界
2. **`docs/FILE_TREE.md`** — 完整文件树 + 每个关键文件的作用说明
3. **`docs/API_MAP.md`** — 所有 API 端点、请求/响应格式、错误码
4. **`docs/AI_RULES.md`** — 后续开发需遵循的规范（SQL 安全、Zod 验证、命名、测试等）

### 核心入口文件

| 层 | 入口 |
|----|------|
| Worker 入口 | `apps/worker/src/index.ts` |
| 路由挂载 | `apps/worker/src/app.ts` |
| 数据库查询 | `apps/worker/src/db/queries.ts` |
| Flutter 入口 | `apps/flutter_app/lib/main.dart` |
| Flutter 路由 | `apps/flutter_app/lib/app/router.dart` |
| 加密层 | `apps/flutter_app/lib/security/message_crypto.dart` |
| 密钥管理 | `apps/flutter_app/lib/security/identity_key_manager.dart` |
| 同步引擎 | `apps/flutter_app/lib/core/sync/message_sync_controller.dart` |
| 共享 Schema | `packages/shared/src/schemas/` |
| 数据库迁移 | `packages/db/migrations/0001_initial.sql` 起 |

### 常用命令

```bash
pnpm worker:dev           # 本地启动 Worker (port 8787)
pnpm worker:deploy        # 部署 Worker 到生产环境
pnpm db:migrate:local     # 本地 D1 迁移
pnpm db:migrate:remote    # 生产 D1 迁移
pnpm typecheck            # 全仓 TypeScript 类型检查
pnpm test                 # 运行所有测试
pnpm lint                 # ESLint 检查
```

### Flutter 命令 (需在 `apps/flutter_app/` 目录)

```bash
flutter run -d chrome        # Web 开发
flutter run -d android       # Android 开发
flutter build apk --release  # Android 发布
flutter build ios --release  # iOS 发布
```

---

## 安全约束 (必须遵守)

- 不要把当前 E2EE scaffold 描述为生产级安全。
- 不要声称已实现 Signal、Double Ratchet、MLS。
- 服务端永远不保存明文消息和用户私钥。
- 不要记录 token、cookie、Turnstile secret、R2 credential。
- 所有 Worker SQL 必须 prepare().bind()。
- 所有新 API 输入必须先有 Zod schema。
- Web 不用 localStorage 存 token。
- Native 高敏感数据走 secure storage adapter。
- R2 bucket 默认私有。
- Durable Objects 只做 room-level coordination，不做全局在线状态。
- Flutter crypto adapter 必须 fail closed。
