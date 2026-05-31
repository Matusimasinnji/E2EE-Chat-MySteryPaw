class EmailProviderPreset {
  const EmailProviderPreset({
    required this.id,
    required this.name,
    required this.smtpHost,
    required this.smtpPort,
    required this.smtpSecure,
    required this.imapHost,
    required this.imapPort,
    required this.imapSecure,
    required this.authHint,
    required this.helpText,
  });

  final String id;
  final String name;
  final String smtpHost;
  final int smtpPort;
  final bool smtpSecure;
  final String imapHost;
  final int imapPort;
  final bool imapSecure;
  final String authHint;
  final String helpText;

  bool get isCustom => id == 'custom';
}

const emailProviderPresets = <EmailProviderPreset>[
  EmailProviderPreset(
    id: 'gmail',
    name: 'Gmail',
    smtpHost: 'smtp.gmail.com',
    smtpPort: 587,
    smtpSecure: false,
    imapHost: 'imap.gmail.com',
    imapPort: 993,
    imapSecure: true,
    authHint: '推荐 OAuth 或应用专用密码',
    helpText: '需要启用 IMAP；普通账号密码通常不能直接用于第三方客户端。',
  ),
  EmailProviderPreset(
    id: 'outlook',
    name: 'Outlook / Hotmail',
    smtpHost: 'smtp-mail.outlook.com',
    smtpPort: 587,
    smtpSecure: false,
    imapHost: 'outlook.office365.com',
    imapPort: 993,
    imapSecure: true,
    authHint: '推荐 OAuth 或应用专用密码',
    helpText: '企业账号可能受组织策略限制。',
  ),
  EmailProviderPreset(
    id: 'yahoo',
    name: 'Yahoo Mail',
    smtpHost: 'smtp.mail.yahoo.com',
    smtpPort: 587,
    smtpSecure: false,
    imapHost: 'imap.mail.yahoo.com',
    imapPort: 993,
    imapSecure: true,
    authHint: '推荐应用专用密码',
    helpText: '需要在 Yahoo 账号安全设置中生成应用专用密码。',
  ),
  EmailProviderPreset(
    id: 'icloud',
    name: 'iCloud Mail',
    smtpHost: 'smtp.mail.me.com',
    smtpPort: 587,
    smtpSecure: false,
    imapHost: 'imap.mail.me.com',
    imapPort: 993,
    imapSecure: true,
    authHint: '需要应用专用密码',
    helpText: '请在 Apple ID 账号页生成应用专用密码。',
  ),
  EmailProviderPreset(
    id: 'qq',
    name: 'QQ 邮箱',
    smtpHost: 'smtp.qq.com',
    smtpPort: 465,
    smtpSecure: true,
    imapHost: 'imap.qq.com',
    imapPort: 993,
    imapSecure: true,
    authHint: '使用授权码',
    helpText: '需要在 QQ 邮箱设置中开启 IMAP/SMTP 并生成授权码。',
  ),
  EmailProviderPreset(
    id: '163',
    name: '163 邮箱',
    smtpHost: 'smtp.163.com',
    smtpPort: 465,
    smtpSecure: true,
    imapHost: 'imap.163.com',
    imapPort: 993,
    imapSecure: true,
    authHint: '使用授权码',
    helpText: '需要开启 IMAP/SMTP 服务并使用客户端授权码。',
  ),
  EmailProviderPreset(
    id: '126',
    name: '126 邮箱',
    smtpHost: 'smtp.126.com',
    smtpPort: 465,
    smtpSecure: true,
    imapHost: 'imap.126.com',
    imapPort: 993,
    imapSecure: true,
    authHint: '使用授权码',
    helpText: '需要开启 IMAP/SMTP 服务并使用客户端授权码。',
  ),
  EmailProviderPreset(
    id: 'sina',
    name: 'Sina 邮箱',
    smtpHost: 'smtp.sina.com',
    smtpPort: 465,
    smtpSecure: true,
    imapHost: 'imap.sina.com',
    imapPort: 993,
    imapSecure: true,
    authHint: '使用邮箱授权码或独立密码',
    helpText: '请按新浪邮箱当前安全设置配置客户端授权方式。',
  ),
  EmailProviderPreset(
    id: 'zoho',
    name: 'Zoho Mail',
    smtpHost: 'smtp.zoho.com',
    smtpPort: 587,
    smtpSecure: false,
    imapHost: 'imap.zoho.com',
    imapPort: 993,
    imapSecure: true,
    authHint: '推荐应用专用密码',
    helpText: '企业域名账号可能需要使用对应区域的服务器地址。',
  ),
  EmailProviderPreset(
    id: 'proton_bridge',
    name: 'Proton Mail Bridge',
    smtpHost: '127.0.0.1',
    smtpPort: 1025,
    smtpSecure: false,
    imapHost: '127.0.0.1',
    imapPort: 1143,
    imapSecure: false,
    authHint: '需要 Proton Mail Bridge',
    helpText: '请先在设备上运行 Proton Mail Bridge，再使用 Bridge 提供的账号密码。',
  ),
  EmailProviderPreset(
    id: 'custom',
    name: '自定义 SMTP/IMAP',
    smtpHost: '',
    smtpPort: 587,
    smtpSecure: false,
    imapHost: '',
    imapPort: 993,
    imapSecure: true,
    authHint: '手动填写服务器和认证方式',
    helpText: '适用于自建邮箱或不在预设列表中的服务商。',
  ),
];

EmailProviderPreset emailProviderPresetById(String id) {
  return emailProviderPresets.firstWhere(
    (preset) => preset.id == id,
    orElse: () => emailProviderPresets.last,
  );
}
