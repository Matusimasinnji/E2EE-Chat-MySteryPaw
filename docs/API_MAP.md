# API_MAP.md — 接口总览

**基础路径**: 由环境决定 (开发: `http://localhost:8787`)  
**认证**: HttpOnly Cookie `e2ee_session` (除 `/health`, `/auth/register`, `/auth/login`, `/auth/guest` 外)  
**响应格式**: `{ ok: boolean, data?: T, error?: { code, message, requestId } }`  
**内容类型**: `application/json` (除 `/ws` WebSocket 和附件上传外)

---

## 公开接口 (无需认证)

### 健康检查
| 方法 | 路径 | 说明 |
|------|------|------|
| GET | `/health` | 服务健康状态 |

### 认证
| 方法 | 路径 | 请求体 | 说明 |
|------|------|--------|------|
| POST | `/auth/register` | `{ email, displayName, password, deviceName?, turnstileToken? }` | 注册新用户，创建设备，设置 cookie |
| POST | `/auth/guest` | `{ deviceName? }` | 创建访客账户 (无需邮箱/密码) |
| POST | `/auth/login` | `{ email, password, turnstileToken? }` | 邮箱+密码登录，设置 cookie |

---

## 已认证接口

### 认证
| 方法 | 路径 | 请求体 | 说明 |
|------|------|--------|------|
| POST | `/auth/logout` | `{}` | 撤销当前会话，清除 cookie |

### 当前用户
| 方法 | 路径 | 请求体/查询 | 说明 |
|------|------|------------|------|
| GET | `/me` | — | 获取当前用户信息 |
| PATCH | `/me/profile` | `{ displayName }` | 更新昵称 |
| PATCH | `/me/email` | `{ email, currentPassword }` | 更新邮箱 (需密码验证) |
| PATCH | `/me/password` | `{ currentPassword, nextPassword }` | 更新密码 |
| GET | `/me/devices` | — | 列出当前用户的所有设备 |
| POST | `/me/device-keys` | `{ keyId, deviceId?, identityPublicKey, identityAlgorithm, encryptionPublicKey, encryptionAlgorithm, publicFingerprint, createdAt }` | 上传/更新设备密钥包 |

### 设备与用户搜索
| 方法 | 路径 | 查询/参数 | 说明 |
|------|------|----------|------|
| POST | `/devices` | `{ deviceName, platform?, publicIdentityKey? }` | 注册新设备 |
| GET | `/users/search` | `?email=xxx&limit=5` | 搜索用户 (按邮箱模糊匹配) |
| GET | `/users/resolve` | `?kind=email\|contactCode&value=xxx` | 按邮箱或联系码精确查找用户 |
| GET | `/users/:userId/devices/public` | — | 获取用户所有活跃设备 |

### Prekey
| 方法 | 路径 | 说明 |
|------|------|------|
| POST | `/keys/prekeys` | 上传 prekey 列表 (最多 100 个) |
| GET | `/keys/prekeys/:userId` | 获取用户的未使用 prekey |

### 对话管理
| 方法 | 路径 | 说明 |
|------|------|------|
| POST | `/conversations` | 创建对话 (direct/group，支持初始密钥信封) |
| GET | `/conversations` | 列出用户的对话 |
| GET | `/conversations/:conversationId` | 获取对话详情 |
| PATCH | `/conversations/:conversationId` | 更新对话标题 (仅群组) |
| DELETE | `/conversations/:conversationId` | 删除对话 (direct 成员或群组 owner) |

### 对话成员
| 方法 | 路径 | 说明 |
|------|------|------|
| GET | `/conversations/:conversationId/members` | 列出成员 (含角色) |
| POST | `/conversations/:conversationId/members` | 添加成员 (群组，需密钥轮换) |
| DELETE | `/conversations/:conversationId/members/:memberUserId` | 移除成员/退群 (需密钥轮换) |
| GET | `/conversations/:conversationId/member-keys` | 获取所有成员的设备公钥 (用于加密) |

### 所有权转移
| 方法 | 路径 | 说明 |
|------|------|------|
| POST | `/conversations/:conversationId/owner` | 转让群组所有权 |

### 群组密钥
| 方法 | 路径 | 说明 |
|------|------|------|
| POST | `/conversations/:conversationId/key-versions` | 创建密钥版本 + 上传信封 |
| GET | `/conversations/:conversationId/key-envelopes` | 获取当前用户的密钥信封 |
| GET | `/conversations/:conversationId/events` | 获取对话事件日志 |

### 临时房间
| 方法 | 路径 | 说明 |
|------|------|------|
| POST | `/conversations/temporary-rooms` | 创建临时房间 (返回 10 位房间码，30 分钟有效) |
| POST | `/conversations/temporary-rooms/join` | 通过房间码加入 |

