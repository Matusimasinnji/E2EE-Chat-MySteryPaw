# PROJECT_CONTEXT.md

## 项目概述

**项目名称**: e2ee-chat (匿爪)  
**版本**: 0.1.0 (Worker) / 0.8.1 (Flutter)  
**类型**: 端到端加密聊天 MVP  
**状态**: 积极开发中 — 明确声明非生产级安全

一个端到端加密的即时通讯应用，支持 Android、iOS 和 Web 平台。Flutter 前端配合 Cloudflare Workers 后端（D1、R2、Durable Objects）。

---

## 技术栈

### 后端 (Cloudflare Workers)
| 组件 | 技术 |
|------|------|
| 运行时 | Cloudflare Workers (workerd) |
| Web 框架 | Hono ^4.7.10 |
| 数据库 | D1 (SQLite, 通过 Wrangler 迁移) |
| 对象存储 | R2 (预签名 URL 上传/下载) |
| 实时协调 | Durable Objects (WebSocket 骨架) |
| 模式验证 | Zod ^3.24.4 |
| 密码学 | Web Crypto API (PBKDF2, HMAC-SHA256) |
| 部署 | Wrangler ^4.15.2 |
| 测试 | Vitest ^3.1.3 |
| 语言 | TypeScript (ES2022, strict) |

### 前端 (Flutter)
| 组件 | 技术 |
|------|------|
| 框架 | Flutter (>=3.5.0 <4.0.0) |
| 状态管理 | flutter_riverpod ^2.6.1 |
| 路由 | go_router ^14.8.1 |
| HTTP | dio ^5.8.0 |
| 密码学 | cryptography ^2.7.0 (X25519, ChaCha20-Poly1305, Ed25519) |
| 安全存储 | flutter_secure_storage ^9.2.4 |
| 本地存储 | sqflite ^2.4.2 |
| 二维码 | mobile_scanner ^5.0.0, qr_flutter ^4.1.0 |
| 通知 | flutter_local_notifications ^19.4.2 |
| 文件 | file_picker ^10.1.2, image_picker ^1.1.2 |

### 工具链
| 组件 | 技术 |
|------|------|
| 包管理 | pnpm 10.33.3 (workspace) |
| 单体仓库 | pnpm workspace (TypeScript 包) + Flutter (独立) |
| 代码检查 | ESLint 9 + typescript-eslint |
| 格式化 | Prettier |
| 编译检查 | tsc --noEmit (strict mode) |

---

## 架构概览

```
┌─────────────────────────────────────────────────────────┐
│                    Flutter Client                        │
│  ┌──────────┐  ┌──────────┐  ┌──────────────────────┐  │
│  │ Riverpod  │  │ go_router│  │  Crypto Layer        │  │
│  │ (State)   │  │ (Routes) │  │  X25519+ChaCha20     │  │
│  └──────────┘  └──────────┘  │  Ed25519+HKDF        │  │
│                              └──────────────────────┘  │
│  ┌──────────────────────────────────────────────────┐  │
│  │  Dio HTTP Client + Session Cookie Store          │  │
│  └──────────────────────────────────────────────────┘  │
└──────────────────────┬──────────────────────────────────┘
                       │ HTTP/WS (HttpOnly Cookie Auth)
                       ▼
┌─────────────────────────────────────────────────────────┐
│              Cloudflare Worker (Hono)                    │
│  ┌──────────┐  ┌──────────┐  ┌──────────────────────┐  │
│  │ Middleware│  │  Routes  │  │  Services            │  │
│  │ Auth/CORS │  │  RESTful │  │  Password/Session    │  │
│  │ CSRF/Rate │  │  API     │  │  R2/Crypto-Safe     │  │
│  └──────────┘  └──────────┘  └──────────────────────┘  │
│  ┌──────────────────────────────────────────────────┐  │
│  │  Durable Object: ChatRoom (WebSocket)            │  │
│  └──────────────────────────────────────────────────┘  │
└──────┬─────────────────────────────┬────────────────────┘
       │                             │
       ▼                             ▼
  ┌──────────┐              ┌──────────────┐
  │  D1 DB   │              │  R2 Bucket   │
  │ (SQLite) │              │ (Attachments)│
  └──────────┘              └──────────────┘
```

---

## 核心模块

### 后端 (Worker)

#### 数据库层 — `db/queries.ts`
所有 SQL 查询集中在此文件。使用 `prepare().bind()` 参数化查询。定义了 20+ 个查询函数覆盖所有 CRUD 操作。

#### 中间件栈 — `middleware/`
按 `app.ts` 中注册顺序执行：
1. `request-id` — 为每个请求分配跟踪 ID
2. `cors` — 基于白名单的 CORS（从环境变量 `ALLOWED_ORIGINS` 读取）
3. `security-headers` — nosniff、referrer、permissions-policy、cross-origin-resource-policy
4. `rate-limit` — 请求体大小限制（256KB），无请求频率限制
5. `csrf` — 对非安全方法验证 Origin 头
6. `auth` — 对所有已认证路由验证 HttpOnly `e2ee_session` cookie

