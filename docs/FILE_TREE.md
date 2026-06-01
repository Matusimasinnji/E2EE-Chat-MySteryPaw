# FILE_TREE.md — 文件树与关键文件说明

## 根目录

```
e2ee-chat/
├── AGENTS.md                      # 后续 AI 阅读指南与安全约束
├── README.md                      # 项目总览 README
├── package.json                   # 单体仓库根配置 (pnpm workspace)
├── pnpm-workspace.yaml            # workspace 定义：apps/worker, packages/*
├── tsconfig.base.json             # 基础 TypeScript 配置 (ES2022, strict)
├── eslint.config.mjs              # ESLint 9 flat config
├── .prettierrc.json               # Prettier 配置
├── .npmrc                         # pnpm 配置 (hoisted, copy)
├── .gitignore                     # Git 忽略规则
├── pnpm-lock.yaml                 # pnpm 锁文件
│
├── apps/                          # 应用层
│   ├── worker/                    # Cloudflare Worker 后端 (TypeScript)
│   └── flutter_app/               # Flutter 前端 (Dart)
│
├── packages/                      # 共享 TypeScript 包
│   ├── config/                    # @e2ee-chat/config — 常量
│   ├── shared/                    # @e2ee-chat/shared — Zod schema + 类型
│   └── db/                        # D1 SQL 迁移文件
│
├── docs/                          # 项目文档 (本目录)
│   └── .gitkeep
│
├── .github/
│   └── workflows/
│       └── ios-sideload.yml       # CI: iOS 侧载构建工作流
│
└── gengxinjiacha/
    └── latest.json                # OTA 更新元数据 (APK URL)
```

---

## apps/worker/ — Cloudflare Worker 后端

```
apps/worker/
├── package.json                   # @e2ee-chat/worker 依赖
├── tsconfig.json                  # Worker TypeScript 配置
├── wrangler.jsonc                 # Cloudflare 部署配置 (D1, R2, DO)
├── r2-cors.production.json        # R2 CORS 规则 (生产环境)
├── worker-configuration.d.ts      # 自动生成的 Wrangler 绑定类型
│
└── src/
    ├── index.ts                   # 入口: 导出 app + ChatRoom DO
    ├── app.ts                     # Hono 应用: 中间件注册 + 路由挂载
    ├── env.ts                     # Bindings / AuthUser / AppVariables 类型
    │
    ├── db/
    │   └── queries.ts             # 所有 SQL 查询 (prepare().bind())
    │                               # 包含 60+ 参数化查询函数
    │
    ├── durable-objects/
    │   └── chat-room.ts           # Durable Object: WebSocket 房间骨架
    │                               # 当前仅返回 skeleton 消息，待实现
    │
    ├── middleware/
    │   ├── request-id.ts          # X-Request-Id 生成与传递
    │   ├── cors.ts                # Origin 白名单验证
    │   ├── security-headers.ts    # 安全响应头
    │   ├── rate-limit.ts          # 请求体大小限制 (256KB)
    │   ├── csrf.ts                # 基于 Origin 的 CSRF 保护
    │   └── auth.ts                # HttpOnly cookie 会话验证
    │
    ├── routes/
    │   ├── health.ts              # GET /health
    │   ├── auth.ts                # POST /auth/register, /login, /guest, /logout
    │   ├── me.ts                  # GET /me, 个人资料/密码更新, 设备密钥上传
    │   ├── devices.ts             # 设备管理, 用户搜索与解析
    │   ├── keys.ts                # Prekey 上传与获取
    │   ├── conversations.ts       # 对话 CRUD, 成员管理, 密钥轮换, 临时房间
    │   ├── messages.ts            # 消息发送/列表/撤回
    │   ├── attachments.ts         # R2 预签名 URL (上传/下载)
    │   ├── sync.ts                # 轮询同步: 对话/消息/事件
    │   └── websocket.ts           # WebSocket 升级到 Durable Object
    │
    ├── services/
    │   ├── password.ts            # PBKDF2-SHA256 密码哈希与验证
    │   ├── session.ts             # 会话令牌: 创建/读取/撤销/Cookie 管理
    │   ├── crypto-safe.ts         # 加密工具: HMAC, base64url, 常量时间比较
    │   ├── r2.ts                  # AWS4-HMAC-SHA256 预签名 R2 URL
    │   └── turnstile.ts           # Cloudflare Turnstile CAPTCHA 验证
    │
    ├── utils/
    │   ├── ids.ts                 # 带前缀的 UUID 生成器 (user_, sess_, 等)
    │   ├── json.ts                # 统一 JSON 响应: ok/fail, HttpError, 输入验证
    │   ├── logging.ts             # 结构化 JSON 日志 (无敏感数据)
    │   └── time.ts                # nowUnixMs(), daysFromNowMs()
    │
    └── tests/                     # Vitest 测试文件
```

