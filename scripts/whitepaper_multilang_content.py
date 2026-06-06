from __future__ import annotations

from copy import deepcopy

from opencc import OpenCC


def section(label, title, paragraphs, note=None, tables=None):
    return {
        "label": str(label),
        "title": title,
        "paragraphs": paragraphs,
        "note": note,
        "tables": tables or [],
    }


def table(rows, widths, font_size=9):
    return {"rows": rows, "widths": widths, "font_size": font_size}


ZH_HANS = {
    "cover": {
        "kicker": "PUBLIC VERSION",
        "status": "开源、实验性、MVP / 技术预览",
        "subtitle": "面向用户的安全透明说明",
        "year": "2026",
        "title": "匿爪 E2EE 聊天白皮书",
        "summary": "本白皮书说明该项目在现阶段如何处理消息内容、设备密钥、附件与本地防护，并明确哪些风险无法仅靠当前实现消除。",
        "quote": "隐私不是功能开关。它应该是系统默认的边界。",
        "cards": [
            ("PROJECT", "匿爪 / E2EE Chat\n端到端加密聊天项目"),
            ("STATUS", "开源、实验性、MVP\n技术预览版本"),
            ("AUDIENCE", "技术用户、安全敏感用户\n隐私关注者、研究者"),
            ("PRINCIPLE", "少收集、少暴露、少信任\n可验证、可解释、可回滚"),
        ],
        "footer_left": "Whitepaper",
        "footer_right": "Security by design, not by promise.",
    },
    "footer": "匿爪 E2EE 白皮书",
    "sections": [
        section(
            "1",
            "摘要",
            [
                "这份白皮书面向普通用户、技术读者和安全敏感用户，重点不是宣传“绝对安全”，而是把当前产品到底做了什么、由谁负责什么、服务器能看到什么、以及哪些风险仍然存在，尽可能讲清楚。",
                "匿爪（E2EE Chat）是一个开源、实验性、MVP / 技术预览版本的端到端加密聊天项目。它支持 Android、iOS 和 Web，前端采用 Flutter，后端采用 Cloudflare Workers、D1、R2 与 Durable Objects。",
            ],
            note="核心边界：服务端只保存加密后的消息、必要的元数据和对象存储引用，不应接收、保存或打印明文消息、用户私钥、共享秘密或密钥备份原文。",
        ),
        section(
            "2",
            "项目定位与发布边界",
            [
                "匿爪的定位很明确：它是一个面向全球开源社区的端到端加密聊天项目原型，目标是把“默认加密、默认最小暴露、默认本地保护”做成可运行的产品体验，而不是先做一个复杂但难以解释的封闭系统。",
                "它面向的是愿意理解系统边界、愿意自己验证安全状态的技术用户，而不是以“合规交付、法务保全、审计留痕、企业级连续性承诺”为主要诉求的机构用户。当前版本不应被用于高风险通信、生产级保密通信、商业合规通信、医疗、法律、金融、政务或其他对稳定性、可用性和取证要求极高的场景。",
            ],
        ),
        section(
            "3",
            "产品能力总览",
            [
                "从用户视角看，匿爪已经不是一个单纯的“聊天界面”，而是一套围绕身份、设备、会话、附件、通知、备份和本地隐私保护拼出来的最小闭环。下面的表格把当前已实现或已预留的能力按业务层级拆开。",
            ],
            tables=[
                table(
                    [
                        ["能力域", "主要功能", "实现状态", "备注"],
                        ["账号与认证", "注册、登录、访客、登出、修改邮箱/密码、HttpOnly 会话 Cookie", "已实现", "Web 不使用 localStorage 保存 token"],
                        ["设备与密钥", "设备注册、设备公钥上传、设备密钥版本、密钥备份、二维码导入导出", "已实现", "支持多密钥记录与本地 keyring"],
                        ["联系人与搜索", "按 contact code / email 解析用户、联系人本地保存、备注与阻止", "已实现", "生产响应默认更偏向 contact code"],
                        ["聊天与群组", "1:1 聊天、群聊、群组密钥版本、成员增减、所有权转移、消息撤回", "已实现", "保留历史是显式策略，不是默认赠送"],
                        ["临时房间", "10 位房间码、30 分钟有效、人数上限", "已实现", "面向临时协作场景"],
                        ["附件", "预签名上传/下载、R2 对象存储、客户端附件加密", "已实现", "服务端只见对象键与元数据"],
                        ["同步与通知", "轮询同步、通知透传、前后台同步策略", "已实现", "不是完整 push 方案"],
                        ["隐私与防窥", "应用锁、截图/录屏检测、屏幕模糊、通知隐私模式", "已实现", "原生安全屏幕仅在 iOS/Android 生效"],
                        ["扩展模式", "邮箱模式、OTA 更新、多语言、相关文档", "已实现", "属于增强体验和分发能力"],
                    ],
                    [1.55, 1.75, 1.0, 2.2],
                )
            ],
        ),
        section(
            "4",
            "系统架构与部署边界",
            [
                "系统分为 Flutter 客户端、Cloudflare Worker 后端、D1 数据库、R2 对象存储和 Durable Objects 房间协调层五个核心面。客户端负责 UI、同步策略、设备密钥、本地缓存和大部分加密动作；Worker 负责认证、校验、密文存储、成员管理和对象签名 URL；D1 保存关系型元数据；R2 保存附件密文；Durable Objects 只做房间级协调，不承担全局在线状态。",
                "Web、Android、iOS 三个平台共享同一套业务后端，但平台细节并不对称：Web 使用 Cookie 与浏览器网络栈，原生端使用安全存储、通知、本机文件访问和屏幕保护能力。白皮书不能把三个平台一概而论为同一“安全姿势”，只能说它们共享同一产品逻辑。",
            ],
            tables=[
                table(
                    [
                        ["层", "实现内容", "边界说明"],
                        ["Flutter 客户端", "路由、状态管理、加密、通知、应用锁、UI", "负责本地体验与加密前处理，不等于可信执行环境"],
                        ["Worker", "Hono 路由、Zod 验证、认证、会话、群组与附件元数据", "不接收明文，也不应保存私钥或共享秘密"],
                        ["D1", "用户、会话、设备、对话、消息、附件、群组版本与事件", "只保存结构化元数据与密文指针"],
                        ["R2", "附件对象", "默认私有，按预签名 URL 访问"],
                        ["Durable Objects", "房间 WebSocket 升级、事件广播、断连协调", "是协调层，不是全局在线状态系统"],
                    ],
                    [1.6, 2.95, 1.95],
                )
            ],
        ),
        section(
            "5",
            "后端实现：认证、路由、校验与存储",
            [
                "后端以 `apps/worker/src/app.ts` 为入口，Hono 应用挂载了请求 ID、CORS、安全响应头、请求体大小限制、CSRF 保护和会话认证等中间件。所有公开输入都先过 Zod schema，再进入业务逻辑；所有 SQL 查询都走参数化预编译，避免把用户输入直接拼接进 SQL。",
                "后端存储层由 D1 SQLite 承担。核心表包括 users、sessions、devices、identity_keys、prekeys、device_keys、conversations、conversation_members、messages、attachments，以及群组/临时房间扩展表。日志采用结构化 JSON 输出，并刻意避开敏感数据字段。",
            ],
        ),
        section(
            "6",
            "Flutter 客户端：路由、状态与用户体验",
            [
                "Flutter 客户端是产品体验的中心。它使用 Riverpod 管状态、go_router 管路由、Dio 管网络、flutter_secure_storage 管敏感数据，并以 Material 3 主题构建跨平台外观。应用启动时会尝试恢复会话、恢复 API 基地址、恢复本地密钥状态和同步策略，然后决定跳转到聊天、登录还是引导页。",
                "路由结构分成聊天、联系人、邮箱和我的四个主分支，并额外挂出设置、通知设置、设备密钥、截图二维码扫描、应用锁和更新页。匿爪不是只有“发消息”这一条线，而是把账号管理、密钥管理、隐私设置和分发更新都纳入了主产品。",
            ],
        ),
        section(
            "7",
            "身份、设备与密钥管理",
            [
                "客户端在本地生成 Ed25519 身份签名密钥和 X25519 加密密钥，并将私钥保存在安全存储中。服务端保存的是设备公钥历史、活跃标记和必要的签名信息，而不是用户私钥。设备密钥会被写入带前缀的 keyring 结构，支持多版本并保留旧版本以便继续解密历史消息。",
                "安全码并不是“魔法验证”。它只是让双方可以把身份指纹、设备指纹和签名关系做一次可读、可比对的人工确认。它能提高信任建立的可解释性，但不能替代完整的安全通信生态或第三方审计。",
            ],
            tables=[
                table(
                    [
                        ["能力", "实现", "安全意义"],
                        ["设备密钥生成", "本地生成 Ed25519 + X25519 密钥对", "身份签名与消息加密职责分离"],
                        ["设备密钥上传", "POST /me/device-keys，附带 keySignature", "让服务端知道这个公钥确实来自该本地 keyring"],
                        ["安全码 / QR", "生成双人安全码和可签名 QR 描述", "给用户一个轻量级的人工验证工具"],
                        ["密钥备份", "PBKDF2-HMAC-SHA256 + AES-256-GCM", "把本地 keyring 以二次加密形式导出"],
                        ["多设备保留", "同一账号可保存多个 keyId", "旧消息不必因为新设备加入而立刻失效"],
                    ],
                    [1.3, 3.1, 2.1],
                )
            ],
        ),
        section(
            "8",
            "消息、群组、同步与附件",
            [
                "一对一消息采用 X25519 ECDH 派生共享秘密，再经 HKDF-SHA256 派生消息密钥，最后用 ChaCha20-Poly1305 对正文加密。消息头部会放入 AAD，服务端保存 ciphertext、nonce 和 headerJson，但不会得到明文。客户端解密失败时会明确显示“消息无法解密”，而不是把损坏数据伪装成内容。",
                "群聊不是把所有人塞进同一个长久不变的密钥里，而是使用群组密钥版本和成员设备信封来做管理。成员增减、所有权转移、退出保留历史、截图保护开启/关闭等操作都会产生事件和密钥轮换痕迹。附件加密在客户端完成，服务端通过预签名 URL 只负责把对象放进 R2。消息同步当前以轮询为主，间隔可在 5、10、30、60 秒及关闭之间切换。",
            ],
            tables=[
                table(
                    [
                        ["场景", "流程", "说明"],
                        ["1:1 消息", "发送方加密 -> Worker 保存密文 -> 接收方轮询/通知取回 -> 本地解密", "服务端不看正文"],
                        ["群聊", "群组密钥版本 -> 每设备信封 -> 成员本地解封 -> 群消息加密", "成员变化触发轮换"],
                        ["附件", "客户端加密 -> R2 预签名上传 -> 完成确认 -> 下载后本地解密", "对象存储只见密文对象"],
                        ["同步", "轮询 /sync 获取对话、消息、事件增量", "WebSocket 只是协调补充，不是完整实时协议"],
                    ],
                    [1.4, 2.9, 2.2],
                )
            ],
        ),
        section(
            "9",
            "隐私保护、应用锁与本地安全",
            [
                "匿爪的本地安全不是单一开关，而是一组叠层防护：应用锁、屏幕防窥、截图/录屏感知、通知隐私模式、对话级 privacy blur、以及安全存储中的会话和密钥缓存。用户可以把这些开关分别作用到全局或单个对话。",
                "应用在后台时可自动模糊遮罩，返回前台后按配置恢复；当系统检测到截图或屏幕录制时，也会触发本地遮罩，并尽力向会话发送截图通知事件。本地消息缓存、附件缓存和部分设置缓存尽量走安全存储或受控缓存路径，而不是简单把敏感内容写进明文数据库。",
            ],
            tables=[
                table(
                    [
                        ["机制", "实现", "说明"],
                        ["应用锁", "PIN、图案、密码、生物识别、危机密码、失败擦除", "用于防止他人拿到设备后的随手访问"],
                        ["屏幕安全", "原生 secure screen + Flutter 遮罩", "iOS / Android 可用，Web 端依赖浏览器环境"],
                        ["截图与录屏", "系统事件监听 + 事件广播", "检测到后可记录并通知会话"],
                        ["通知隐私", "隐藏全部 / 只显示会话 / 显示预览 / 自定义内容", "避免锁屏暴露正文"],
                        ["对话本地设置", "备注、置顶、是否自动解密、是否保留明文缓存等", "每个用户独立存储"],
                    ],
                    [1.45, 2.85, 2.0],
                )
            ],
        ),
        section(
            "10",
            "邮箱模式、更新与多语言",
            [
                "邮箱模式不是普通聊天的别名，而是一个独立的“加密包 + 邮件传输”辅助通道。客户端可以把公钥包导出为二维码或文件，把加密消息包装成 `.e2eepkg` 附件，然后通过 SMTP/IMAP 直接投递与拉取。这个模式主要存在于原生端，Web 端不支持直接 SMTP/IMAP 连接。",
                "更新能力采用 manifest 拉取、APK 下载、缓存保存和手动安装的方式实现。它不是一个云端商店式分发系统，而是面向实验项目的轻量 OTA 管道。多语言支持目前包含简体中文、繁体中文、英文和日文四个语系，说明这是一款面向更广泛社区的公开项目，而不是只面向单一地区的封闭产品。",
            ],
            tables=[
                table(
                    [
                        ["邮箱模式能力", "实现", "说明"],
                        ["公钥包导入导出", "粘贴、文件、二维码、分享", "便于离线配对或跨通道分发"],
                        ["邮件发送/接收", "直接 SMTP / IMAP 会话", "以原生端为主，Web 不支持直接连线"],
                        ["加密包格式", "v4 采用 X25519 + HKDF + ChaCha20-Poly1305", "内层消息和外层包都带签名/哈希字段"],
                        ["收件箱轮询", "定时拉取最近邮件", "用于显示经邮件传递的加密包消息"],
                    ],
                    [1.55, 2.15, 2.8],
                )
            ],
        ),
        section(
            "11",
            "数据模型与接口概览",
            [
                "数据模型集中在 D1 SQLite 中，通过多次迁移逐步扩展。除了初始的用户、会话、设备、消息和附件表之外，后续迁移又加入了联系码、群组密钥版本、事件日志、临时房间、退出保留历史、截图保护和截图保护禁用审批等结构。",
                "响应格式统一为 `{ ok, data, error }`，错误对象携带 code、message 与 requestId。公开接口包括注册、登录、访客、logout、/me、/users/resolve、/devices、/keys/prekeys、/conversations、/messages、/attachments、/sync 和 /ws。这里最值得强调的不是“接口多”，而是每个接口都只暴露它需要暴露的最小元数据。",
            ],
            tables=[
                table(
                    [
                        ["表 / 结构", "用途", "说明"],
                        ["users / sessions", "账号与会话", "邮箱、显示名、联系码、访客标识、会话哈希"],
                        ["devices / device_keys / identity_keys", "设备与密钥历史", "保存设备公钥和活跃版本，不保存私钥"],
                        ["prekeys", "一次性 prekey", "用于接收方设备初始化握手"],
                        ["conversations / conversation_members", "对话与成员", "支持 direct、group、temporary、retain history"],
                        ["conversation_key_versions / envelopes / events", "群组密钥版本与审计事件", "把轮换过程显式化"],
                        ["messages", "密文消息", "含 header_json、nonce、ciphertext、key_version"],
                        ["attachments", "附件元数据", "保存 R2 object key 与哈希"],
                        ["temporary_rooms", "临时房间", "房间码哈希、关闭时间、人数上限"],
                        ["screenshot_disable_approvals", "截图保护关闭审批", "direct 会话中的双向协商记录"],
                    ],
                    [1.6, 2.0, 2.9],
                )
            ],
        ),
        section(
            "12",
            "当前限制与已知缺口",
            [
                "这部分必须写得比营销文案更直接。匿爪不是 Signal、不是 Double Ratchet、不是 X3DH、不是 MLS，也没有完整的前向安全、自动密钥轮换、后量子迁移或全量审计证明。它只是一套目前能运行、能解释、能逐步迭代的 E2EE MVP。",
                "如果用户删除了旧私钥，旧消息可能无法再解密。WebSocket 房间目前更像事件通知与协调层，而不是完整实时消息协议。邮箱模式依赖外部 SMTP / IMAP 与邮件环境，Web 端无法直接承担这一链路。",
            ],
        ),
        section(
            "13",
            "开源、贡献与第三方边界",
            [
                "代码以开源方式发布，但开源不代表项目方为所有 fork、镜像、第三方构建或第三方服务器背书。贡献者提交代码也不代表自动承担运营责任。项目方可根据安全、质量、架构一致性和发布策略拒绝、回滚、修改或移除任何贡献。",
                "第三方若使用项目名称、图标或构建包，必须避免让用户误以为它就是官方服务。这个要求不是“品牌挑剔”，而是防止混淆、误导与责任边界不清。",
            ],
            tables=[
                table(
                    [
                        ["边界项", "声明", "用户应理解"],
                        ["fork / mirror", "不是官方服务", "名称、图标、域名或包名不得误导用户"],
                        ["第三方构建", "不是官方发布物", "不保证安全性、可用性、连续性或兼容性"],
                        ["第三方服务器", "不受项目方运营", "数据处理、风控、内容策略与地区政策均由第三方负责"],
                        ["贡献代码", "不等于运营承诺", "贡献者可参与实现，不等于承担客服或 SLA"],
                    ],
                    [1.3, 3.25, 1.95],
                )
            ],
        ),
        section(
            "14",
            "中国大陆特别声明",
            [
                "本节不逐条解释法律法规或监管框架，而是只给出必须明确写出的边界性声明。该项目面向全球开源社区，不专门面向中国大陆用户提供服务。",
                "项目方不向中国大陆用户承诺可访问性、可用性、适配性、合规性、备案状态或官方技术支持。如用户位于中国大陆，访问、部署、分发、修改、使用、连接官方或第三方服务器前，应自行确认其行为是否符合所在地法律法规、监管要求、单位/学校/网络环境规则。",
            ],
            note="项目方不鼓励、不协助、不承诺支持任何规避网络监管、规避审查、规避实名、规避备案、规避平台规则、规避执法或违法用途。官方服务器如因地区法律、网络政策、云服务政策、滥用、风控、合规审查或不可抗力而不可访问、被限制、被关闭，项目方不承担保证恢复义务。",
        ),
        section(
            "15",
            "用户责任与禁止用途",
            [
                "用户不得使用本项目从事违法犯罪、诈骗、勒索、侵犯隐私、传播恶意软件、传播违法有害内容、骚扰、威胁、跟踪、人肉搜索、侵犯知识产权、绕过访问控制、攻击服务器或滥用资源，以及任何违反所在地法律法规的行为。",
                "项目不应被当作真实攻击、未授权测试或绕过第三方系统访问控制的工具。开源代码可以被复制，但责任不能被自动复制给项目方。",
            ],
        ),
        section(
            "16",
            "安全披露与响应预期",
            [
                "项目方鼓励通过仓库维护页或项目公告中公布的安全联系邮箱报告漏洞。当前代码中可见的开发者联系邮箱占位为 `dev@example.com`，但若后续正式发布公告更新了安全联系渠道，应以后续公告为准。",
                "项目方不承诺漏洞奖励，不承诺修复时限，也不鼓励公开利用细节。任何真实攻击、未授权测试或绕过第三方系统的行为都不应以本项目为名进行。",
            ],
            tables=[
                table(
                    [
                        ["项目态度", "说明", "不应期待"],
                        ["鼓励报告", "欢迎私下报告漏洞与安全风险", "不应默认公开利用细节"],
                        ["无奖励承诺", "不承诺漏洞赏金", "不应把项目当成有 bounty 的平台"],
                        ["无修复时限", "不承诺修复 SLA", "不应把未修复等同于不重视"],
                        ["禁止滥用", "不允许真实攻击、未授权测试或绕过第三方系统", "不应拿本项目当靶场"],
                    ],
                    [1.3, 2.85, 2.35],
                )
            ],
        ),
        section(
            "17",
            "免责声明",
            [
                "本白皮书不是法律意见。本项目不提供任何明示或默示担保，不保证适销性、特定用途适用性、准确性、完整性、连续性、安全性、合法性、无错误、无漏洞。",
                "在法律允许的最大范围内，项目方、维护者、贡献者不对用户或第三方因使用、无法使用、部署、分发、修改、连接服务器、数据丢失、密钥丢失、账号丢失、服务中断、法律风险、监管风险、第三方索赔承担责任。某些司法辖区不允许完全排除部分责任，因此本声明在适用法律允许的最大范围内生效。",
            ],
            note="请把本项目理解为“开源、实验性、可讨论的实现”，而不是“已经替你承担完所有责任的通信基础设施”。",
        ),
        section(
            "18",
            "附录：接口与数据简表",
            [
                "以下两张表用最简方式把接口与数据层再收束一次，便于读者把“软件做了什么”与“数据存在在哪里”对应起来。",
            ],
            tables=[
                table(
                    [
                        ["接口域", "代表性端点"],
                        ["认证", "/auth/register, /auth/login, /auth/guest, /auth/logout"],
                        ["个人资料", "/me, /me/profile, /me/email, /me/password, /me/devices, /me/device-keys"],
                        ["用户与设备", "/users/search, /users/resolve, /users/:userId/devices/public, /users/:userId/device-keys/public"],
                        ["Prekey", "/keys/prekeys, /keys/prekeys/consume, /keys/prekeys/:userId"],
                        ["对话", "/conversations, /conversations/:conversationId, /conversations/:conversationId/members, /conversations/:conversationId/key-versions, /conversations/:conversationId/events"],
                        ["临时房间", "/conversations/temporary-rooms, /conversations/temporary-rooms/join"],
                        ["消息", "/messages, /messages/:conversationId, /messages/:messageId"],
                        ["附件", "/attachments/create-upload-url, /attachments/complete, /attachments/:attachmentId/download-url"],
                        ["同步与房间", "/sync, /ws/rooms/:conversationId"],
                    ],
                    [1.5, 5.0],
                ),
                table(
                    [
                        ["核心数据结构", "位置", "用途"],
                        ["用户、会话、设备", "D1", "账号身份、登录状态、设备清单"],
                        ["消息与附件元数据", "D1", "密文与对象引用、时间戳、状态"],
                        ["群组密钥版本、事件", "D1", "轮换记录与成员变化审计"],
                        ["附件密文对象", "R2", "客户端加密后的文件载荷"],
                        ["密钥、联系人、缓存、设置", "Flutter 安全存储", "本地隐私与离线体验"],
                    ],
                    [1.65, 1.3, 3.55],
                ),
            ],
        ),
    ],
}


