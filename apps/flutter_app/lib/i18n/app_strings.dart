import 'package:flutter/material.dart';

import 'app_language.dart';

class AppStrings {
  const AppStrings(this.language);

  final AppLanguage language;

  String get appTitle => '匿爪';

  String get navChats => switch (language) {
        AppLanguage.simplifiedChinese => '聊天',
        AppLanguage.traditionalChinese => '聊天',
        AppLanguage.english => 'Chats',
        AppLanguage.japanese => 'チャット',
      };

  String get navContacts => switch (language) {
        AppLanguage.simplifiedChinese => '联系人',
        AppLanguage.traditionalChinese => '聯絡人',
        AppLanguage.english => 'Contacts',
        AppLanguage.japanese => '連絡先',
      };

  String get navMail => switch (language) {
        AppLanguage.simplifiedChinese => '邮箱',
        AppLanguage.traditionalChinese => '郵箱',
        AppLanguage.english => 'Mail',
        AppLanguage.japanese => 'メール',
      };

  String get navProfile => switch (language) {
        AppLanguage.simplifiedChinese => '我的',
        AppLanguage.traditionalChinese => '我的',
        AppLanguage.english => 'Profile',
        AppLanguage.japanese => 'プロフィール',
      };

  String get loginTitle => switch (language) {
        AppLanguage.simplifiedChinese => '登录账号',
        AppLanguage.traditionalChinese => '登入帳號',
        AppLanguage.english => 'Sign in',
        AppLanguage.japanese => 'ログイン',
      };

  String get loginApiTooltip => switch (language) {
        AppLanguage.simplifiedChinese => '后端 API 设置',
        AppLanguage.traditionalChinese => '後端 API 設定',
        AppLanguage.english => 'Backend API settings',
        AppLanguage.japanese => 'バックエンド API 設定',
      };

  String get emailLabel => switch (language) {
        AppLanguage.simplifiedChinese => '邮箱',
        AppLanguage.traditionalChinese => '郵箱',
        AppLanguage.english => 'Email',
        AppLanguage.japanese => 'メール',
      };

  String get passwordLabel => switch (language) {
        AppLanguage.simplifiedChinese => '密码',
        AppLanguage.traditionalChinese => '密碼',
        AppLanguage.english => 'Password',
        AppLanguage.japanese => 'パスワード',
      };

  String get emailRequired => switch (language) {
        AppLanguage.simplifiedChinese => '请输入邮箱',
        AppLanguage.traditionalChinese => '請輸入郵箱',
        AppLanguage.english => 'Enter your email',
        AppLanguage.japanese => 'メールアドレスを入力してください',
      };

  String get passwordTooShort => switch (language) {
        AppLanguage.simplifiedChinese => '密码至少 8 位',
        AppLanguage.traditionalChinese => '密碼至少 8 位',
        AppLanguage.english => 'Password must be at least 8 characters',
        AppLanguage.japanese => 'パスワードは 8 文字以上です',
      };

  String get loginButton => switch (language) {
        AppLanguage.simplifiedChinese => '登录',
        AppLanguage.traditionalChinese => '登入',
        AppLanguage.english => 'Sign in',
        AppLanguage.japanese => 'ログイン',
      };

  String get guestLoginButton => switch (language) {
        AppLanguage.simplifiedChinese => '免登录使用',
        AppLanguage.traditionalChinese => '免登入使用',
        AppLanguage.english => 'Continue as guest',
        AppLanguage.japanese => 'ゲストとして続行',
      };

  String get createAccountButton => switch (language) {
        AppLanguage.simplifiedChinese => '创建新账号',
        AppLanguage.traditionalChinese => '建立新帳號',
        AppLanguage.english => 'Create account',
        AppLanguage.japanese => 'アカウントを作成',
      };

  String get loginGuestDisplayName => switch (language) {
        AppLanguage.simplifiedChinese => '未登录用户',
        AppLanguage.traditionalChinese => '未登入用戶',
        AppLanguage.english => 'Guest user',
        AppLanguage.japanese => 'ゲストユーザー',
      };

  String get loginGuestEmail => switch (language) {
        AppLanguage.simplifiedChinese => '临时身份',
        AppLanguage.traditionalChinese => '臨時身分',
        AppLanguage.english => 'Temporary identity',
        AppLanguage.japanese => '一時アカウント',
      };

