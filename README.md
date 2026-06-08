# MySteryPaw / 匿爪

> 面向 Android、iOS 端到端加密聊天 App MVP。  
> Flutter 客户端 + Cloudflare Workers 后端，项目以开源学习、隐私通信实验、个人/小团队自部署为主要使用场景。

[项目官网](https://mysterypaw.dpdns.org) · [后端部署](#后端-cloudflare-workers-部署教程) · [支持开发者](#支持开发者) · [免责声明](#免责声明与服务边界)

---

## 项目简介

MySteryPaw（匿爪）是一款以端到端加密、轻量部署、隐私边界清晰为目标的聊天应用原型。客户端使用 Flutter 构建，后端基于 Cloudflare Workers、D1、R2、Durable Objects 等服务实现。项目当前仍属于 MVP / 实验阶段，适合学习、测试、自部署和二次开发，不应被宣传为生产级安全通信工具。

除基础聊天能力外，项目还设计了危机密码、邮箱模式与离线加密包等辅助隐私功能。危机密码用于在特殊场景下触发预设的保护流程或替代状态，降低敏感内容被直接暴露的风险；邮箱模式用于以更接近异步通信的方式组织联系人与消息，适合低频、延迟容忍的交流场景；离线加密包则用于将内容在本地加密打包后通过其他渠道传递，接收方在获得对应口令或密钥材料后再进行解密。上述功能主要用于增强隐私管理与使用弹性，但不应被理解为绝对安全、反取证、规避监管或生产级保密承诺。

本项目的核心原则是：服务端只负责账号、会话、密文消息、设备公钥、附件元数据与同步流程，不应接收、保存或打印明文消息、用户私钥、共享密钥、会话密钥或密钥备份文件。自定义后端、邮箱模式、离线加密包和危机密码等功能的实际安全性，仍取决于用户设备环境、口令强度、部署配置、传输渠道和具体使用方式。

---

## 功能概览

- Flutter 多端客户端：Android、iOS、Web。
- 账号注册、登录、会话恢复与 HttpOnly Cookie 会话。
- 联系人、聊天会话、消息同步与本地缓存。
- 前台自动同步消息，可配置同步间隔。
- 设备密钥生成、上传公钥、密钥版本管理。
- 本地密钥备份导出，备份密码不上传服务端。
- 邮箱模式与自定义后端 API 设置。
- 应用锁、隐私模糊、通知设置、安全码扫描等隐私辅助功能。
- 文档中心：免责声明、白皮书、普通用户安全说明、部分安全风险提示。
- 打赏开发者页面：微信、支付宝收款码与 USDT 地址。

---

## 当前安全状态

请务必注意：当前项目不是生产级 E2EE。

当前实现不等同于 Signal Protocol，不包含 Double Ratchet、X3DH、MLS，不具备完整前向安全、自动消息密钥轮换、完整多设备信任模型或成熟安全码验证机制。解密失败、缺少本地私钥或 header 不匹配时，客户端应 fail-closed，不应将密文当作明文展示。

当前一对一加密属于基础 MVP：设备本地生成身份密钥与加密密钥，消息发送前派生共享秘密并生成密文。后续如需面向生产环境使用，应重新设计正式威胁模型、安全码验证、密钥轮换、设备迁移、群组加密和附件加密流程。

---

## 技术栈

| 层级 | 技术 |
| --- | --- |
| 客户端 | Flutter、Dart、Material 3、Riverpod、go_router、Dio、flutter_secure_storage |
| 加密/本地能力 | cryptography、crypto、sqflite、shared_preferences、local_auth、screen_protector |
| 后端 | Cloudflare Workers、Hono、Zod、D1、R2、Durable Objects |
| 工程化 | TypeScript、pnpm、Wrangler、Vitest、ESLint、Prettier |

---

## 目录结构

```text
E2EE-Chat-MySteryPaw/
  apps/
    flutter_app/        # Flutter 客户端
    worker/             # Cloudflare Workers 后端
  packages/
    shared/             # 共享类型/工具
    db/                 # D1 migration
    config/             # 共享配置
  docs/                 # 项目文档，如仓库内存在
```

Flutter 客户端不放入 pnpm workspace，使用 `apps/flutter_app/pubspec.yaml` 管理依赖与资源。Worker 与 TypeScript packages 使用 pnpm 管理。

---

## 项目官网

- 官网：https://mysterypaw.dpdns.org
- 后端 API：以你部署后的 Worker 域名为准；当前项目配置中出现过 `https://api.mysterypawapi.dpdns.org` 作为生产环境允许来源之一。
- 反馈表单、下载页、免责声明页等内容建议统一从官网入口进入，避免用户访问到旧链接或非官方镜像。

---

## 支持开发者

你的打赏将用于服务器、域名、开发测试设备、文档维护和后续功能迭代。所有打赏均为自愿行为，不构成购买服务、会员资格、可用性承诺、技术支持承诺或任何形式的合同义务。

### 微信 / 支付宝

> 以下图片路径对应 Flutter 项目中的收款码资源。若 GitHub 页面未显示，请确认图片文件已经实际提交到仓库。

| 微信 | 支付宝 |
| --- | --- |
| <img src="apps/flutter_app/assets/about/donate_wechat.png" width="220" alt="微信收款码"> | <img src="apps/flutter_app/assets/about/donate_alipay.png" width="220" alt="支付宝收款码"> |
| `apps/flutter_app/assets/about/donate_wechat.png` | `apps/flutter_app/assets/about/donate_alipay.png` |

### USDT

USDT 地址如下。请在转账前自行确认链、地址和金额；区块链转账通常无法撤回。

```text
0xb8D0364EC828bdf4aB6A05a52B363421dD2A42E6
```

> 该地址在项目中以 ETH / ERC20 地址形式保存。若你使用交易所或钱包转账，请确认其支持对应网络，避免误转。

---

## 相关文档

项目内置文档中心包含以下文档资源，推荐在 GitHub、官网、App 内同时展示入口：

| 文档 | 用途 | 资源路径 |
| --- | --- | --- |
| 免责声明与服务边界 | 项目定位、非承诺事项、地区边界、合规与自担风险 | `apps/flutter_app/assets/about/mysterypaw_disclaimer_service_boundary.docx` |
| 匿爪白皮书 | 产品目标、架构边界、安全说明与路线图 | `apps/flutter_app/assets/about/nikua_whitepaper.pdf` / `apps/flutter_app/assets/about/nikua_whitepaper.docx` |
| 普通用户版安全与隐私白皮书 | 面向普通用户解释安全与隐私边界 | `apps/flutter_app/assets/about/MySteryPaw_E2EE_普通用户版安全与隐私白皮书.docx` |
| 部分安全风险提示 | 邮箱模式、自定义后端 API 与部分使用风险提示 | `apps/flutter_app/assets/about/部分安全风险提示.docx` |

---

## 后端 Cloudflare Workers 部署教程

### 1. 前置条件

请先准备：

- Node.js 22+
- pnpm 10+
- Cloudflare 账号
- Wrangler
- Flutter SDK stable
- Android Studio / Android SDK，如需构建 Android

推荐使用项目锁定的 pnpm 版本：

```bash
corepack enable
corepack prepare pnpm@10.33.3 --activate
```

### 2. 安装依赖

```bash
git clone https://github.com/Matusimasinnji/E2EE-Chat-MySteryPaw.git
cd E2EE-Chat-MySteryPaw
pnpm install
pnpm cf:types
```

### 3. 创建本地 Worker secret

在 `apps/worker/.dev.vars` 中写入：

```env
SESSION_TOKEN_SECRET=replace-with-long-random-dev-secret
```

不要把 `.dev.vars`、Cloudflare token、keystore、签名文件、密钥、钱包私钥提交到仓库。

### 4. 本地启动 Worker

```bash
pnpm worker:dev
```

健康检查：

```bash
curl http://127.0.0.1:8787/health
```

### 5. 本地 D1 migration

```bash
pnpm db:migrate:local
```

### 6. 创建 Cloudflare D1 数据库

```bash
cd apps/worker
pnpm wrangler d1 create e2ee-chat-production
```

把命令输出的 `database_id` 写入 `apps/worker/wrangler.jsonc` 的生产环境 D1 配置中：

```jsonc
"d1_databases": [
  {
    "binding": "DB",
    "database_name": "e2ee-chat-production",
    "database_id": "替换成你的 database_id",
    "migrations_dir": "../../packages/db/migrations"
  }
]
```

然后执行远端 migration：

```bash
cd ../..
pnpm db:migrate:remote
```

### 7. 创建 Cloudflare R2 Bucket

```bash
cd apps/worker
pnpm wrangler r2 bucket create e2ee-chat-attachments-dev
pnpm wrangler r2 bucket create e2ee-chat-attachments-production
```

R2 Bucket 默认不公开。附件上传和访问应通过 Worker 控制，不建议直接公开 Bucket。

### 8. 配置生产环境变量

打开 `apps/worker/wrangler.jsonc`，重点检查：

```jsonc
"env": {
  "production": {
    "vars": {
      "APP_ENV": "production",
      "ALLOWED_ORIGINS": "https://你的前端域名,https://你的官网域名",
      "COOKIE_SECURE": "true",
      "TURNSTILE_ENABLED": "true",
      "R2_BUCKET_NAME": "e2ee-chat-attachments-production",
      "R2_ACCOUNT_ID": "替换成你的 Cloudflare Account ID"
    }
  }
}
```

注意：

- `ALLOWED_ORIGINS` 必须写你的真实前端域名，不能随意使用 `*` 搭配 credentials。
- `COOKIE_SECURE=true` 适用于 HTTPS 生产环境。
- `TURNSTILE_ENABLED=true` 时，前端必须提供 Turnstile token，后端必须配置 `TURNSTILE_SECRET_KEY`。
- fork 或自部署时，应替换项目作者的 Cloudflare 资源 ID。

### 9. 写入生产 secret

```bash
cd apps/worker
pnpm wrangler secret put SESSION_TOKEN_SECRET
pnpm wrangler secret put TURNSTILE_SECRET_KEY
```

若你明确使用 Wrangler environment 部署生产环境，可使用：

```bash
pnpm wrangler secret put SESSION_TOKEN_SECRET --env production
pnpm wrangler secret put TURNSTILE_SECRET_KEY --env production
```

### 10. 部署 Worker

项目根目录脚本：

```bash
pnpm worker:deploy
```

等价于 Worker 包内的：

```bash
cd apps/worker
pnpm wrangler deploy
```

如果你想强制使用 `env.production`，请手动执行：

```bash
cd apps/worker
pnpm wrangler deploy --env production
```

或将 `apps/worker/package.json` 中的部署脚本改为：

```json
"deploy": "wrangler deploy --env production"
```

部署完成后再次检查：

```bash
curl https://你的-worker-域名/health
```

---

## Flutter 客户端运行与构建

### Web 本地调试

```bash
cd apps/flutter_app
flutter pub get
flutter run -d chrome --dart-define=API_BASE_URL=/api
```

如果 Flutter 版本不支持项目内的代理配置，可直接指定 Worker 地址：

```bash
flutter run -d chrome --web-port=8081 --dart-define=API_BASE_URL=http://127.0.0.1:8787
```

### Android 模拟器

```bash
cd apps/flutter_app
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8787
```

Android 模拟器中的 `localhost` 指模拟器自身，访问宿主机本地 Worker 应使用 `10.0.2.2`。

### Android 真机

手机和电脑连接同一 Wi‑Fi 后，用电脑局域网 IP：

```bash
flutter run -d <device-id> --dart-define=API_BASE_URL=http://192.168.x.x:8787
```

### 构建 Web

```bash
cd apps/flutter_app
flutter build web --dart-define=API_BASE_URL=https://你的-worker-域名
```

输出目录：

```text
apps/flutter_app/build/web/
```

### 构建 APK

```bash
cd apps/flutter_app
flutter build apk --release --dart-define=API_BASE_URL=https://你的-worker-域名
```

输出目录：

```text
apps/flutter_app/build/app/outputs/flutter-apk/
```

---


## 免责声明与服务边界

本项目及其官方服务、文档、网站、App、仓库、发布包、示例后端、反馈表单、收款码、社群交流内容，均按“现状”和“可用状态”提供。项目维护者不对功能完整性、持续可用性、数据保存、故障恢复、更新频率、兼容性、安全等级、适销性、特定用途适用性作出任何明示或默示保证。

本项目当前不构成生产级安全通信服务，不构成应急通信、危机干预、法律意见、合规意见、金融服务、投资建议、医疗建议、心理咨询或任何专业服务。你应自行评估使用风险，并自行承担部署、访问、使用、修改、分发、二次开发和传播所产生的责任。

本项目的官方服务不面向中华人民共和国大陆地区用户提供、销售、运营、维护、客户支持、技术支持、合规支持、服务等级承诺、可用性保障、更新保障、数据保存保障、故障恢复保障或任何形式的官方服务。本声明中的“中国大陆地区”仅指 Mainland China，不包括香港特别行政区、澳门特别行政区和台湾地区。

项目中出现的中文界面、中文文档、中文说明、中文社群交流或中文开发者联系方式，仅为全球中文使用者阅读便利，不表示维护者向中国大陆地区用户发出要约、招揽、推广、运营或提供服务。

若你位于中国大陆地区，或你的访问、下载、部署、使用、运营、分发、转发、传播、修改、二次开发行为受中国大陆法律法规、监管要求、平台规则或第三方权利限制，你应自行确认合规性，并停止使用任何官方服务。因你自行访问、下载、部署、使用、运营、分发、传播或二次开发造成的任何后果，由你自行承担。

---

## 自部署者责任

自部署者应自行负责：

- Cloudflare 账号、域名、D1、R2、Worker、Turnstile 等资源配置。
- CORS allowlist、Cookie Secure、CSRF、防刷、日志脱敏等安全配置。
- 自己部署环境中的数据安全、密钥安全和访问控制。
- 所在地区的法律合规、平台规则和第三方权利限制。
- 向最终用户充分披露服务边界、隐私风险、可用性风险和安全限制。

本仓库提供的是代码与文档参考，不替任何自部署者承担运营责任、合规责任或用户支持责任。

---

## 开发命令速查

```bash
# 安装依赖
pnpm install

# 生成 Cloudflare 类型
pnpm cf:types

# Worker 本地开发
pnpm worker:dev

# D1 migration
pnpm db:migrate:local
pnpm db:migrate:remote

# 类型检查与测试
pnpm typecheck
pnpm test

# 部署 Worker
pnpm worker:deploy

# Flutter 依赖
cd apps/flutter_app
flutter pub get
```

---

## License

本项目采用 **MySteryPaw Attribution License v1.0**。

你可以使用、复制、修改和分发本项目，但必须保留原作者署名、原项目地址、许可证文本和免责声明，不得移除或弱化来源说明，也不得冒充官方版本。

原项目地址：

https://github.com/Matusimasinnji/E2EE-Chat-MySteryPaw

详见仓库根目录的 [`LICENSE`](./LICENSE) 文件。