JA = {
    "cover": {
        "kicker": "PUBLIC VERSION",
        "status": "オープンソース、実験的、MVP / 技術プレビュー",
        "subtitle": "ユーザー向けセキュリティ説明",
        "year": "2026",
        "title": "匿爪 E2EE チャット白書",
        "summary": "本白書は、現段階でこのプロジェクトがメッセージ内容、デバイス鍵、添付ファイル、ローカル保護をどのように扱っているか、また現実装だけでは解消できないリスクは何かを明確に説明します。",
        "quote": "プライバシーは機能のスイッチではありません。システムの既定境界であるべきです。",
        "cards": [
            ("PROJECT", "匿爪 / E2EE Chat\nエンドツーエンド暗号化チャット"),
            ("STATUS", "オープンソース、実験的、MVP\n技術プレビュー版"),
            ("AUDIENCE", "技術ユーザー、セキュリティ重視のユーザー\nプライバシー関心層、研究者"),
            ("PRINCIPLE", "収集最小化、露出最小化、信頼最小化\n検証可能、説明可能、巻き戻し可能"),
        ],
        "footer_left": "Whitepaper",
        "footer_right": "Security by design, not by promise.",
    },
    "footer": "匿爪 E2EE 白書",
    "sections": [
        section(
            "1",
            "概要",
            [
                "この白書は一般ユーザー、技術読者、そしてセキュリティに敏感なユーザーを対象にしています。狙いは「絶対安全」を宣伝することではなく、現時点で何ができて、誰が何を担い、サーバーが何を見られて、どのリスクがまだ残るのかを明確にすることです。",
                "匿爪（E2EE Chat）は、オープンソースで実験的な MVP / 技術プレビュー版の E2EE チャットです。Android、iOS、Web を対象とし、フロントエンドは Flutter、バックエンドは Cloudflare Workers、D1、R2、Durable Objects で構成されます。",
            ],
            note="中核境界: サーバーは暗号化されたメッセージ、必要最小限のメタデータ、オブジェクトストレージ参照のみを保持し、平文メッセージ、ユーザー秘密鍵、共有秘密、鍵バックアップの原文を受け取ったり保存したり印字したりしてはなりません。",
        ),
        section(
            "2",
            "位置づけと公開境界",
            [
                "匿爪の位置づけは明確です。これは世界のオープンソースコミュニティ向けの E2EE チャットの原型であり、目的は「既定で暗号化、既定で最小露出、既定でローカル保護」を実際に動く製品体験として示すことです。複雑だが説明しづらい閉じたシステムを先に作ることではありません。",
                "主な対象は、システム境界を理解し、自分で安全状態を検証したい技術ユーザーです。コンプライアンス納品、法務保全、監査証跡、エンタープライズ級の継続性保証を主目的とする組織向けではありません。現行版は、高リスク通信、運用レベルの秘匿通信、商用コンプライアンス通信、医療、法律、金融、行政など、可用性・安定性・証跡性の要求が極めて高い用途に使うべきではありません。",
            ],
        ),
        section(
            "3",
            "機能全体像",
            [
                "ユーザー視点では、匿爪は単なるチャット画面ではなく、ID、デバイス、会話、添付、通知、バックアップ、ローカルプライバシー保護を一体化した最小の実用閉ループになっています。以下の表は、現在実装済みまたは準備済みの機能を整理したものです。",
            ],
            tables=[
                table(
                    [
                        ["領域", "主な機能", "状態", "備考"],
                        ["アカウント/認証", "登録、ログイン、ゲスト、ログアウト、メール/パスワード変更、HttpOnly Cookie セッション", "実装済み", "Web で localStorage に token は保存しない"],
                        ["デバイス/鍵", "デバイス登録、公開鍵アップロード、鍵バージョン、バックアップ、QR/ファイル入出力", "実装済み", "複数鍵レコードと local keyring をサポート"],
                        ["連絡先/検索", "contact code / email でのユーザー解決、連絡先保存、備考、ブロック", "実装済み", "本番応答は contact code を優先"],
                        ["チャット/グループ", "1:1、グループ、グループ鍵バージョン、メンバー追加削除、所有権移譲、メッセージ回収", "実装済み", "履歴保持は明示的なポリシー"],
                        ["一時ルーム", "10 文字コード、30 分有効、人数上限", "実装済み", "短期協業向け"],
                        ["添付", "署名付きアップロード/ダウンロード、R2 オブジェクト、クライアント側暗号化", "実装済み", "サーバーはオブジェクトキーとメタデータのみを見る"],
                        ["同期/通知", "ポーリング同期、通知配信、前景/背景同期", "実装済み", "完全な push 実装ではない"],
                        ["プライバシー/覗き見防止", "アプリロック、スクリーンショット/録画検知、画面ぼかし、通知プライバシー", "実装済み", "ネイティブ secure screen は iOS/Android で利用"],
                        ["拡張", "メールモード、OTA 更新、多言語、関連文書", "実装済み", "機能拡張と配布のための仕組み"],
                    ],
                    [1.55, 1.75, 1.0, 2.2],
                )
            ],
        ),
        section(
            "4",
            "アーキテクチャと配置境界",
            [
                "システムは Flutter クライアント、Cloudflare Worker バックエンド、D1 データベース、R2 オブジェクトストレージ、Durable Objects のルーム連携層という五つの中心面で構成されます。クライアントは UI、同期ポリシー、デバイス鍵、ローカルキャッシュ、そして大半の暗号処理を担当します。Worker は認証、検証、暗号文保存、メンバー管理、署名付き URL を担当し、D1 はリレーショナルなメタデータ、R2 は添付暗号文、Durable Objects はルーム単位の連携だけを担います。",
                "Web、Android、iOS は同じバックエンドを共有しますが、プラットフォーム特性は同一ではありません。Web は Cookie とブラウザのネットワークスタックを使い、ネイティブ端末は安全な保存領域、通知、本機ファイルアクセス、画面保護を利用します。したがって三者を同じ安全姿勢として語ることはできず、あくまで同じ製品ロジックを共有していると捉えるべきです。",
            ],
            tables=[
                table(
                    [
                        ["層", "実装内容", "境界"],
                        ["Flutter クライアント", "ルーティング、状態管理、暗号化、通知、アプリロック、UI", "ローカル体験と暗号化前処理を担うが、TEE ではない"],
                        ["Worker", "Hono ルーティング、Zod 検証、認証、セッション、グループ/添付メタデータ", "平文や秘密鍵を受け取らない"],
                        ["D1", "ユーザー、セッション、デバイス、会話、メッセージ、添付、グループ履歴", "構造化メタデータと暗号文参照のみ"],
                        ["R2", "添付オブジェクト", "デフォルト非公開、署名付き URL でアクセス"],
                        ["Durable Objects", "ルーム WebSocket、イベント配信、切断制御", "グローバルなオンライン状態システムではない"],
                    ],
                    [1.6, 2.95, 1.95],
                )
            ],
        ),
        section(
            "5",
            "バックエンドの実装",
            [
                "バックエンドの入口は `apps/worker/src/app.ts` です。Hono アプリには request ID、CORS、セキュリティヘッダー、本文サイズ制限、CSRF 保護、セッション認証などのミドルウェアが積まれています。公開入力はすべてまず Zod スキーマを通し、その後に業務ロジックへ入ります。SQL は必ずパラメータ化されたプリペアドクエリを使い、入力を文字列連結しません。",
                "保存層は D1 SQLite です。主要テーブルは users、sessions、devices、identity_keys、prekeys、device_keys、conversations、conversation_members、messages、attachments と、グループ/一時ルーム拡張テーブルです。ログは構造化 JSON で出力し、機密値を含めないようにしています。",
            ],
        ),
        section(
            "6",
            "Flutter クライアント",
            [
                "Flutter クライアントは製品体験の中心です。状態管理は Riverpod、ルーティングは go_router、ネットワークは Dio、機微情報は flutter_secure_storage で扱います。起動時にはセッション、API ベース URL、ローカル鍵状態、同期戦略を復元し、その後チャット、ログイン、オンボーディングのどこへ進むかを判断します。",
                "ルートはチャット、連絡先、メール、マイページの四つの主軸に分かれ、設定、通知設定、デバイス鍵、QR スキャン、アプリロック、更新画面などが追加されています。匿爪は単なる送受信画面ではなく、アカウント管理、鍵管理、プライバシー設定、配布更新まで製品に含めています。",
            ],
        ),
        section(
            "7",
            "ID、デバイス、鍵管理",
            [
                "クライアントはローカルで Ed25519 の署名鍵と X25519 の暗号鍵を生成し、秘密鍵は安全な保存領域に置きます。サーバーが保持するのはデバイス公開鍵の履歴、アクティブ状態、必要な署名情報だけで、秘密鍵ではありません。デバイス鍵はプレフィックス付き keyring に保存され、複数版を保持して古いメッセージの復号を継続できます。",
                "セキュリティコードは魔法の検証ではありません。双方が ID 指紋、デバイス指紋、署名関係を人間が確認するための、読みやすい照合手段です。信頼形成の説明可能性は高めますが、完全なセキュリティエコシステムや第三者監査の代替にはなりません。",
            ],
            tables=[
                table(
                    [
                        ["機能", "実装", "意味"],
                        ["デバイス鍵生成", "ローカルで Ed25519 + X25519 を生成", "署名責務と暗号化責務を分離"],
                        ["デバイス鍵アップロード", "POST /me/device-keys に keySignature を付与", "公開鍵がローカル keyring 由来であることを示す"],
                        ["安全コード / QR", "双方向の安全コードと署名付き QR メタデータを生成", "軽量な人手検証ツール"],
                        ["鍵バックアップ", "PBKDF2-HMAC-SHA256 + AES-256-GCM", "local keyring を再暗号化して書き出す"],
                        ["複数デバイス保持", "同一アカウントに複数 keyId を保存", "新端末追加で古いメッセージが即座に失われない"],
                    ],
                    [1.3, 3.1, 2.1],
                )
            ],
        ),
        section(
            "8",
            "メッセージ、グループ、同期、添付",
            [
                "1対1 メッセージは X25519 ECDH で共有秘密を導出し、HKDF-SHA256 でメッセージ鍵を派生し、ChaCha20-Poly1305 で本文を暗号化します。メッセージヘッダーは AAD に入り、サーバーは ciphertext、nonce、headerJson を保存しますが平文は見ません。復号失敗時は、壊れたデータを内容のように見せず、明確に“復号できません”と表示します。",
                "グループチャットは単一の永続鍵に全員を詰め込むのではなく、グループ鍵バージョンとメンバー端末ごとの封筒で管理します。メンバー増減、所有権移譲、履歴保持、スクリーンショット保護の切替はすべてイベントと鍵更新の痕跡を残します。添付はクライアントで暗号化し、サーバーは署名付き URL で R2 に置くだけです。同期は現在ポーリング中心で、5 / 10 / 30 / 60 秒または停止に切り替えられます。",
            ],
            tables=[
                table(
                    [
                        ["シナリオ", "流れ", "説明"],
                        ["1対1 メッセージ", "送信側で暗号化 -> Worker が暗号文を保存 -> 受信側がポーリング/通知で取得 -> ローカル復号", "サーバーは本文を読まない"],
                        ["グループ", "グループ鍵版 -> 各端末封筒 -> ローカルで解封 -> グループメッセージを暗号化", "メンバー変更でローテーションが発生"],
                        ["添付", "クライアント暗号化 -> R2 へ署名付きアップロード -> 完了通知 -> ダウンロード後にローカル復号", "オブジェクトストレージは暗号文のみ"],
                        ["同期", "/sync で会話、メッセージ、イベントの増分を取得", "WebSocket は補助的な連携で、完全なリアルタイム層ではない"],
                    ],
                    [1.4, 2.9, 2.2],
                )
            ],
        ),
        section(
            "9",
            "ローカルプライバシー、アプリロック、端末保護",
            [
                "匿爪のローカル安全は単一のスイッチではなく、アプリロック、画面ぼかし、スクリーンショット/録画検知、通知プライバシーモード、会話ごとの privacy blur、そして安全ストレージのセッション/鍵キャッシュという多層防御です。これらは全体にも個別会話にも適用できます。",
                "アプリがバックグラウンドに回ると自動的にぼかしをかけ、前景に戻ると設定に応じて復帰します。スクリーンショットや録画を検知した場合はローカル保護を発火させ、会話へスクリーンショット通知イベントを送るよう努めます。メッセージや添付のローカルキャッシュも、可能な限り安全ストレージや制御されたキャッシュ経路を使います。",
            ],
            tables=[
                table(
                    [
                        ["仕組み", "実装", "説明"],
                        ["アプリロック", "PIN、パターン、パスワード、生体認証、危機パスワード、失敗時消去", "端末を取られたときの即時閲覧を防ぐ"],
                        ["画面保護", "ネイティブ secure screen + Flutter ぼかし", "iOS / Android で利用、Web はブラウザ依存"],
                        ["スクリーンショット/録画", "システムイベント監視 + 事件配信", "検知後に記録・通知が可能"],
                        ["通知プライバシー", "全部隠す / 会話のみ / プレビュー表示 / カスタム", "ロック画面で本文を露出しない"],
                        ["会話ローカル設定", "備考、固定、常時復号、平文保持など", "各ユーザーが個別に保持"],
                    ],
                    [1.45, 2.85, 2.0],
                )
            ],
        ),
        section(
            "10",
            "メールモード、更新、多言語",
            [
                "メールモードは普通のチャットの別名ではなく、暗号パッケージ + メール転送の補助チャネルです。公開鍵パッケージを QR やファイルで出し入れでき、暗号メッセージは `.e2eepkg` としてまとめ、SMTP/IMAP で送受信できます。このモードは主にネイティブ端末向けで、Web は SMTP/IMAP に直接つながりません。",
                "更新は manifest 取得、APK ダウンロード、ローカル保存、手動インストールで実現します。これはクラウドストア型の配布ではなく、実験的プロジェクト向けの軽量 OTA です。現時点での多言語は簡体字中国語、繁体字中国語、英語、日本語で、単一地域向けの閉じた製品ではないことを示しています。",
            ],
            tables=[
                table(
                    [
                        ["メールモード能力", "実装", "説明"],
                        ["公開鍵パッケージ", "貼り付け、ファイル、QR、共有", "オフラインのペアリングや別経路配布に便利"],
                        ["メール送受信", "直接 SMTP / IMAP セッション", "原則ネイティブ端末向け"],
                        ["暗号パッケージ形式", "v4 は X25519 + HKDF + ChaCha20-Poly1305", "内側と外側に署名/ハッシュ項目を持つ"],
                        ["受信箱ポーリング", "定期的に最近のメールを取得", "メール経由の暗号パッケージを表示するため"],
                    ],
                    [1.55, 2.15, 2.8],
                )
            ],
        ),
        section(
            "11",
            "データモデルと API の概観",
            [
                "データモデルは D1 SQLite に集約され、複数のマイグレーションで段階的に拡張されています。初期の users、sessions、devices、messages、attachments に加え、contact code、グループ鍵バージョン、イベントログ、一時ルーム、退出時の履歴保持、スクリーンショット保護、保護解除の承認などが追加されています。",
                "レスポンス形式は `{ ok, data, error }` に統一され、エラーには code、message、requestId が含まれます。公開 API は register、login、guest、logout、/me、/users/resolve、/devices、/keys/prekeys、/conversations、/messages、/attachments、/sync、/ws です。重要なのは“数”ではなく、必要最小限のメタデータしか露出しないことです。",
            ],
            tables=[
                table(
                    [
                        ["テーブル/構造", "用途", "説明"],
                        ["users / sessions", "アカウントとセッション", "メール、表示名、contact code、ゲスト識別子、セッションハッシュ"],
                        ["devices / device_keys / identity_keys", "デバイスと鍵履歴", "公開鍵と active 版を保存し、秘密鍵は保存しない"],
                        ["prekeys", "one-time prekey", "受信側端末の初期ハンドシェイクに使用"],
                        ["conversations / conversation_members", "会話とメンバー", "direct、group、temporary、retain history をサポート"],
                        ["conversation_key_versions / envelopes / events", "グループ鍵版と監査イベント", "ローテーションを明示化"],
                        ["messages", "暗号メッセージ", "header_json、nonce、ciphertext、key_version を含む"],
                        ["attachments", "添付メタデータ", "R2 object key とハッシュを保存"],
                        ["temporary_rooms", "一時ルーム", "ルームコードのハッシュ、終了時刻、人数上限"],
                        ["screenshot_disable_approvals", "スクリーンショット保護解除の承認", "direct 会話での双方向合意記録"],
                    ],
                    [1.6, 2.0, 2.9],
                )
            ],
        ),
        section(
            "12",
            "現時点の制限と既知の不足",
            [
                "ここはマーケティングよりも直接的に書く必要があります。匿爪は Signal でも、Double Ratchet でも、X3DH でも、MLS でもありません。前方秘匿性、自動鍵ローテーション、ポスト量子移行、全面監査証明も備えていません。現時点で動作し、説明でき、反復改善できる E2EE MVP にすぎません。",
                "古い秘密鍵を失えば古いメッセージは復号不能になることがあります。WebSocket ルームは完全なリアルタイムメッセージプロトコルではなく、主にイベント通知と連携です。メールモードは外部 SMTP/IMAP とメール環境に依存し、Web はその経路を直接担えません。",
            ],
        ),
        section(
            "13",
            "オープンソース、貢献、第三者の境界",
            [
                "コードはオープンソースですが、オープンソースであることは、すべての fork、ミラー、第三者ビルド、第三者サーバーをプロジェクト側が推奨または保証することを意味しません。貢献者がコードを送ったことは、運用責任を自動的に負うことを意味しません。プロジェクト側は、安全性、品質、アーキテクチャ整合性、リリース方針に基づいて、どの貢献でも拒否、巻き戻し、変更、削除できます。",
                "第三者がプロジェクト名、アイコン、ビルド成果物を使う場合、公式サービスだと誤認させてはいけません。これはブランドのわがままではなく、混同と責任境界の曖昧化を防ぐためです。",
            ],
            tables=[
                table(
                    [
                        ["境界項目", "声明", "ユーザーの理解"],
                        ["fork / mirror", "公式サービスではない", "名称、アイコン、ドメイン、パッケージ名で誤認させてはいけない"],
                        ["第三者ビルド", "公式配布物ではない", "安全性、可用性、継続性、互換性は保証しない"],
                        ["第三者サーバー", "プロジェクト運営の対象外", "データ処理、風控、内容方針、地域規制は第三者責任"],
                        ["貢献コード", "運用責任の承諾ではない", "実装への参加とサポート/SLA は別物"],
                    ],
                    [1.3, 3.25, 1.95],
                )
            ],
        ),
        section(
            "14",
            "中国大陸に関する特別声明",
            [
                "この節では、法令や規制枠組みを逐条解説しません。ここで明確に書くべき境界声明だけを示します。本プロジェクトは世界のオープンソースコミュニティ向けであり、中国大陸のユーザーに対して特化したサービスは提供しません。",
                "中国大陸のユーザーに対し、可用性、アクセス性、適合性、コンプライアンス、届出状況、公式技術支援を約束しません。中国大陸に所在する場合、アクセス、配置、配布、改変、利用、公式または第三者サーバーへの接続の前に、その行為が所在地の法令、規制、所属組織/学校/ネットワークのルールに適合するかを自分で確認してください。",
            ],
            note="プロジェクト側は、ネット規制回避、検閲回避、実名回避、届出回避、プラットフォーム規則回避、執行回避、または違法目的を助長・支援・保証しません。地域法、ネットワーク政策、クラウドポリシー、乱用、リスク管理、コンプライアンス審査、不可抗力で公式サーバーが利用不能、制限、停止されても、復旧を保証する義務は負いません。",
        ),
        section(
            "15",
            "ユーザー責任と禁止用途",
            [
                "ユーザーは、本プロジェクトを違法行為、詐欺、恐喝、プライバシー侵害、マルウェア配布、違法有害コンテンツの拡散、嫌がらせ、脅迫、追跡、ドキシング、知的財産権侵害、アクセス制御の回避、サーバー攻撃、リソース乱用、または現地法令違反に使ってはなりません。",
                "本プロジェクトは、実攻撃、無許可テスト、第三者システムのアクセス制御回避のための道具ではありません。オープンソースコードは複製できますが、責任まで自動的にプロジェクト側へ移すことはできません。",
            ],
        ),
        section(
            "16",
            "セキュリティ開示と対応期待",
            [
                "脆弱性は、リポジトリの保守ページや告知で案内される安全連絡先へ私的に報告することを推奨します。現コードでは開発者連絡先のプレースホルダーとして `dev@example.com` が見えますが、正式な連絡先が告知で更新された場合はそちらを優先してください。",
                "プロジェクト側は賞金、修復期限、公開利用手順の開示を約束しません。実攻撃、無許可テスト、第三者システム回避を本プロジェクト名義で行うべきではありません。",
            ],
            tables=[
                table(
                    [
                        ["姿勢", "説明", "期待しないこと"],
                        ["私的報告を歓迎", "脆弱性とリスクは非公開で報告してほしい", "公開利用の詳細を前提にしない"],
                        ["報奨なし", "バグ報奨金は約束しない", "bounty プラットフォームだと思わない"],
                        ["修復期限なし", "修復 SLA を約束しない", "未修復を不誠実さと同義にしない"],
                        ["乱用禁止", "実攻撃、無許可テスト、第三者回避は不可", "本プロジェクトを標的にしない"],
                    ],
                    [1.3, 2.85, 2.35],
                )
            ],
        ),
        section(
            "17",
            "免責事項",
            [
                "本白書は法的助言ではありません。本プロジェクトはいかなる明示または黙示の保証も提供せず、商品性、特定目的適合性、正確性、完全性、継続性、安全性、合法性、無誤り、無脆弱性を保証しません。",
                "法が許す最大限の範囲で、プロジェクト側、保守者、貢献者は、使用、使用不能、配置、配布、改変、サーバー接続、データ消失、鍵消失、アカウント消失、サービス中断、法的リスク、規制リスク、第三者請求に対して責任を負いません。司法管轄によっては一部責任の完全排除が許されないため、本声明は適用法の許す最大限の範囲で有効です。",
            ],
            note="本プロジェクトは“開発途上で議論可能な実装”であって、“責任まで肩代わりした通信基盤”ではありません。",
        ),
        section(
            "18",
            "付録: エンドポイントとデータの要約",
            [
                "以下の表は、エンドポイントとデータ層を最小限で再整理したものです。何をしているソフトウェアなのか、どこにデータがあるのかを対応させるためのものです。",
            ],
            tables=[
                table(
                    [
                        ["API 領域", "代表的なエンドポイント"],
                        ["認証", "/auth/register, /auth/login, /auth/guest, /auth/logout"],
                        ["個人情報", "/me, /me/profile, /me/email, /me/password, /me/devices, /me/device-keys"],
                        ["ユーザー/デバイス", "/users/search, /users/resolve, /users/:userId/devices/public, /users/:userId/device-keys/public"],
                        ["Prekey", "/keys/prekeys, /keys/prekeys/consume, /keys/prekeys/:userId"],
                        ["会話", "/conversations, /conversations/:conversationId, /conversations/:conversationId/members, /conversations/:conversationId/key-versions, /conversations/:conversationId/events"],
                        ["一時ルーム", "/conversations/temporary-rooms, /conversations/temporary-rooms/join"],
                        ["メッセージ", "/messages, /messages/:conversationId, /messages/:messageId"],
                        ["添付", "/attachments/create-upload-url, /attachments/complete, /attachments/:attachmentId/download-url"],
                        ["同期とルーム", "/sync, /ws/rooms/:conversationId"],
                    ],
                    [1.5, 5.0],
                ),
                table(
                    [
                        ["中核データ構造", "場所", "用途"],
                        ["ユーザー、セッション、デバイス", "D1", "アカウント ID、ログイン状態、デバイス一覧"],
                        ["メッセージと添付メタデータ", "D1", "暗号文とオブジェクト参照、タイムスタンプ、状態"],
                        ["グループ鍵バージョン、イベント", "D1", "ローテーション履歴とメンバー変更監査"],
                        ["添付暗号文オブジェクト", "R2", "クライアント側で暗号化されたファイル本体"],
                        ["鍵、連絡先、キャッシュ、設定", "Flutter 安全ストレージ", "ローカルプライバシーとオフライン体験"],
                    ],
                    [1.65, 1.3, 3.55],
                ),
            ],
        ),
    ],
}