  String get loginFailed => switch (language) {
        AppLanguage.simplifiedChinese => '登录失败，请检查网络或稍后重试',
        AppLanguage.traditionalChinese => '登入失敗，請檢查網路或稍後重試',
        AppLanguage.english =>
          'Sign-in failed. Check your network and try again.',
        AppLanguage.japanese => 'ログインに失敗しました。ネットワークを確認して再試行してください。',
      };

  String get guestLoginFailed => switch (language) {
        AppLanguage.simplifiedChinese => '无法创建临时身份，请检查网络或 API 地址',
        AppLanguage.traditionalChinese => '無法建立臨時身份，請檢查網路或 API 位址',
        AppLanguage.english =>
          'Could not create a temporary identity. Check your network or API URL.',
        AppLanguage.japanese => '一時アカウントを作成できません。ネットワークまたは API URL を確認してください。',
      };

  String get settingsTitle => switch (language) {
        AppLanguage.simplifiedChinese => '设置',
        AppLanguage.traditionalChinese => '設定',
        AppLanguage.english => 'Settings',
        AppLanguage.japanese => '設定',
      };

  String get backendApiSettings => switch (language) {
        AppLanguage.simplifiedChinese => '后端 API',
        AppLanguage.traditionalChinese => '後端 API',
        AppLanguage.english => 'Backend API',
        AppLanguage.japanese => 'バックエンド API',
      };

  String get languageSettings => switch (language) {
        AppLanguage.simplifiedChinese => '语言',
        AppLanguage.traditionalChinese => '語言',
        AppLanguage.english => 'Language',
        AppLanguage.japanese => '言語',
      };

  String get myPageTitle => switch (language) {
        AppLanguage.simplifiedChinese => '我的',
        AppLanguage.traditionalChinese => '我的',
        AppLanguage.english => 'Profile',
        AppLanguage.japanese => 'プロフィール',
      };

  String get accountTitle => switch (language) {
        AppLanguage.simplifiedChinese => '账号',
        AppLanguage.traditionalChinese => '帳號',
        AppLanguage.english => 'Account',
        AppLanguage.japanese => 'アカウント',
      };

  String get accountSubtitle => switch (language) {
        AppLanguage.simplifiedChinese => '昵称、邮箱与登录安全',
        AppLanguage.traditionalChinese => '暱稱、郵箱與登入安全',
        AppLanguage.english => 'Display name, email, and sign-in security',
        AppLanguage.japanese => '表示名、メール、ログイン保護',
      };

  String get securityTitle => switch (language) {
        AppLanguage.simplifiedChinese => '安全',
        AppLanguage.traditionalChinese => '安全',
        AppLanguage.english => 'Security',
        AppLanguage.japanese => 'セキュリティ',
      };

  String get securitySubtitle => switch (language) {
        AppLanguage.simplifiedChinese => '密钥、备份与隐私保护',
        AppLanguage.traditionalChinese => '密鑰、備份與隱私保護',
        AppLanguage.english => 'Keys, backups, and privacy protection',
        AppLanguage.japanese => '鍵、バックアップ、プライバシー保護',
      };

  String get appSectionTitle => switch (language) {
        AppLanguage.simplifiedChinese => '应用',
        AppLanguage.traditionalChinese => '應用',
        AppLanguage.english => 'App',
        AppLanguage.japanese => 'アプリ',
      };

  String get appSectionSubtitle => switch (language) {
        AppLanguage.simplifiedChinese => '外观、服务器、语言与更新',
        AppLanguage.traditionalChinese => '外觀、伺服器、語言與更新',
        AppLanguage.english => 'Appearance, server, language, and updates',
        AppLanguage.japanese => '外観、サーバー、言語、更新',
      };

  String get storageTitle => switch (language) {
        AppLanguage.simplifiedChinese => '存储',
        AppLanguage.traditionalChinese => '儲存',
        AppLanguage.english => 'Storage',
        AppLanguage.japanese => 'ストレージ',
      };

  String get storageSubtitle => switch (language) {
        AppLanguage.simplifiedChinese => '缓存与本机数据',
        AppLanguage.traditionalChinese => '快取與本機資料',
        AppLanguage.english => 'Cache and local data',
        AppLanguage.japanese => 'キャッシュと端末データ',
      };

  String get aboutTitle => switch (language) {
        AppLanguage.simplifiedChinese => '关于',
        AppLanguage.traditionalChinese => '關於',
        AppLanguage.english => 'About',
        AppLanguage.japanese => 'このアプリについて',
      };

