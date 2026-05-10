# AGENTS.md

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