### 消息
| 方法 | 路径 | 说明 |
|------|------|------|
| POST | `/messages` | 发送加密消息 |
| GET | `/messages/:conversationId` | 获取对话消息列表 |
| DELETE | `/messages/:messageId` | 撤回消息 (自己或拥有 admin+ 权限) |

### 附件
| 方法 | 路径 | 说明 |
|------|------|------|
| POST | `/attachments/create-upload-url` | 获取 R2 预签名上传 URL |
| POST | `/attachments/complete` | 确认附件上传完成 |
| GET | `/attachments/:attachmentId/download-url` | 获取预签名下载 URL |

### 同步 (轮询)
| 方法 | 路径 | 查询 | 说明 |
|------|------|------|------|
| GET | `/sync` | `?since=<timestamp>&limit=100` | 增量同步：返回自 since 后的对话/消息/事件 |

### WebSocket
| 方法 | 路径 | 说明 |
|------|------|------|
| WS | `/ws/rooms/:conversationId` | WebSocket 升级到 Durable Object 房间 (骨架) |

---

## 响应码约定

| 状态码 | 说明 |
|--------|------|
| 200 | 成功 |
| 201 | 创建成功 |
| 204 | 无内容 (CORS OPTIONS) |
| 400 | 无效 JSON |
| 401 | 未认证 |
| 403 | 无权限 / CSRF 拒绝 / Turnstile 失败 |
| 404 | 资源不存在 |
| 409 | 冲突 (邮箱已注册/密钥版本过时/房间已满) |
| 413 | 请求体过大 (>256KB) |
| 422 | 验证错误 (Zod 失败/敏感字段被拒) |
| 426 | 需要 WebSocket 升级 |
| 500 | 内部错误 (不暴露堆栈) |

## 错误码 (error.code)

| 错误码 | 场景 |
|--------|------|
| VALIDATION_ERROR | Zod schema 验证失败 |
| INVALID_JSON | 请求体非 JSON |
| SENSITIVE_FIELD_REJECTED | 请求包含敏感字段名 |
| EMAIL_ALREADY_REGISTERED | 注册邮箱已存在 |
| INVALID_CREDENTIALS | 登录凭据错误 |
| UNAUTHORIZED | cookie 缺失/无效/过期 |
| CSRF_ORIGIN_DENIED | Origin 不在白名单 |
| CONVERSATION_NOT_FOUND | 对话不存在 |
| CONVERSATION_ACCESS_DENIED | 无权限操作/非成员 |
| UNSUPPORTED_CONVERSATION_KIND | 操作不支持该对话类型 |
| STALE_KEY_VERSION | 密钥版本过时 |
| DEVICE_NOT_FOUND | 设备不存在 |
| DEVICE_KEY_CONFLICT | 设备密钥 ID 冲突 |
| MESSAGE_NOT_FOUND | 消息不存在 |
| MESSAGE_RECALL_FORBIDDEN | 无权限撤回 |
| ATTACHMENT_NOT_FOUND | 附件不存在 |
| TEMPORARY_ROOM_NOT_FOUND | 临时房间不存在/已过期 |
| TEMPORARY_ROOM_FULL | 临时房间已满 |
| TEMPORARY_ROOM_CLOSED | 临时房间已关闭 |
| KEY_ROTATION_REQUIRED | 群组所有权转移需要密钥轮换 |
| OWNER_TRANSFER_REQUIRED | Owner 退群前需转让所有权 |
| REQUEST_TOO_LARGE | 请求体超过 256KB |
| TURNSTILE_REQUIRED/NOT_CONFIGURED/FAILED | Turnstile 相关 |
| INTERNAL_ERROR | 服务端未处理异常 |
| CONTACT_CODE_UNAVAILABLE | 无法分配唯一联系码 |

---

## 数据类型映射

| TypeScript 类型 | D1 SQL 类型 | 说明 |
|-----------------|-------------|------|
| string (id) | TEXT PRIMARY KEY | `{prefix}_{uuid}` 格式 |
| number | INTEGER | Unix 毫秒时间戳 |
| number (is_active) | INTEGER | 0/1 布尔值 |
| string (JSON) | TEXT | 需序列化/反序列化的字段 |
| string (ciphertext) | TEXT | base64url 编码 |
| string (key) | TEXT | base64url 或 `{alg}:{base64url}` 格式 |

## Current implementation notes (2026-05-22)

- `/users/search` is contact-code-first and production responses omit email by default; `/users/resolve?kind=email` is retained for debug/protected flows.
- `/sync` now includes per-stream `nextCursor` and clients should not advance a final cursor while `hasMore` remains true.
- `/keys/prekeys/consume` consumes one prekey by marking `used_at` before returning it; bulk public prekey reads are legacy/debug only.
- WebSocket room access requires active membership; retained-history members use historical REST reads only.