  String get aboutSubtitle => switch (language) {
        AppLanguage.simplifiedChinese => '项目状态与安全边界',
        AppLanguage.traditionalChinese => '專案狀態與安全邊界',
        AppLanguage.english => 'Project status and safety boundaries',
        AppLanguage.japanese => 'プロジェクト状況と安全境界',
      };

  String get themeModeTitle => switch (language) {
        AppLanguage.simplifiedChinese => '主题模式',
        AppLanguage.traditionalChinese => '主題模式',
        AppLanguage.english => 'Theme',
        AppLanguage.japanese => 'テーマ',
      };

  String get languageRowSubtitle => switch (language) {
        AppLanguage.simplifiedChinese => '选择应用显示语言',
        AppLanguage.traditionalChinese => '選擇應用顯示語言',
        AppLanguage.english => 'Choose the app display language',
        AppLanguage.japanese => 'アプリの表示言語を選択',
      };

  String get backendApiSubtitle => switch (language) {
        AppLanguage.simplifiedChinese => '当前后端服务地址',
        AppLanguage.traditionalChinese => '目前後端服務位址',
        AppLanguage.english => 'Current backend endpoint',
        AppLanguage.japanese => '現在のバックエンド URL',
      };

  String get notificationsTitle => switch (language) {
        AppLanguage.simplifiedChinese => '消息通知设置',
        AppLanguage.traditionalChinese => '訊息通知設定',
        AppLanguage.english => 'Notification settings',
        AppLanguage.japanese => '通知設定',
      };

  String get notificationsSubtitle => switch (language) {
        AppLanguage.simplifiedChinese => '通知隐私、测试通知、后台同步与轮询间隔',
        AppLanguage.traditionalChinese => '通知隱私、測試通知、背景同步與輪詢間隔',
        AppLanguage.english =>
          'Notification privacy, test notifications, background sync, and polling interval',
        AppLanguage.japanese => '通知のプライバシー、テスト通知、バックグラウンド同期、ポーリング間隔',
      };

  String get createMailPackageTitle => switch (language) {
        AppLanguage.simplifiedChinese => '创建加密包',
        AppLanguage.traditionalChinese => '建立加密包',
        AppLanguage.english => 'Create encrypted package',
        AppLanguage.japanese => '暗号化パッケージを作成',
      };

  String get createMailPackageSubtitle => switch (language) {
        AppLanguage.simplifiedChinese => '导入收件人公钥后生成 v4 邮箱加密包',
        AppLanguage.traditionalChinese => '匯入收件人公鑰後產生 v4 郵箱加密包',
        AppLanguage.english =>
          'Import the recipient public key, then generate a v4 mail package',
        AppLanguage.japanese => '受信者の公開鍵を取り込んで v4 メール暗号パッケージを作成',
      };

  String get decryptMailPackageTitle => switch (language) {
        AppLanguage.simplifiedChinese => '解密加密包',
        AppLanguage.traditionalChinese => '解密加密包',
        AppLanguage.english => 'Decrypt package',
        AppLanguage.japanese => 'パッケージを復号',
      };

  String get decryptMailPackageSubtitle => switch (language) {
        AppLanguage.simplifiedChinese => '导入 .e2eepkg 并使用当前客户端密钥尝试解密',
        AppLanguage.traditionalChinese => '匯入 .e2eepkg 並使用目前客戶端密鑰嘗試解密',
        AppLanguage.english =>
          'Import a .e2eepkg file and try decrypting it with the current client key',
        AppLanguage.japanese => '.e2eepkg を取り込み、現在のクライアント鍵で復号を試行',
      };

  String get themeSystem => switch (language) {
        AppLanguage.simplifiedChinese => '跟随系统',
        AppLanguage.traditionalChinese => '跟隨系統',
        AppLanguage.english => 'System',
        AppLanguage.japanese => 'システムに従う',
      };

  String get themeLight => switch (language) {
        AppLanguage.simplifiedChinese => '浅色模式',
        AppLanguage.traditionalChinese => '淺色模式',
        AppLanguage.english => 'Light',
        AppLanguage.japanese => 'ライト',
      };

  String get themeDark => switch (language) {
        AppLanguage.simplifiedChinese => '深色模式',
        AppLanguage.traditionalChinese => '深色模式',
        AppLanguage.english => 'Dark',
        AppLanguage.japanese => 'ダーク',
      };