def build_zh_hant_locale(spec):
    cc = OpenCC("s2t")
    converted = deepcopy(spec)
    converted["cover"] = _convert_obj(converted["cover"], cc)
    converted["footer"] = cc.convert(converted["footer"])
    converted["sections"] = _convert_obj(converted["sections"], cc)
    return converted


def _convert_obj(obj, cc):
    if isinstance(obj, dict):
        return {k: _convert_obj(v, cc) for k, v in obj.items()}
    if isinstance(obj, list):
        return [_convert_obj(v, cc) for v in obj]
    if isinstance(obj, tuple):
        return tuple(_convert_obj(v, cc) for v in obj)
    if isinstance(obj, str):
        return cc.convert(obj)
    return obj


LOCALES = {
    "zh-Hans": ZH_HANS,
    "ja": JA,
    "en": {
        "cover": {
            "kicker": "PUBLIC VERSION",
            "status": "Open source, experimental, MVP / technical preview",
            "subtitle": "Security transparency statement for users",
            "year": "2026",
            "title": "Nikua E2EE Chat Whitepaper",
            "summary": "This whitepaper explains how the project currently handles message content, device keys, attachments, and local protections, and what risks the current implementation cannot eliminate on its own.",
            "quote": "Privacy is not a feature toggle. It should be the system's default boundary.",
            "cards": [
                ("PROJECT", "Nikua / E2EE Chat\nEnd-to-end encrypted chat project"),
                ("STATUS", "Open source, experimental, MVP\ntechnical preview"),
                ("AUDIENCE", "Technical users, security-sensitive users\nprivacy watchers, researchers"),
                ("PRINCIPLE", "Collect less, expose less, trust less\nverifiable, explainable, reversible"),
            ],
            "footer_left": "Whitepaper",
            "footer_right": "Security by design, not by promise.",
        },
        "footer": "Nikua E2EE Whitepaper",
        "sections": [
            section(
                "1",
                "Abstract",
                [
                    "This whitepaper is written for ordinary users, technical readers, and security-sensitive users. The goal is not to market “absolute security” but to explain what the product actually does today, who is responsible for what, what the server can see, and which risks still remain.",
                    "Nikua (E2EE Chat) is an open-source, experimental MVP / technical preview of an end-to-end encrypted chat system. It targets Android, iOS, and Web, with a Flutter client and a Cloudflare Workers, D1, R2, and Durable Objects backend.",
                ],
                note="Core boundary: the server stores only encrypted messages, necessary metadata, and object-storage references. It should not receive, store, or print plaintext messages, user private keys, shared secrets, or raw key backups.",
            ),
            section(
                "2",
                "Scope and release boundary",
                [
                    "Nikua is intentionally positioned as a prototype for the global open-source community. Its purpose is to show a product that defaults to encryption, minimal exposure, and local protection, rather than to build a closed system that is complicated but hard to explain.",
                    "Its audience is technical users who are willing to understand the system boundary and verify their own security state. It is not aimed at institutions whose primary needs are compliance delivery, legal preservation, audit trails, or enterprise continuity commitments. The current version should not be used for high-risk communication, operationally secure communication, commercial compliance communication, medical, legal, financial, governmental, or any other setting with very high availability, stability, and evidentiary requirements.",
                ],
            ),
            section(
                "3",
                "Capabilities overview",
                [
                    "From a user perspective, Nikua is no longer just a chat screen. It is a minimal working loop that brings together identity, devices, conversations, attachments, notifications, backups, and local privacy protection. The table below separates the currently implemented or already prepared capabilities by business area.",
                ],
                tables=[
                    table(
                        [
                            ["Area", "Main functions", "Status", "Notes"],
                            ["Account/auth", "Register, login, guest, logout, email/password change, HttpOnly session cookie", "Implemented", "Web does not store tokens in localStorage"],
                            ["Devices/keys", "Device registration, public-key upload, key versions, backup, QR/file import/export", "Implemented", "Supports multiple key records and a local keyring"],
                            ["Contacts/search", "Resolve users by contact code / email, local contact storage, notes, blocking", "Implemented", "Production responses prefer contact code"],
                            ["Chat/groups", "1:1 chat, group chat, group key versions, member changes, ownership transfer, recall", "Implemented", "History retention is explicit policy"],
                            ["Temporary rooms", "10-character room code, 30-minute validity, member cap", "Implemented", "For short-term collaboration"],
                            ["Attachments", "Signed upload/download, R2 object storage, client-side attachment encryption", "Implemented", "The server sees only object keys and metadata"],
                            ["Sync/notifications", "Polling sync, notification delivery, foreground/background sync strategy", "Implemented", "Not a full push implementation"],
                            ["Privacy/anti-capture", "App lock, screenshot/recording detection, screen blur, notification privacy", "Implemented", "Native secure screen is available on iOS/Android"],
                            ["Extensions", "Mailbox mode, OTA updates, multilingual UI, related documents", "Implemented", "Used for feature growth and distribution"],
                        ],
                        [1.55, 1.75, 1.0, 2.2],
                    )
                ],
            ),
            section(
                "4",
                "Architecture and deployment boundary",
                [
                    "The system is split into five core surfaces: the Flutter client, the Cloudflare Worker backend, the D1 database, the R2 object store, and the Durable Objects room-coordination layer. The client handles UI, sync policy, device keys, local cache, and most cryptographic actions. The Worker handles authentication, validation, encrypted storage, member management, and signed URLs. D1 stores relational metadata, R2 stores attachment ciphertext, and Durable Objects only coordinate rooms.",
                    "Web, Android, and iOS share the same backend, but they are not identical at the platform level. Web uses cookies and the browser network stack; native clients use secure storage, notifications, local file access, and screen protection. Therefore, the three platforms should not be treated as having the same security posture; they only share the same product logic.",
                ],
                tables=[
                    table(
                        [
                            ["Layer", "Implementation", "Boundary"],
                            ["Flutter client", "Routing, state, crypto, notifications, app lock, UI", "Owns local experience and pre-crypto processing, but is not a TEE"],
                            ["Worker", "Hono routing, Zod validation, auth, sessions, group/attachment metadata", "Does not accept plaintext or store private keys/shared secrets"],
                            ["D1", "Users, sessions, devices, conversations, messages, attachments, group history", "Only structured metadata and ciphertext references"],
                            ["R2", "Attachment objects", "Private by default and accessed through signed URLs"],
                            ["Durable Objects", "Room WebSocket upgrades, event delivery, disconnect control", "Not a global online-state system"],
                        ],
                        [1.6, 2.95, 1.95],
                    )
                ],
            ),
            section(
                "5",
                "Backend implementation",
                [
                    "The backend entry point is `apps/worker/src/app.ts`. The Hono app mounts middleware for request IDs, CORS, security headers, body-size limits, CSRF protection, and session authentication. All public inputs pass through Zod schemas before business logic runs. All SQL uses parameterized prepared statements rather than string concatenation.",
                    "The storage layer is D1 SQLite. Core tables include users, sessions, devices, identity_keys, prekeys, device_keys, conversations, conversation_members, messages, attachments, plus group and temporary-room extension tables. Logs are emitted as structured JSON and deliberately avoid sensitive fields.",
                ],
            ),
            section(
                "6",
                "Flutter client",
                [
                    "The Flutter client is the center of the product experience. It uses Riverpod for state, go_router for navigation, Dio for networking, and flutter_secure_storage for sensitive data. On startup it restores the session, API base URL, local key state, and sync policy before deciding whether to enter chat, login, or onboarding.",
                    "The route structure is organized around four main branches: chat, contacts, mailbox, and me. Additional pages include settings, notification settings, device keys, QR scanning, app lock, and updates. Nikua is not only a message-sending screen; it also includes account management, key management, privacy settings, and distribution updates.",
                ],
            ),
            section(
                "7",
                "Identity, devices, and keys",
                [
                    "The client generates Ed25519 signing keys and X25519 encryption keys locally, and stores private keys in secure storage. The server keeps device public-key history, active state, and necessary signature metadata, not user private keys. Device keys are stored in a prefixed keyring that supports multiple versions so old messages can still be decrypted.",
                    "Security codes are not magic verification. They are a human-readable way for both sides to compare identity fingerprints, device fingerprints, and signature relationships. They improve the explainability of trust formation, but they do not replace a broader security ecosystem or third-party audit.",
                ],
                tables=[
                    table(
                        [
                            ["Capability", "Implementation", "Security meaning"],
                            ["Device key generation", "Generate Ed25519 + X25519 locally", "Separates signature duties from encryption duties"],
                            ["Device-key upload", "POST /me/device-keys with keySignature", "Lets the server know the public key came from this local keyring"],
                            ["Security code / QR", "Generate two-party security code and signed QR metadata", "A lightweight human verification tool"],
                            ["Key backup", "PBKDF2-HMAC-SHA256 + AES-256-GCM", "Exports the local keyring in re-encrypted form"],
                            ["Multi-device retention", "Store multiple keyIds per account", "New devices do not instantly invalidate old messages"],
                        ],
                        [1.3, 3.1, 2.1],
                    )
                ],
            ),
            section(
                "8",
                "Messages, groups, sync, and attachments",
                [
                    "1:1 messages derive a shared secret with X25519 ECDH, derive message keys with HKDF-SHA256, and encrypt the body with ChaCha20-Poly1305. The message header is placed in AAD, and the server stores ciphertext, nonce, and headerJson, but never plaintext. If decryption fails, the client shows that the message cannot be decrypted instead of pretending the broken data is content.",
                    "Group chat does not put everyone into one long-lived key. Instead, it uses group key versions and per-device envelopes. Member changes, ownership transfer, history retention, and screenshot-protection changes all create events and rotation traces. Attachments are encrypted on the client and stored in R2 via signed URLs. Sync is currently polling-based, with intervals of 5, 10, 30, 60 seconds, or off.",
                ],
                tables=[
                    table(
                        [
                            ["Scenario", "Flow", "Meaning"],
                            ["1:1 message", "Sender encrypts -> Worker stores ciphertext -> receiver fetches by polling/notification -> local decryption", "The server does not read the body"],
                            ["Group chat", "Group key version -> per-device envelope -> local unwrap -> encrypted group message", "Member changes trigger rotation"],
                            ["Attachment", "Client-side encryption -> signed upload to R2 -> completion -> local decryption after download", "Object storage sees ciphertext only"],
                            ["Sync", "Incremental conversations/messages/events fetched via /sync", "WebSocket is only a coordination supplement, not a full realtime protocol"],
                        ],
                        [1.4, 2.9, 2.2],
                    )
                ],
            ),
            section(
                "9",
                "Local privacy, app lock, and device hardening",
                [
                    "Nikua's local security is not a single switch but a layered defense: app lock, screen blur, screenshot/recording detection, notification privacy mode, per-conversation privacy blur, and session/key caches in secure storage. These controls can be applied globally or per conversation.",
                    "When the app goes to the background, it automatically blurs and restores according to policy when it returns to the foreground. If the system detects screenshots or screen recording, it triggers local protection and tries to send a screenshot-notification event to the conversation. Local caches for messages, attachments, and some settings should use secure storage or controlled cache paths rather than plain-text databases.",
                ],
                tables=[
                    table(
                        [
                            ["Mechanism", "Implementation", "Meaning"],
                            ["App lock", "PIN, pattern, password, biometrics, crisis password, wipe on failure", "Prevents casual access after someone gets the device"],
                            ["Screen protection", "Native secure screen + Flutter blur", "Available on iOS/Android; web depends on the browser"],
                            ["Screenshot/recording", "System event listeners + event broadcasting", "Can log and notify the conversation"],
                            ["Notification privacy", "Hide all / show conversation only / show preview / custom content", "Avoids exposing the body on the lock screen"],
                            ["Conversation settings", "Notes, pin, always decrypt, retain plaintext cache, etc.", "Stored separately per user"],
                        ],
                        [1.45, 2.85, 2.0],
                    )
                ],
            ),
            section(
                "10",
                "Mailbox mode, updates, and multilingual support",
                [
                    "Mailbox mode is not just another name for chat. It is a separate encrypted-package + mail-transport channel. Public-key packages can be exported/imported through QR codes or files, encrypted messages can be wrapped as `.e2eepkg` attachments, and SMTP/IMAP can be used to send and retrieve them. This mode is mainly for native clients; the web client does not connect to SMTP/IMAP directly.",
                    "Updates use manifest fetching, APK download, local caching, and manual installation. This is not a cloud-store distribution system; it is a lightweight OTA path for an experimental project. The current languages are Simplified Chinese, Traditional Chinese, English, and Japanese, which makes clear that this is a public project for a broad community rather than a closed product aimed at a single region.",
                ],
                tables=[
                    table(
                        [
                            ["Mailbox capability", "Implementation", "Meaning"],
                            ["Public-key packages", "Paste, file, QR, share", "Useful for offline pairing or alternate-channel distribution"],
                            ["Mail send/receive", "Direct SMTP / IMAP sessions", "Primarily for native clients"],
                            ["Encrypted package format", "v4 uses X25519 + HKDF + ChaCha20-Poly1305", "Contains signature/hash fields on inner and outer layers"],
                            ["Inbox polling", "Fetch recent mail periodically", "Used to display mail-delivered encrypted packages"],
                        ],
                        [1.55, 2.15, 2.8],
                    )
                ],
            ),
            section(
                "11",
                "Data model and API overview",
                [
                    "The data model lives in D1 SQLite and expands through multiple migrations. In addition to the initial users, sessions, devices, messages, and attachments tables, later migrations add contact codes, group key versions, event logs, temporary rooms, retain-history-on-leave, screenshot protection, and approvals for disabling screenshot protection.",
                    "Responses use a unified `{ ok, data, error }` shape, and errors include code, message, and requestId. Public endpoints include register, login, guest, logout, /me, /users/resolve, /devices, /keys/prekeys, /conversations, /messages, /attachments, /sync, and /ws. The important point is not the number of endpoints but that each one exposes only the minimum metadata it needs.",
                ],
                tables=[
                    table(
                        [
                            ["Table / structure", "Purpose", "Notes"],
                            ["users / sessions", "Accounts and sessions", "Email, display name, contact code, guest flag, session hash"],
                            ["devices / device_keys / identity_keys", "Device and key history", "Stores public keys and active versions, not private keys"],
                            ["prekeys", "One-time prekey", "Used for the receiver device's initial handshake"],
                            ["conversations / conversation_members", "Conversations and members", "Supports direct, group, temporary, and retain-history flows"],
                            ["conversation_key_versions / envelopes / events", "Group key versions and audit events", "Makes rotation explicit"],
                            ["messages", "Encrypted messages", "Includes header_json, nonce, ciphertext, key_version"],
                            ["attachments", "Attachment metadata", "Stores the R2 object key and hashes"],
                            ["temporary_rooms", "Temporary rooms", "Room-code hash, expiry, and member cap"],
                            ["screenshot_disable_approvals", "Approval to disable screenshot protection", "Two-party agreement record for direct chats"],
                        ],
                        [1.6, 2.0, 2.9],
                    )
                ],
            ),
            section(
                "12",
                "Current limitations and known gaps",
                [
                    "This section must be blunt. Nikua is not Signal, not Double Ratchet, not X3DH, and not MLS. It does not provide full forward secrecy, automatic key rotation, post-quantum migration, or a full audit proof. It is only an E2EE MVP that currently runs, can be explained, and can be improved iteratively.",
                    "If a user deletes an old private key, old messages may no longer be decryptable. The WebSocket rooms are more of a notification and coordination layer than a full realtime messaging protocol. Mailbox mode depends on external SMTP/IMAP and the mail environment, and the web client cannot take that path directly.",
                ],
            ),
            section(
                "13",
                "Open source, contribution, and third-party boundaries",
                [
                    "The code is open source, but open source does not mean the project team endorses every fork, mirror, third-party build, or third-party server. A contributor submitting code does not automatically assume operational responsibility. The project team may reject, roll back, modify, or remove any contribution for security, quality, architectural consistency, or release-policy reasons.",
                    "Third parties that use the project name, icon, or build artifacts must not make users think they are official services. This is not brand fussiness; it is to prevent confusion and blurred responsibility boundaries.",
                ],
                tables=[
                    table(
                        [
                            ["Boundary item", "Statement", "What users should understand"],
                            ["Fork / mirror", "Not an official service", "Names, icons, domains, or package names must not mislead users"],
                            ["Third-party build", "Not an official release", "No guarantee of safety, availability, continuity, or compatibility"],
                            ["Third-party server", "Not operated by the project team", "Data handling, risk control, content policy, and regional policy are owned by that party"],
                            ["Contributor code", "Not an operations promise", "Implementation participation is not the same as support or SLA"],
                        ],
                        [1.3, 3.25, 1.95],
                    )
                ],
            ),
            section(
                "14",
                "Mainland China special statement",
                [
                    "This section does not explain laws or regulatory frameworks one by one. It only states the required boundary. The project is for the global open-source community and is not specifically offered as a service for users in Mainland China.",
                    "The project team does not promise accessibility, availability, adaptability, compliance, filing status, or official support for users in Mainland China. If you are in Mainland China, you should independently confirm whether any access, deployment, distribution, modification, use, or connection to official or third-party servers complies with local laws, regulations, and the rules of your employer, school, or network environment.",
                ],
                note="The project team does not encourage, assist, or support any attempt to evade network regulation, censorship, real-name requirements, filing requirements, platform rules, law enforcement, or any unlawful use. If official servers become inaccessible, restricted, or shut down because of regional law, network policy, cloud policy, abuse, risk control, compliance review, or force majeure, the project team has no duty to guarantee restoration.",
            ),
            section(
                "15",
                "User responsibility and prohibited uses",
                [
                    "Users must not use this project for crime, fraud, extortion, privacy invasion, malware distribution, unlawful or harmful content, harassment, threats, stalking, doxxing, intellectual-property infringement, bypassing access controls, attacking servers, resource abuse, or any other violation of local law.",
                    "The project must not be used as a tool for real attacks, unauthorized testing, or bypassing third-party access controls. Open source code can be copied, but responsibility cannot be copied onto the project team automatically.",
                ],
            ),
            section(
                "16",
                "Security disclosure and response expectations",
                [
                    "The project team encourages private reporting of vulnerabilities to the security contact published in the repository or project announcement. The current code shows a developer-contact placeholder of `dev@example.com`, but if a later announcement updates the security contact, that later announcement should be treated as authoritative.",
                    "The project team does not promise bug bounties, fix deadlines, or public exploitation details. Real attacks, unauthorized testing, or bypassing third-party systems should not be done in the name of this project.",
                ],
                tables=[
                    table(
                        [
                            ["Project stance", "Explanation", "What not to expect"],
                            ["Private reporting encouraged", "Report vulnerabilities and security risks privately", "Do not assume public exploitation details are desired"],
                            ["No bounty promise", "No bug bounty is promised", "Do not treat this as a bounty program"],
                            ["No fix deadline", "No repair SLA is promised", "Do not interpret a delay as indifference"],
                            ["No abuse", "Real attacks, unauthorized tests, and third-party bypassing are not allowed", "Do not use this project as a target range"],
                        ],
                        [1.3, 2.85, 2.35],
                    )
                ],
            ),
            section(
                "17",
                "Disclaimer",
                [
                    "This whitepaper is not legal advice. The project provides no express or implied warranties and makes no guarantee of merchantability, fitness for a particular purpose, accuracy, completeness, continuity, security, legality, error-freeness, or freedom from vulnerabilities.",
                    "To the maximum extent permitted by law, the project team, maintainers, and contributors are not liable to users or third parties for use, inability to use, deployment, distribution, modification, server connection, data loss, key loss, account loss, service interruption, legal risk, regulatory risk, or third-party claims. Some jurisdictions do not allow the total exclusion of certain liabilities, so this statement applies to the maximum extent permitted by applicable law.",
                ],
                note="Treat this project as an open-source, experimental, discussable implementation, not as infrastructure that has already taken your responsibility away.",
            ),
            section(
                "18",
                "Appendix: endpoint and data summary",
                [
                    "The tables below compress the API surface and the data layer one more time so readers can line up “what the software does” with “where the data lives.”",
                ],
                tables=[
                    table(
                        [
                            ["API area", "Representative endpoints"],
                            ["Authentication", "/auth/register, /auth/login, /auth/guest, /auth/logout"],
                            ["Profile", "/me, /me/profile, /me/email, /me/password, /me/devices, /me/device-keys"],
                            ["Users and devices", "/users/search, /users/resolve, /users/:userId/devices/public, /users/:userId/device-keys/public"],
                            ["Prekey", "/keys/prekeys, /keys/prekeys/consume, /keys/prekeys/:userId"],
                            ["Conversations", "/conversations, /conversations/:conversationId, /conversations/:conversationId/members, /conversations/:conversationId/key-versions, /conversations/:conversationId/events"],
                            ["Temporary rooms", "/conversations/temporary-rooms, /conversations/temporary-rooms/join"],
                            ["Messages", "/messages, /messages/:conversationId, /messages/:messageId"],
                            ["Attachments", "/attachments/create-upload-url, /attachments/complete, /attachments/:attachmentId/download-url"],
                            ["Sync and rooms", "/sync, /ws/rooms/:conversationId"],
                        ],
                        [1.5, 5.0],
                    ),
                    table(
                        [
                            ["Core data structure", "Location", "Purpose"],
                            ["Users, sessions, devices", "D1", "Account identity, login state, device list"],
                            ["Message and attachment metadata", "D1", "Ciphertext and object references, timestamps, state"],
                            ["Group key versions and events", "D1", "Rotation history and member-change audit"],
                            ["Attachment ciphertext objects", "R2", "Client-side encrypted file payloads"],
                            ["Keys, contacts, cache, settings", "Flutter secure storage", "Local privacy and offline experience"],
                        ],
                        [1.65, 1.3, 3.55],
                    ),
                ],
            ),
        ],
    },
}