#### 路由 — `routes/`
- `health.ts` — 健康检查（无需认证）
- `auth.ts` — 注册、登录、访客登录、登出
- `me.ts` — 个人资料、设备管理、设备密钥上传
- `devices.ts` — 设备管理、用户搜索
- `keys.ts` — Prekey 上传与获取
- `conversations.ts` — 对话 CRUD、成员管理、密钥轮换、临时房间
- `messages.ts` — 消息发送、列表、撤回
- `attachments.ts` — R2 预签名上传/下载 URL
- `sync.ts` — 轮询同步（对话、消息、事件）
- `websocket.ts` — Durable Object 房间的 WebSocket 升级

#### 服务 — `services/`
- `password.ts` — PBKDF2-SHA256 密码哈希（100k 轮迭代）
- `session.ts` — 会话令牌生成、Cookie 管理、令牌哈希
- `crypto-safe.ts` — 加密相关工具：HMAC、base64url、常量时间比较、header 安全检查
- `r2.ts` — AWS4-HMAC-SHA256 预签名 R2 URL
- `turnstile.ts` — Cloudflare Turnstile CAPTCHA（可开关）

### 前端 (Flutter)

#### 安全层 — `security/`
| 文件 | 职责 |
|------|------|
| `identity_key_manager.dart` | Ed25519 身份密钥 + X25519 加密密钥生成、flutter_secure_storage 多密钥密钥环、指纹计算 |
| `message_crypto.dart` | X25519+ChaCha20-Poly1305 1:1 消息加解密、群组密钥信封封装/解封、群组消息加解密、HKDF 密钥派生 |
| `group_key_store.dart` | flutter_secure_storage 中群组对称密钥的版本化存储 |
| `key_backup_manager.dart` | AES-256-GCM + PBKDF2 加密的密钥备份导出/导入 |
| `crypto_adapter.dart` | **占位符** — 全部方法抛出 UnimplementedError |
| `crypto_models.dart` | 加密数据模型定义 |

#### 核心 — `core/`
- `auth/` — SessionController (Riverpod StateNotifier)、SessionStore (flutter_secure_storage 缓存)
- `network/` — Dio 客户端工厂、Cookie 存储（原生/Web 平台适配）
- `sync/` — 基于轮询的消息同步控制器（可配置间隔 5/10/30/60s）
- `notifications/` — 本地通知服务
- `errors/` — 应用错误类型

#### 功能模块 — `features/`
按功能划分：auth、contacts、conversations、keys、attachments、onboarding、profile、settings、update。每个功能包含 data（repository、DTO）和 presentation（页面、组件）。

#### 内置 HTML 资源预留
- `apps/flutter_app/assets/about/reward_developer.html` — 我的 > 关于 > 打赏开发者
- `apps/flutter_app/assets/about/related_documents.html` — 我的 > 关于 > 相关文档
- 两个文件已在 `apps/flutter_app/pubspec.yaml` 的 `assets/about/` 下接入 Flutter asset。

#### 存储 — `storage/`
sqflite 本地消息缓存（LocalMessageStore）。

---

## 密码学方案（MVP — 非生产级）

| 场景 | 方案 |
|------|------|
| 1:1 消息 | X25519 ECDH → HKDF-SHA256 → ChaCha20-Poly1305 AEAD |
| 群组消息 | 32 字节随机群组密钥 → HKDF 每消息派生 → ChaCha20-Poly1305 |
| 群组密钥分发 | X25519 ECDH 封装的每设备信封 |
| 身份密钥 | Ed25519 签名密钥对 |
| 密钥备份 | PBKDF2-HMAC-SHA256 (310k 轮) → AES-256-GCM |
| 密码哈希 | PBKDF2-SHA256 (100k 轮，服务器端) |

**已知缺失**：无前向安全性、无自动密钥轮换、无 Signal 协议、无 Double Ratchet、无 X3DH、无 MLS、无后量子安全。

---

## 数据流

### 消息发送 (1:1)
1. 发送方从本地密钥环加载 X25519 密钥对
2. 从 API 获取接收方设备公钥
3. ECDH 派生共享密钥 → HKDF 派生消息密钥
4. ChaCha20-Poly1305 加密明文（附带额外认证数据中序列化的 header）
5. 密文、nonce、headerJson → POST /messages
6. 服务器存储（永不解密）；接收方通过 GET /sync/messages 轮询获取

### 消息接收 (轮询)
1. Flutter `MessageSyncController` 按配置间隔轮询 `GET /sync/messages?since=<time>`
2. 服务器返回该用户创建时间戳后的新消息
3. 客户端用本地 X25519 私钥解密每条消息
4. 解密失败 → 显示 "消息无法解密"（fail closed）

### 群组密钥轮换
1. 管理员生成新的 32 字节群组密钥
2. 为每位成员的每个活跃设备创建 X25519 封装信封
3. 上传密钥版本 + 信封到服务端
4. 接收方同步信封 → 用本地 X25519 私钥解封 → 存储群组密钥