  String get onboardingSkip => switch (language) {
        AppLanguage.simplifiedChinese => '跳过',
        AppLanguage.traditionalChinese => '跳過',
        AppLanguage.english => 'Skip',
        AppLanguage.japanese => 'スキップ',
      };

  String get onboardingStart => switch (language) {
        AppLanguage.simplifiedChinese => '开始使用',
        AppLanguage.traditionalChinese => '開始使用',
        AppLanguage.english => 'Get started',
        AppLanguage.japanese => '始める',
      };

  String get onboardingTitle1 => switch (language) {
        AppLanguage.simplifiedChinese => '端到端加密聊天',
        AppLanguage.traditionalChinese => '端到端加密聊天',
        AppLanguage.english => 'End-to-end encrypted chat',
        AppLanguage.japanese => 'エンドツーエンド暗号化チャット',
      };

  String get onboardingBody1 => switch (language) {
        AppLanguage.simplifiedChinese => '消息以密文同步，服务端不保存明文消息和用户私钥。',
        AppLanguage.traditionalChinese => '訊息以密文同步，服務端不保存明文訊息和使用者私鑰。',
        AppLanguage.english =>
          'Messages sync as ciphertext. The server never stores plaintext messages or user private keys.',
        AppLanguage.japanese => 'メッセージは暗号文のまま同期され、サーバーは平文メッセージやユーザー秘密鍵を保存しません。',
      };

  String get onboardingTitle2 => switch (language) {
        AppLanguage.simplifiedChinese => '跨设备使用',
        AppLanguage.traditionalChinese => '跨裝置使用',
        AppLanguage.english => 'Use across devices',
        AppLanguage.japanese => '複数端末で利用',
      };

  String get onboardingBody2 => switch (language) {
        AppLanguage.simplifiedChinese => '每台设备都有自己的密钥，首次使用后可在设备密钥中查看和管理。',
        AppLanguage.traditionalChinese => '每台裝置都有自己的密鑰，首次使用後可在裝置密鑰中檢視和管理。',
        AppLanguage.english =>
          'Each device has its own key. After first use, you can view and manage keys in Device Keys.',
        AppLanguage.japanese => '各端末はそれぞれ独自の鍵を持ちます。初回利用後は端末鍵で確認・管理できます。',
      };

  String get onboardingTitle3 => switch (language) {
        AppLanguage.simplifiedChinese => '谨慎选择后端服务',
        AppLanguage.traditionalChinese => '謹慎選擇後端服務',
        AppLanguage.english => 'Choose the backend carefully',
        AppLanguage.japanese => 'バックエンドは慎重に選択',
      };

  String get onboardingBody3 => switch (language) {
        AppLanguage.simplifiedChinese =>
          '修改后端 API 可能影响账号、同步和元数据暴露，请只连接你信任的服务端。',
        AppLanguage.traditionalChinese =>
          '修改後端 API 可能影響帳號、同步和中繼資料暴露，請只連接你信任的服務端。',
        AppLanguage.english =>
          'Changing the backend API can affect accounts, sync, and metadata exposure. Only connect to servers you trust.',
        AppLanguage.japanese =>
          'バックエンド API の変更は、アカウント・同期・メタデータの露出に影響する可能性があります。信頼できるサーバーだけに接続してください。',
      };

  String get apiSettingsTitle => switch (language) {
        AppLanguage.simplifiedChinese => '后端 API 设置',
        AppLanguage.traditionalChinese => '後端 API 設定',
        AppLanguage.english => 'Backend API settings',
        AppLanguage.japanese => 'バックエンド API 設定',
      };

  String get apiChangeStep1Title => switch (language) {
        AppLanguage.simplifiedChinese => '修改后端 API',
        AppLanguage.traditionalChinese => '修改後端 API',
        AppLanguage.english => 'Change the backend API',
        AppLanguage.japanese => 'バックエンド API を変更',
      };

