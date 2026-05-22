# e2ee-chat

## Current MVP Safety Boundary

This project is still a basic E2EE MVP. It is not Signal Protocol, does not implement Double Ratchet, does not implement X3DH, does not implement MLS, has no forward secrecy, has no automatic message key rotation, has no complete multi-device trust model, and has no safety-code verification. Do not use this scaffold for production secure communication.

The Worker must only receive and store encrypted message material such as `ciphertext`, `nonce`, and `headerJson` / `header_json`, plus device public keys and attachment metadata. It must not receive or store plaintext messages, private keys, shared secrets, session keys, or key backup files.

## Message Auto Sync

- The Flutter app starts foreground message polling after login.
- The default polling interval is 10 seconds.
- The settings page can turn auto sync off or choose 5, 10, 30, or 60 seconds.
- The app pauses polling while it is in the background and syncs immediately when it returns to the foreground.
- The conversation detail page requests sync more frequently while it is open, while the shared controller prevents overlapping sync requests.
- Polling is not push notification. If the app is closed, Web/Android/iOS clients will not receive messages in real time.
- A later production design can add FCM, APNs, or Web Push.

## Key Backup MVP

- Device private keys remain local and are stored through `flutter_secure_storage`.
- Key backup export encrypts the whole local keyring locally with a user-provided backup password.
- The backup file is not uploaded to the Worker.
- The backup password is never saved and cannot be recovered.
- Losing the backup password means the encrypted backup cannot restore the device keys.
- Anyone who obtains both the encrypted backup JSON and the backup password can restore the device keys.
- Web backup handling is weaker than a native app because the first MVP shows copyable encrypted JSON instead of a native secure file flow.
- Production use needs a more formal backup and recovery design.

## Device Key Versions

- Device public keys are not expected to change during normal app use.
- A new key version is created only when the user explicitly generates, imports, or rotates device keys.
- Public keys can be public. The Worker stores device public key history with one active key per device.
- Private keys stay local in a Flutter keyring under `flutter_secure_storage`; old private key versions are kept so old messages can still be decrypted.
- New messages are encrypted only to the current active key.
- Old messages use `headerJson.senderKeyId` / `headerJson.recipientKeyId` to find the matching local private key.
- Rotating to a new public key does not break old messages as long as the old local private key remains in the keyring.
- Deleting an old private key can make old messages impossible to decrypt.

一款面向 Android、iOS、Web 的端到端加密聊天 App MVP 骨架。前端使用 Flutter，后端只使用 Cloudflare Workers、D1、R2、Durable Objects 等免费层可用能力。

## 当前安全状态

当前项目不是生产级 E2EE。它没有实现 Signal、Double Ratchet、X3DH 或 MLS。Flutter crypto adapter 必须 fail-closed：解密失败、缺少本地私钥或 header 不匹配时不会把密文当明文显示。

当前一对一消息只实现基础加密 MVP：设备本地生成 Ed25519 identity public key 和 X25519 encryption public key，消息发送前用 X25519 派生共享秘密并用 ChaCha20-Poly1305 生成密文。它不是 Signal Protocol；没有 Double Ratchet；没有前向安全；没有消息密钥轮换；没有多设备完整信任模型；没有安全码验证；不能用于生产安全通信。

服务端只按 schema 接收和保存 `ciphertext`、`nonce`、`header_json`、设备 public key、附件 metadata。服务端不接收、不保存、不打印明文消息、用户私钥、shared secret 或 session key。

## 技术栈

- Flutter stable、Dart、Material 3
- Riverpod、go_router、Dio、flutter_secure_storage
- Cloudflare Workers、Hono、Zod、D1、R2、Durable Objects
- TypeScript、pnpm、Vitest、Wrangler

## 目录结构

```text
e2ee-chat/
  apps/
    flutter_app/
    worker/
  packages/
    shared/
    db/
    config/
  docs/
```

`apps/flutter_app` 不在 pnpm workspace 内，使用 Flutter 自己的 `pubspec.yaml` 管理。Worker 和 TypeScript packages 使用 pnpm 管理。

## 安装前置条件

- Node.js 22+
- pnpm 10+
- Flutter SDK stable
- Android Studio 和 Android SDK
- Chrome 或 Edge
- Wrangler

## 初始化命令

```bash
cd e2ee-chat
pnpm install
pnpm cf:types
```

## 创建本地 Worker secret

在 `apps/worker/.dev.vars` 写入：

```env
SESSION_TOKEN_SECRET=replace-with-long-random-dev-secret
```

不要把 `.dev.vars`、token、keystore、Cloudflare credential 提交到仓库。

## 启动 Worker

```bash
pnpm worker:dev
```

健康检查：

```bash
curl http://127.0.0.1:8787/health
```

## 运行本地 D1 migration

```bash
pnpm db:migrate:local
```

## 启动 Flutter Web

```bash
cd apps/flutter_app
flutter pub get
flutter run -d chrome --dart-define=API_BASE_URL=/api
```

项目包含 `web_dev_config.yaml`：

```yaml
server:
  port: 8081
  proxy:
    - target: "http://127.0.0.1:8787/"
      prefix: "/api/"
      replace: "/"
```

如果当前 Flutter 版本不支持该配置，使用备用命令：

```bash
flutter run -d chrome --web-port=8081 --dart-define=API_BASE_URL=http://127.0.0.1:8787
```

## 启动 Android 模拟器

```bash
cd apps/flutter_app
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8787
```

Android 模拟器里的 `localhost` 指的是模拟器自己。`10.0.2.2` 是 Android 模拟器访问宿主机的特殊地址，所以 Worker 在电脑的 `127.0.0.1:8787` 启动后，模拟器要用 `http://10.0.2.2:8787`。