### 附件
1. 客户端请求预签名上传 URL (`POST /attachments/create-upload-url`)
2. 客户端加密文件后直接 PUT 到 R2
3. 客户端标记上传完成 (`POST /attachments/complete`)
4. 接收方请求预签名下载 URL (`GET /attachments/:id/download-url`)

---

## 权限系统

### 会话认证
- HttpOnly cookie `e2ee_session`（Secure + SameSite）
- 令牌：由 `SESSION_TOKEN_SECRET` 签名，HMAC-SHA256 哈希后存入 D1
- 30 天过期

### 对话角色
| 角色 | 权限 |
|------|------|
| owner | 完全控制：管理成员、转让所有权、删除对话 |
| admin | 管理成员（添加/移除） |
| member | 读写消息、读取成员列表 |

### 消息撤回
- 发送者可在任何时间撤回自己的消息
- 拥有 owner/admin 角色的成员可撤回任何消息
- 撤回通过将密文替换为 'recalled' 实现

---

## 环境与配置

### Worker 环境变量
| 变量 | 说明 |
|------|------|
| `APP_ENV` | `local` / `production` |
| `ALLOWED_ORIGINS` | CORS 白名单（逗号分隔） |
| `COOKIE_SECURE` | Cookie Secure 标志 |
| `TURNSTILE_ENABLED` | Turnstile CAPTCHA 开关 |
| `SESSION_TOKEN_SECRET` | **必要** — 会话令牌签名密钥 |
| `R2_BUCKET_NAME` | R2 存储桶名称 |
| `R2_ACCOUNT_ID` | 预签名 URL 所需 |
| `R2_ACCESS_KEY_ID` | 预签名 URL 所需 |
| `R2_SECRET_ACCESS_KEY` | 预签名 URL 所需 |

### D1 绑定
- 本地: `e2ee-chat-local`
- 生产: `e2ee-chat-production`

### R2 绑定
- 开发: `e2ee-chat-attachments-dev`
- 生产: `e2ee-chat-attachments-production`

---

## 数据库 (D1 SQLite)

4 次迁移，10 张核心表：

| 表 | 用途 |
|----|------|
| `users` | 用户账户（联系码、访客标志） |
| `sessions` | 会话令牌（哈希存储） |
| `devices` | 每用户注册的设备 |
| `identity_keys` | 身份公钥（历史记录） |
| `prekeys` | 一次性 prekey |
| `device_keys` | 设备密钥包（活跃标志 + 版本化） |
| `conversations` | 对话（类型：direct/group/temporary） |
| `conversation_members` | 成员关系（角色、时间戳别名） |
| `messages` | 加密消息（密文、nonce、header、密钥版本） |
| `attachments` | 附件元数据（R2 对象键、SHA256） |
| `conversation_key_versions` | 群组密钥版本历史 |
| `conversation_key_envelopes` | 每设备加密的群组密钥信封 |
| `conversation_events` | 对话事件日志（审计线索） |
| `temporary_rooms` | 临时房间（代码、过期、最大成员数） |

---

## 与外部系统的依赖

| 系统 | 用途 | 配置位置 |
|------|------|----------|
| Cloudflare Workers | 无服务器运行时 | wrangler.jsonc |
| Cloudflare D1 | SQLite 数据库 | wrangler.jsonc |
| Cloudflare R2 | 附件对象存储 | wrangler.jsonc |
| Cloudflare Turnstile | 可选的 CAPTCHA 保护 | 环境变量 |
| GitHub Actions | iOS 侧载 CI | .github/workflows/ |
| pnpm | TypeScript 包管理 | root package.json |
| Flutter SDK | 移动端/Web UI | apps/flutter_app/pubspec.yaml |

---

## 安全边界 (阅读 AGENTS.md)

- 不是 Signal 协议 / Double Ratchet / MLS
- 服务端不存储明文或私钥
- 所有 SQL 使用 `prepare().bind()`，禁止拼接
- 所有 API 输入使用 Zod 验证
- 敏感数据（密钥、令牌）不在日志中记录
- R2 存储桶默认私有
- Flutter crypto adapter 故障闭合（不将密文以明文形式泄露）
- Web: 使用 HttpOnly cookie，禁止 localStorage
- 原生: 敏感数据使用 secure storage adapter
- Durable Objects 仅用于房间级协调，不用于全局在线状态

## Current implementation notes (2026-05-22)

- Local message persistence is currently cache-oriented/in-memory in parts of the Flutter app; it is not a completed sqflite store.
- WebSocket is event notification and heartbeat infrastructure, not a complete realtime message transport.
- E2EE is an MVP and not Signal, Double Ratchet, X3DH, or MLS. Device `keySignature` support was added as a minimal public-key trust baseline; Safety Number / QR confirmation is still future work.
- Attachment metadata and R2 presigned URL flow exist, but attachment payload encryption remains unfinished in the Flutter crypto adapter.