  String get apiChangeStep1Body => switch (language) {
        AppLanguage.simplifiedChinese =>
          '非官方 API 可能记录你的登录状态、设备公钥、连接查询和网络请求元数据。它不能直接读取端到端加密消息明文，但仍可能影响账号与同步结果。\n\n这是你自己的选择，请只在确认信任新服务端时继续。',
        AppLanguage.traditionalChinese =>
          '非官方 API 可能記錄你的登入狀態、裝置公鑰、連線查詢和網路請求中繼資料。它不能直接讀取端到端加密訊息明文，但仍可能影響帳號與同步結果。\n\n這是你自己的選擇，請只在確認信任新服務端時繼續。',
        AppLanguage.english =>
          'A non-official API may record your login state, device public keys, connection lookups, and network request metadata. It cannot directly read end-to-end encrypted plaintext, but it can still affect your account and sync results.\n\nThis is your choice. Continue only when you trust the new server.',
        AppLanguage.japanese =>
          '非公式 API は、ログイン状態・端末公開鍵・接続照会・ネットワークリクエストのメタデータを記録する可能性があります。エンドツーエンド暗号化された平文を直接読むことはできませんが、アカウントや同期結果には影響し得ます。\n\nこれはあなた自身の選択です。新しいサーバーを信頼できると確認した場合のみ続行してください。',
      };

  String get apiChangeStep2Title => switch (language) {
        AppLanguage.simplifiedChinese => '输入新的 API 地址',
        AppLanguage.traditionalChinese => '輸入新的 API 位址',
        AppLanguage.english => 'Enter the new API URL',
        AppLanguage.japanese => '新しい API URL を入力',
      };

  String get apiChangeStep2Body => switch (language) {
        AppLanguage.simplifiedChinese =>
          '修改后会退出当前登录。你可以恢复默认地址，也可以输入可信的 HTTPS API。',
        AppLanguage.traditionalChinese =>
          '修改後會登出目前帳號。你可以恢復預設位址，也可以輸入可信任的 HTTPS API。',
        AppLanguage.english =>
          'Changing this will sign you out. You can restore the default endpoint or enter a trusted HTTPS API.',
        AppLanguage.japanese =>
          '変更すると現在のログインは解除されます。デフォルトの URL に戻すか、信頼できる HTTPS API を入力できます。',
      };

  String get apiUrlLabel => 'API URL';

  String get apiUrlHelper => switch (language) {
        AppLanguage.simplifiedChinese => '例如：https://api.example.com',
        AppLanguage.traditionalChinese => '例如：https://api.example.com',
        AppLanguage.english => 'Example: https://api.example.com',
        AppLanguage.japanese => '例: https://api.example.com',
      };

  String get apiEnterUrlError => switch (language) {
        AppLanguage.simplifiedChinese => '请输入新的 API 地址',
        AppLanguage.traditionalChinese => '請輸入新的 API 位址',
        AppLanguage.english => 'Enter the new API URL',
        AppLanguage.japanese => '新しい API URL を入力してください',
      };

  String get apiChangeStep3Title => switch (language) {
        AppLanguage.simplifiedChinese => '最后确认',
        AppLanguage.traditionalChinese => '最後確認',
        AppLanguage.english => 'Final confirmation',
        AppLanguage.japanese => '最終確認',
      };

  String get apiChangeStep3Body => switch (language) {
        AppLanguage.simplifiedChinese => '修改 API 后，当前设备会退出登录。请输入确认文本继续。',
        AppLanguage.traditionalChinese => '修改 API 後，目前裝置會登出。請輸入確認文字以繼續。',
        AppLanguage.english =>
          'After changing the API, this device will sign out. Type the confirmation text to continue.',
        AppLanguage.japanese =>
          'API を変更すると、この端末はサインアウトされます。続行するには確認文言を入力してください。',
      };

  String get apiConfirmLabel => switch (language) {
        AppLanguage.simplifiedChinese => '确认文本',
        AppLanguage.traditionalChinese => '確認文字',
        AppLanguage.english => 'Confirmation text',
        AppLanguage.japanese => '確認テキスト',
      };

  String get apiContinue => switch (language) {
        AppLanguage.simplifiedChinese => '继续',
        AppLanguage.traditionalChinese => '繼續',
        AppLanguage.english => 'Continue',
        AppLanguage.japanese => '続行',
      };

  String get apiContinueConfirm => switch (language) {
        AppLanguage.simplifiedChinese => '继续确认',
        AppLanguage.traditionalChinese => '繼續確認',
        AppLanguage.english => 'Continue and confirm',
        AppLanguage.japanese => '確認して続行',
      };

  String get apiConfirmChangeAndLogout => switch (language) {
        AppLanguage.simplifiedChinese => '确认修改并退出登录',
        AppLanguage.traditionalChinese => '確認修改並登出',
        AppLanguage.english => 'Confirm change and sign out',
        AppLanguage.japanese => '変更を確認してサインアウト',
      };