---

## apps/flutter_app/ — Flutter 前端

```
apps/flutter_app/
├── pubspec.yaml                   # Flutter 依赖与版本
├── analysis_options.yaml          # Lint 规则
├── web_dev_config.yaml            # Web 开发代理配置
│
├── lib/
│   ├── main.dart                  # 入口: ProviderScope + SessionCookieStore
│   │
│   ├── app/
│   │   ├── app.dart               # E2EEChatApp: 主题, 路由, 会话恢复, 设备密钥引导
│   │   ├── router.dart            # go_router 配置 (含 auth redirect)
│   │   ├── theme.dart             # Material 主题定义
│   │   └── app_version.dart       # 应用版本信息
│   │
│   ├── config/
│   │   ├── api_base_url_controller.dart  # API URL 运行时配置
│   │   ├── app_config.dart        # 应用配置
│   │   ├── settings.dart          # 设置模型
│   │   ├── update_config.dart     # OTA 更新配置
│   │   └── ...
│   │
│   ├── core/
│   │   ├── auth/
│   │   │   ├── session_controller.dart    # Riverpod StateNotifier
│   │   │   ├── session_state.dart         # SessionState (guest/authenticated)
│   │   │   ├── session_store.dart         # flutter_secure_storage 缓存
│   │   │   └── session_user.dart          # SessionUser 模型
│   │   │
│   │   ├── network/
│   │   │   ├── dio_factory.dart           # Dio 客户端工厂
│   │   │   ├── api_client.dart            # API 响应封装
│   │   │   ├── session_cookie_store.dart  # 平台适配入口
│   │   │   ├── session_cookie_store_native.dart  # 原生: dio_cookie_manager
│   │   │   ├── session_cookie_store_web.dart     # Web: document.cookie
│   │   │   ├── session_cookie_store_stub.dart    # 桩实现 (测试)
│   │   │   └── dio_platform_adapter.dart  # 平台拦截器
│   │   │
│   │   ├── errors/
│   │   │   └── app_error.dart             # AppError 类型
│   │   │
│   │   ├── notifications/
│   │   │   └── local_notification_service.dart  # 本地推送通知
│   │   │
│   │   ├── platform/
│   │   │   └── platform_info.dart         # 平台信息工具
│   │   │
│   │   └── sync/
│   │       ├── message_sync_controller.dart    # 轮询同步引擎
│   │       ├── sync_settings.dart              # 同步设置 (间隔/开关)
│   │       └── sync_state.dart                 # SyncState
│   │
│   ├── features/
│   │   ├── auth/                     # 登录/注册/访客
│   │   ├── attachments/              # 附件加密/上传/展示
│   │   ├── contacts/                 # 联系人列表/详情
│   │   ├── conversations/            # 对话列表/详情/消息气泡/缓存
│   │   ├── keys/                     # 设备密钥管理页面
│   │   ├── onboarding/               # 首次引导流程
│   │   ├── profile/                  # 个人资料页
│   │   ├── settings/                 # 设置页
│   │   └── update/                   # OTA 更新页
│   │   └── ... 各功能含 data/ (repository + DTO) 和 presentation/ (页面 + widget)
│   │
│   ├── security/
│   │   ├── crypto_adapter.dart          # 加密适配器接口 (待实现)
│   │   ├── crypto_models.dart           # EncryptedMessage, DevicePublicKeys 等
│   │   ├── identity_key_manager.dart    # Ed25519 + X25519 密钥生成/存储
│   │   ├── message_crypto.dart          # X25519+ChaCha20-Poly1305 加解密
│   │   ├── group_key_store.dart         # 群组密钥安全存储
│   │   ├── key_backup_manager.dart      # 加密密钥备份导出/导入
│   │   └── key_backup_models.dart       # 备份数据模型
│   │
│   ├── shared/widgets/                  # 通用 UI 组件
│   │   ├── app_card.dart
│   │   ├── page_header.dart
│   │   ├── primary_button.dart
│   │   └── ...
│   │
│   └── storage/
│       ├── local_message_store.dart         # 本地消息存储接口
│       ├── local_message_store_impl.dart    # sqflite 实现
│       └── models/
│           └── local_message_record.dart    # 本地消息记录模型
│
├── test/                           # Flutter 测试
├── assets/                         # 静态资源 (图标, 引导图)
│   └── about/                       # 我的 > 关于 HTML 预留资源
│       ├── reward_developer.html    # 打赏开发者页面 HTML 预留位置
│       └── related_documents.html   # 相关文档页面 HTML 预留位置
├── android/                        # Android 原生配置
├── ios/                            # iOS 原生配置
└── web/                            # Web 配置 (manifest.json)
```