## Android 真机局域网 IP

电脑和手机连接同一 Wi-Fi，找到电脑局域网 IP，例如 `192.168.x.x`，然后运行：

```bash
flutter run -d <device-id> --dart-define=API_BASE_URL=http://192.168.x.x:8787
```

本地 Worker 的 CORS allowlist 默认只包含 Web 本地地址。真机调试时需要在 Worker 配置里加入对应 Origin 或使用同源代理。

## 构建 Web

```bash
cd apps/flutter_app
flutter build web --dart-define=API_BASE_URL=https://your-worker-url.workers.dev
```

输出目录：

```text
apps/flutter_app/build/web/
```

## 部署 Web 到 Cloudflare Pages

```bash
cd apps/flutter_app
npx wrangler pages project create e2ee-chat-web
npx wrangler pages deploy build/web --project-name=e2ee-chat-web
```

## 构建 APK

Debug APK：

```bash
cd apps/flutter_app
flutter build apk --debug
```

Release APK：

```bash
flutter build apk
```

Split APK：

```bash
flutter build apk --split-per-abi
```

APK 输出路径：

```text
apps/flutter_app/build/app/outputs/flutter-apk/
```

## 构建 AAB

```bash
cd apps/flutter_app
flutter build appbundle
```

AAB 输出路径通常为：

```text
apps/flutter_app/build/app/outputs/bundle/release/app-release.aab
```

具体文件名以 Flutter 输出为准，也可能显示为 `app.aab`。

## 部署 Worker

先在 Cloudflare Dashboard 或 Wrangler 中创建 D1、R2，并更新 `apps/worker/wrangler.jsonc` 的生产资源 ID。secret 使用 Wrangler 注入：

```bash
cd apps/worker
pnpm wrangler secret put SESSION_TOKEN_SECRET
pnpm wrangler secret put TURNSTILE_SECRET_KEY
```

部署：

```bash
cd ../..
pnpm worker:deploy
```

## 创建 D1

```bash
cd apps/worker
pnpm wrangler d1 create e2ee-chat-production
```

将输出的 `database_id` 写入 `wrangler.jsonc` 的生产配置，然后执行远端 migration：

```bash
cd ../..
pnpm db:migrate:remote
```

所有 SQL 必须通过 D1 `prepare().bind()` 绑定用户输入，禁止拼接用户输入。

## 创建 R2

```bash
cd apps/worker
pnpm wrangler r2 bucket create e2ee-chat-attachments-dev
pnpm wrangler r2 bucket create e2ee-chat-attachments-production
```

R2 bucket 默认私有。Worker 当前不代理文件二进制，`/attachments/create-upload-url` 返回 MVP 占位结构；生产前应实现短期 presigned PUT URL 或等价安全上传流程。

## Turnstile 本地与生产区别

本地：

```env
TURNSTILE_ENABLED=false
```

注册和登录不显示 Turnstile token 输入框，也不要求用户手填 token。

生产：

```env
TURNSTILE_ENABLED=true
```

前端必须由 Turnstile 组件生成 token，服务端用 `TURNSTILE_SECRET_KEY` 验证。不要把 Turnstile secret 写入代码或响应。

## 安全边界

- Web session 使用 HttpOnly cookie，不把 token 存到 localStorage。
- Native 高敏感小数据必须走 secure storage adapter。
- `sessions` 表只保存 `token_hash`，不保存原始 token。
- cookie 名为 `e2ee_session`，本地 `COOKIE_SECURE=false`，生产 `COOKIE_SECURE=true`。
- CORS 使用 allowlist，禁止 wildcard origin 加 credentials。
- API 响应统一为 `{ ok: true, data }` 或 `{ ok: false, error }`。
- 不返回 stack trace。
- 不打印 request body、cookie、Authorization、session token、Turnstile token、R2 URL、ciphertext、nonce、header_json、private key。
- Durable Objects 只做 room-level skeleton，不做全局在线状态或大规模 presence。

## 未完成事项

- 生产级 E2EE 协议设计与实现。
- 设备密钥生成、私钥安全保存、prekey 发布与消费。
- 消息发送链路的真实加密与解密。
- R2 短期上传 URL 或等价上传流程。
- WebSocket session expiry check、速率限制、消息广播。
- Cloudflare 生产环境分离配置。
- iOS 官方 Flutter platform 模板需要用本机 Flutter CLI 生成并验证。

## 下一步开发计划

1. 用 Flutter SDK 运行 `flutter create . --platforms=android,ios,web --org com.e2eechat` 补齐官方 platform 模板并保留现有 `lib/`。
2. 完成 Worker 生产环境 `wrangler.jsonc` env 分层。
3. 设计 E2EE 协议边界和 threat model。
4. 实现 secure storage adapter 中的私钥 handle 存取。
5. 实现 identity key/prekey 真实生成和上传。
6. 实现消息加密后再调用 `POST /messages`。
7. 实现密文消息本地缓存和增量同步。
8. 实现 R2 安全上传 URL。
9. 扩展 Durable Object 房间广播和 session expiry check。
10. 增加端到端集成测试与移动端构建 CI。

## Current implementation notes (2026-05-22)

- Run D1 migrations with `wrangler d1 migrations apply` so `0001_initial.sql` through `0006_schema_repair.sql` execute in order.
- WebSocket currently delivers room events/heartbeats and should be paired with `/sync`; it is not a full realtime sync replacement.
- This E2EE scaffold remains below Signal/MLS security. `keySignature` adds a minimal signed device-key binding, but full Safety Number / QR verification remains future work.
- Attachment crypto is still incomplete in `CryptoAdapter.encryptAttachment` / `decryptAttachment`.