  String get apiCancel => switch (language) {
        AppLanguage.simplifiedChinese => '取消',
        AppLanguage.traditionalChinese => '取消',
        AppLanguage.english => 'Cancel',
        AppLanguage.japanese => 'キャンセル',
      };

  String get apiBack => switch (language) {
        AppLanguage.simplifiedChinese => '返回上一页',
        AppLanguage.traditionalChinese => '返回上一頁',
        AppLanguage.english => 'Back',
        AppLanguage.japanese => '戻る',
      };

  String get apiRestoreDefault => switch (language) {
        AppLanguage.simplifiedChinese => '恢复官方默认 API',
        AppLanguage.traditionalChinese => '恢復官方預設 API',
        AppLanguage.english => 'Restore the official default API',
        AppLanguage.japanese => '公式デフォルト API に戻す',
      };

  String get apiLogoutTitle => switch (language) {
        AppLanguage.simplifiedChinese => '退出登录',
        AppLanguage.traditionalChinese => '登出',
        AppLanguage.english => 'Sign out',
        AppLanguage.japanese => 'サインアウト',
      };

  String get apiLogoutBody => switch (language) {
        AppLanguage.simplifiedChinese => '是否同时删除本地聊天缓存和设备密钥？不删除时，本地密钥会保留在此设备。',
        AppLanguage.traditionalChinese => '是否同時刪除本機聊天快取和裝置密鑰？不刪除時，本機密鑰會保留在此裝置。',
        AppLanguage.english =>
          'Do you also want to delete local chat cache and device keys? If not deleted, the local keys stay on this device.',
        AppLanguage.japanese =>
          'ローカルのチャットキャッシュと端末鍵も削除しますか？削除しない場合、ローカル鍵はこの端末に残ります。',
      };

  String get apiLogoutKeep => switch (language) {
        AppLanguage.simplifiedChinese => '仅退出登录',
        AppLanguage.traditionalChinese => '僅登出',
        AppLanguage.english => 'Sign out only',
        AppLanguage.japanese => 'サインアウトのみ',
      };

  String get apiLogoutDelete => switch (language) {
        AppLanguage.simplifiedChinese => '删除并退出',
        AppLanguage.traditionalChinese => '刪除並登出',
        AppLanguage.english => 'Delete and sign out',
        AppLanguage.japanese => '削除してサインアウト',
      };

  String get apiConfirmValue => switch (language) {
        AppLanguage.simplifiedChinese => '我已确认修改API',
        AppLanguage.traditionalChinese => '我已確認修改API',
        AppLanguage.english => 'I confirm changing the API',
        AppLanguage.japanese => 'API変更を確認しました',
      };

  String get registerTitle => switch (language) {
        AppLanguage.simplifiedChinese => '创建账号',
        AppLanguage.traditionalChinese => '建立帳號',
        AppLanguage.english => 'Create account',
        AppLanguage.japanese => 'アカウント作成',
      };

  String get registerEmailLabel => switch (language) {
        AppLanguage.simplifiedChinese => '邮箱',
        AppLanguage.traditionalChinese => '郵箱',
        AppLanguage.english => 'Email',
        AppLanguage.japanese => 'メール',
      };

  String get registerDisplayNameLabel => switch (language) {
        AppLanguage.simplifiedChinese => '昵称',
        AppLanguage.traditionalChinese => '暱稱',
        AppLanguage.english => 'Display name',
        AppLanguage.japanese => '表示名',
      };

  String get registerDeviceNameLabel => switch (language) {
        AppLanguage.simplifiedChinese => '设备名称',
        AppLanguage.traditionalChinese => '裝置名稱',
        AppLanguage.english => 'Device name',
        AppLanguage.japanese => '端末名',
      };

  String get registerDeviceNameDefault => switch (language) {
        AppLanguage.simplifiedChinese => '主设备',
        AppLanguage.traditionalChinese => '主裝置',
        AppLanguage.english => 'Primary device',
        AppLanguage.japanese => 'メイン端末',
      };

  String get registerPasswordLabel => switch (language) {
        AppLanguage.simplifiedChinese => '密码',
        AppLanguage.traditionalChinese => '密碼',
        AppLanguage.english => 'Password',
        AppLanguage.japanese => 'パスワード',
      };