---

## packages/ — TypeScript 共享包

```
packages/
├── config/
│   ├── package.json                # @e2ee-chat/config
│   └── constants/
│       └── index.ts                # 常量: MAX_MESSAGE_CIPHERTEXT_BYTES,
│                                   # MAX_ATTACHMENT_BYTES, ALLOWED_ATTACHMENT_MIME_HINTS,
│                                   # SESSION_COOKIE_NAME, CSRF_COOKIE_NAME, DEFAULT_PAGE_SIZE
│
├── shared/
│   ├── package.json                # @e2ee-chat/shared (依赖 zod)
│   └── src/
│       ├── index.ts                # 导出 api.ts
│       ├── api.ts                  # 导出所有 schema
│       ├── schemas/
│       │   ├── auth.ts             # register/login/logout/guest schema
│       │   ├── devices.ts          # createDevice / userIdParam
│       │   ├── device-keys.ts      # uploadDeviceKeys
│       │   ├── users.ts            # searchUsers / resolveUser / updateProfile/Email/Password
│       │   ├── keys.ts             # uploadPrekeys
│       │   ├── conversations.ts    # CRUD + 成员 + 密钥 + 临时房间 schema
│       │   ├── messages.ts         # createMessage / listMessages / messageId
│       │   ├── sync.ts             # syncQuery
│       │   ├── attachments.ts      # createUploadUrl / completeAttachment
│       │   └── errors.ts           # API 错误响应 schema
│       └── types/
│           └── api.ts              # ApiSuccess / ApiFailure 泛型类型
│
└── db/
    └── migrations/
        ├── 0001_initial.sql        # 初始 schema: users, sessions, devices,
        │                           # identity_keys, prekeys, device_keys,
        │                           # conversations, members, messages, attachments
        ├── 0002_device_keys_schema_fix.sql  # 重建 device_keys + 唯一活跃约束
        ├── 0003_contact_codes.sql           # contact_code + is_guest 列
        └── 0004_group_and_temporary_rooms.sql # 群组: key_versions, key_envelopes,
                                            # events, temporary_rooms; conversations/messages 新列
```

## Current implementation notes (2026-05-22)

- D1 migrations are applied with `wrangler d1 migrations apply`, not by executing only `0001_initial.sql`.
- Migrations now include `0005_exit_with_history.sql` and `0006_schema_repair.sql` for retain-history, key signatures, prekey consume index, message idempotency, and conversation message counters.
- `local_message_store_impl.dart` is currently an in-memory implementation, not a sqflite-backed store.
- WebSocket is event notification/heartbeat plus room coordination; it is not a complete realtime message sync protocol.
- The E2EE layer is still an MVP, not Signal/Double Ratchet/MLS. Device key signatures now provide a minimal trust foundation, while Safety Number/QR confirmation remains future work.
- Attachment encryption is not complete: `CryptoAdapter.encryptAttachment` and `CryptoAdapter.decryptAttachment` are still unimplemented.