  String get registerEmailRequired => switch (language) {
        AppLanguage.simplifiedChinese => '请输入邮箱',
        AppLanguage.traditionalChinese => '請輸入郵箱',
        AppLanguage.english => 'Enter your email',
        AppLanguage.japanese => 'メールアドレスを入力してください',
      };

  String get registerDisplayNameRequired => switch (language) {
        AppLanguage.simplifiedChinese => '请输入昵称',
        AppLanguage.traditionalChinese => '請輸入暱稱',
        AppLanguage.english => 'Enter a display name',
        AppLanguage.japanese => '表示名を入力してください',
      };

  String get registerPasswordTooShort => switch (language) {
        AppLanguage.simplifiedChinese => '密码至少 8 位',
        AppLanguage.traditionalChinese => '密碼至少 8 位',
        AppLanguage.english => 'Password must be at least 8 characters',
        AppLanguage.japanese => 'パスワードは 8 文字以上です',
      };

  String get registerFailed => switch (language) {
        AppLanguage.simplifiedChinese => '注册失败，请检查网络或稍后重试',
        AppLanguage.traditionalChinese => '註冊失敗，請檢查網路或稍後重試',
        AppLanguage.english =>
          'Sign-up failed. Check your network and try again.',
        AppLanguage.japanese => '登録に失敗しました。ネットワークを確認して再試行してください。',
      };

  String get registerButton => switch (language) {
        AppLanguage.simplifiedChinese => '注册',
        AppLanguage.traditionalChinese => '註冊',
        AppLanguage.english => 'Sign up',
        AppLanguage.japanese => '登録',
      };

  String get registerAlreadyHaveAccount => switch (language) {
        AppLanguage.simplifiedChinese => '已有账号，去登录',
        AppLanguage.traditionalChinese => '已有帳號，去登入',
        AppLanguage.english => 'Already have an account? Sign in',
        AppLanguage.japanese => 'すでにアカウントをお持ちですか？ログイン',
      };

  String get settingsPageTitle => switch (language) {
        AppLanguage.simplifiedChinese => '高级设置',
        AppLanguage.traditionalChinese => '進階設定',
        AppLanguage.english => 'Advanced settings',
        AppLanguage.japanese => '詳細設定',
      };

  String get settingsCurrentVersion => switch (language) {
        AppLanguage.simplifiedChinese => '当前版本',
        AppLanguage.traditionalChinese => '目前版本',
        AppLanguage.english => 'Current version',
        AppLanguage.japanese => '現在のバージョン',
      };

  String get settingsCheckUpdate => switch (language) {
        AppLanguage.simplifiedChinese => '检查更新',
        AppLanguage.traditionalChinese => '檢查更新',
        AppLanguage.english => 'Check for updates',
        AppLanguage.japanese => '更新を確認',
      };

  String get settingsCheckUpdateSubtitle => switch (language) {
        AppLanguage.simplifiedChinese => '校验更新清单签名并下载安装包',
        AppLanguage.traditionalChinese => '驗證更新清單簽章並下載安裝包',
        AppLanguage.english =>
          'Verify the update manifest signature and download the installer',
        AppLanguage.japanese => '更新マニフェストの署名を検証してインストーラをダウンロード',
      };

  String get updateManifestInvalid => switch (language) {
        AppLanguage.simplifiedChinese => '更新清单签名无效。',
        AppLanguage.traditionalChinese => '更新清單簽章無效。',
        AppLanguage.english => 'The update manifest signature is invalid.',
        AppLanguage.japanese => '更新マニフェストの署名が無効です。',
      };

  String get updateManifestMissingSha => switch (language) {
        AppLanguage.simplifiedChinese => '更新清单缺少 SHA-256 校验值。',
        AppLanguage.traditionalChinese => '更新清單缺少 SHA-256 校驗值。',
        AppLanguage.english =>
          'The update manifest is missing the SHA-256 checksum.',
        AppLanguage.japanese => '更新マニフェストに SHA-256 チェックサムがありません。',
      };

  String get updateCheckFailed => switch (language) {
        AppLanguage.simplifiedChinese => '检查更新失败，请稍后重试',
        AppLanguage.traditionalChinese => '檢查更新失敗，請稍後重試',
        AppLanguage.english => 'Update check failed. Try again later.',
        AppLanguage.japanese => '更新の確認に失敗しました。後でもう一度お試しください。',
      };

  String get updateAlreadyLatest => switch (language) {
        AppLanguage.simplifiedChinese => '当前已经是最新版本',
        AppLanguage.traditionalChinese => '目前已是最新版本',
        AppLanguage.english => 'You are already on the latest version',
        AppLanguage.japanese => 'すでに最新バージョンです',
      };

  String get updateFoundNewVersion => switch (language) {
        AppLanguage.simplifiedChinese => '发现新版本',
        AppLanguage.traditionalChinese => '發現新版本',
        AppLanguage.english => 'New version found',
        AppLanguage.japanese => '新しいバージョンがあります',
      };

  String get updateCancelDownload => switch (language) {
        AppLanguage.simplifiedChinese => '暂不下载',
        AppLanguage.traditionalChinese => '暫不下載',
        AppLanguage.english => 'Not now',
        AppLanguage.japanese => '今はしない',
      };

  String get updateDownloadNow => switch (language) {
        AppLanguage.simplifiedChinese => '下载更新',
        AppLanguage.traditionalChinese => '下載更新',
        AppLanguage.english => 'Download update',
        AppLanguage.japanese => '更新をダウンロード',
      };

  String get updateDownloading => switch (language) {
        AppLanguage.simplifiedChinese => '正在下载安装包',
        AppLanguage.traditionalChinese => '正在下載安裝包',
        AppLanguage.english => 'Downloading installer',
        AppLanguage.japanese => 'インストーラをダウンロード中',
      };

  String get updateSaveDialogTitle => switch (language) {
        AppLanguage.simplifiedChinese => '保存更新安装包',
        AppLanguage.traditionalChinese => '儲存更新安裝包',
        AppLanguage.english => 'Save update installer',
        AppLanguage.japanese => '更新インストーラを保存',
      };

  String get updateSaveCanceled => switch (language) {
        AppLanguage.simplifiedChinese => '已取消保存更新安装包',
        AppLanguage.traditionalChinese => '已取消儲存更新安裝包',
        AppLanguage.english => 'Update installer save canceled',
        AppLanguage.japanese => 'インストーラの保存をキャンセルしました',
      };

  String get updateSavedOpenManager => switch (language) {
        AppLanguage.simplifiedChinese => '安装包已保存，请从系统文件管理器中安装',
        AppLanguage.traditionalChinese => '安裝包已儲存，請從系統檔案管理器中安裝',
        AppLanguage.english =>
          'The installer has been saved. Install it from your system file manager.',
        AppLanguage.japanese => 'インストーラを保存しました。システムのファイルマネージャーからインストールしてください。',
      };

  String get updateDownloadFailed => switch (language) {
        AppLanguage.simplifiedChinese => '下载失败',
        AppLanguage.traditionalChinese => '下載失敗',
        AppLanguage.english => 'Download failed',
        AppLanguage.japanese => 'ダウンロードに失敗しました',
      };

  String get languageSimplifiedChinese => switch (language) {
        AppLanguage.simplifiedChinese => '简体中文',
        AppLanguage.traditionalChinese => '簡體中文',
        AppLanguage.english => 'Simplified Chinese',
        AppLanguage.japanese => '簡体中国語',
      };

  String get languageTraditionalChinese => switch (language) {
        AppLanguage.simplifiedChinese => '繁体中文',
        AppLanguage.traditionalChinese => '繁體中文',
        AppLanguage.english => 'Traditional Chinese',
        AppLanguage.japanese => '繁体中国語',
      };

  String get languageEnglish => switch (language) {
        AppLanguage.simplifiedChinese => '英语',
        AppLanguage.traditionalChinese => '英語',
        AppLanguage.english => 'English',
        AppLanguage.japanese => '英語',
      };

  String get languageJapanese => switch (language) {
        AppLanguage.simplifiedChinese => '日语',
        AppLanguage.traditionalChinese => '日語',
        AppLanguage.english => 'Japanese',
        AppLanguage.japanese => '日本語',
      };

  String languageOptionLabel(AppLanguage option) {
    return switch (option) {
      AppLanguage.simplifiedChinese => languageSimplifiedChinese,
      AppLanguage.traditionalChinese => languageTraditionalChinese,
      AppLanguage.english => languageEnglish,
      AppLanguage.japanese => languageJapanese,
    };
  }

  String themeModeLabel(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.system => themeSystem,
      ThemeMode.light => themeLight,
      ThemeMode.dark => themeDark,
    };
  }
}
