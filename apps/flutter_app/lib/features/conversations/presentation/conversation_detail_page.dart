import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../../attachments/data/sticker_repository.dart';

import '../../../core/auth/session_controller.dart';
import '../../../config/api_base_url_controller.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/network/authenticated_web_socket.dart';
import '../../../core/network/dio_factory.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/security/privacy_protection_controller.dart';
import '../../../core/network/service_connectivity.dart';
import '../../../core/sync/message_sync_controller.dart';
import '../../../security/identity_key_manager.dart';
import '../../../security/message_crypto.dart';
import '../../../security/safety_code.dart';
import '../../../security/safety_code_qr.dart';
import '../../../security/safety_verification_store.dart';
import '../../attachments/data/attachment_dtos.dart';
import '../../attachments/data/attachment_repository.dart';
import '../../attachments/presentation/attachment_message_bubble.dart';
import '../../contacts/data/contact_repository.dart';
import '../../keys/data/device_key_repository.dart';
import '../data/conversation_cache_repository.dart';
import '../data/conversation_local_settings.dart';
import '../data/conversation_dtos.dart';
import '../data/conversation_repository.dart';
import '../data/message_content.dart';
import 'widgets/message_bubble.dart';

final messagesProvider = FutureProvider.autoDispose
    .family<({List<CiphertextMessage> messages, bool hasMore}), String>(
  (ref, conversationId) {
    return ref
        .watch(conversationRepositoryProvider)
        .listMessages(conversationId);
  },
);

final memberKeysProvider =
    FutureProvider.autoDispose.family((ref, String conversationId) {
  return ref
      .watch(conversationRepositoryProvider)
      .listMemberKeys(conversationId);
});

final memberDeviceDisplayProvider =
    FutureProvider.autoDispose.family((ref, String conversationId) {
  return ref
      .watch(conversationRepositoryProvider)
      .listMemberKeys(conversationId, verifySignatures: false);
});

final conversationDetailProvider =
    FutureProvider.autoDispose.family((ref, String conversationId) {
  return ref
      .watch(conversationRepositoryProvider)
      .getConversation(conversationId);
});

final conversationMembersProvider =
    FutureProvider.autoDispose.family((ref, String conversationId) {
  return ref
      .watch(conversationRepositoryProvider)
      .listConversationMembers(conversationId);
});

final conversationEventsProvider =
    FutureProvider.autoDispose.family((ref, String conversationId) {
  return ref
      .watch(conversationRepositoryProvider)
      .listConversationEvents(conversationId);
});

final messageCryptoServiceProvider = Provider<MessageCryptoService>((ref) {
  return MessageCryptoService(
    identityKeyManager: ref.watch(identityKeyManagerProvider),
    groupKeyStore: ref.watch(groupKeyStoreProvider),
  );
});

final Set<String> _groupEnvelopeCacheKeys = <String>{};
final Map<String, Future<void>> _groupEnvelopeInFlight =
    <String, Future<void>>{};

bool canSendEncryptedMessage({
  required String? currentUserId,
  required IdentityKeyRecord? localRecord,
  required DevicePublicKeys? recipientDevice,
  required String? recipientUserId,
  required bool sending,
}) {
  final senderDeviceId = localRecord?.serverDeviceId;
  return currentUserId != null &&
      localRecord != null &&
      senderDeviceId != null &&
      senderDeviceId.isNotEmpty &&
      recipientDevice != null &&
      recipientDevice.keyId.isNotEmpty &&
      recipientUserId != null &&
      !sending;
}

const Set<String> _chatTimelineEventTypes = {
  'screenshot_or_recording_detected',
  'screenshot_protection_disable_requested',
  'screenshot_protection_disable_approved',
  'screenshot_protection_disable_rejected',
};

int _compareConversationEvents(ConversationEvent a, ConversationEvent b) {
  final byTime = a.createdAt.compareTo(b.createdAt);
  if (byTime != 0) return byTime;
  return a.id.compareTo(b.id);
}

class ConversationDetailPage extends ConsumerStatefulWidget {
  final String conversationId;
  final String? focusMessageId;
  final String? focusKeyword;

  const ConversationDetailPage({
    super.key,
    required this.conversationId,
    this.focusMessageId,
    this.focusKeyword,
  });

  @override
  ConsumerState<ConversationDetailPage> createState() =>
      _ConversationDetailPageState();
}

class _ConversationDetailPageState extends ConsumerState<ConversationDetailPage>
    with WidgetsBindingObserver {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _messageController = TextEditingController();
  final Map<String, GlobalKey> _messageAnchorKeys = <String, GlobalKey>{};
  Timer? _detailRefreshTimer;
  Timer? _wsHeartbeatTimer;
  Timer? _wsPongTimeoutTimer;
  Timer? _wsDebounceTimer;
  Timer? _wsReconnectTimer;
  WebSocketChannel? _roomSocket;
  StreamSubscription? _roomSocketSub;
  int _wsReconnectAttempt = 0;
  String _wsStatus = 'connecting';
  bool _wsReconnectScheduled = false;
  DateTime? _lastWsInvalidateAt;
  bool _didScrollToInitialMessage = false;
  bool _didExhaustInitialMessageLookup = false;
  int _initialMessageScrollAttempts = 0;
  bool _isResolvingFocusedMessage = false;
  bool _focusMessageResolutionQueued = false;
  bool _hasInitialScrolledToLatest = false;
  bool _sending = false;
  bool _showAttachmentPanel = false;
  double _lastBottomInset = 0;
  final ImagePicker _imagePicker = ImagePicker();
  _ReplyDraft? _replyDraft;
  final List<_PendingOutgoingMessage> _pendingOutgoing = [];
  final List<int> _deviceChangeWarningAnchors = <int>[];
  String? _highlightMessageId;
  bool _isRetainedMember = false;
  bool _isBlockedByContact = false;
  List<CiphertextMessage> _accumulatedMessages = [];
  bool _hasMoreOlder = true;
  bool _isLoadingHistory = false;
  bool? _lastSecureScreenPreference;
  bool _syncingPrivacyControls = false;
  bool _privacyControlsSyncQueued = false;
  bool _initialGroupKeyWarmupDone = false;
  static const double _chatSettingsSheetMaxHeightFactor =
      0.92; // 聊天设置抽屉高度占比，可单独在此调整

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref
        .read(privacyProtectionControllerProvider.notifier)
        .setActiveConversation(widget.conversationId);
    _scrollController.addListener(_onScroll);
    _connectRoomWebSocket();
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId != null) {
      unawaited(
        ref
            .read(conversationLocalSettingsProvider)
            .markReadNow(userId, widget.conversationId),
      );
      unawaited(_syncPrivacyControls(userId));
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_isLoadingHistory || !_hasMoreOlder) return;
    if (_scrollController.position.pixels < 200) {
      _loadMoreHistory();
    }
  }

  @override
  void dispose() {
    _detailRefreshTimer?.cancel();
    _wsHeartbeatTimer?.cancel();
    _wsPongTimeoutTimer?.cancel();
    _wsDebounceTimer?.cancel();
    _wsReconnectTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_roomSocketSub?.cancel());
    unawaited(_roomSocket?.sink.close());
    ref
        .read(privacyProtectionControllerProvider.notifier)
        .setActiveConversation(null);
    ref
        .read(privacyProtectionControllerProvider.notifier)
        .setConversationScreenshotProtectionEnabled(false);
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _connectRoomWebSocket() {
    unawaited(_connectRoomWebSocketAuthenticated());
  }

  Future<void> _connectRoomWebSocketAuthenticated() async {
    final apiBase = ref.read(apiBaseUrlControllerProvider);
    final baseUri = Uri.parse(apiBase);
    final wsScheme = baseUri.scheme == 'https' ? 'wss' : 'ws';
    final wsUri = Uri(
      scheme: wsScheme,
      host: baseUri.host,
      port: baseUri.hasPort ? baseUri.port : null,
      path: '/ws/rooms/${widget.conversationId}',
    );
    try {
      if (mounted) {
        setState(() => _wsStatus =
            _wsReconnectAttempt > 0 ? 'reconnecting' : 'connecting');
      }
      final sessionToken =
          await ref.read(sessionCookieStoreProvider).readSessionToken();
      if (!mounted) return;
      final channel = connectAuthenticatedWebSocket(
        uri: wsUri,
        sessionToken: sessionToken,
      );
      _roomSocket = channel;
      _wsReconnectScheduled = false;
      _roomSocketSub = channel.stream.listen((event) {
        if (!mounted) return;
        if (event is String && event.contains('"type":"pong"')) {
          _wsPongTimeoutTimer?.cancel();
          ref
              .read(messageSyncControllerProvider.notifier)
              .reportWebSocketHealth(
                connected: true,
                receivedPong: true,
              );
          if (_wsReconnectAttempt > 0 || _wsStatus != 'connected') {
            setState(() => _wsStatus =
                _wsReconnectAttempt > 0 ? 'reconnected' : 'connected');
          }
          _wsReconnectAttempt = 0;
          return;
        }
        _handleRoomSocketEvent(event);
      }, onError: (_) {
        ref.read(messageSyncControllerProvider.notifier).reportWebSocketHealth(
              connected: false,
              reconnectFailed: true,
            );
        _scheduleReconnect();
      }, onDone: () {
        ref.read(messageSyncControllerProvider.notifier).reportWebSocketHealth(
              connected: false,
              reconnectFailed: true,
            );
        _scheduleReconnect();
      });
      _wsHeartbeatTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        try {
          _roomSocket?.sink.add('ping');
          _wsPongTimeoutTimer?.cancel();
          _wsPongTimeoutTimer = Timer(const Duration(seconds: 12), () {
            _scheduleReconnect();
          });
        } catch (_) {}
      });
      if (mounted) {
        setState(() =>
            _wsStatus = _wsReconnectAttempt > 0 ? 'reconnected' : 'connected');
      }
      ref.read(messageSyncControllerProvider.notifier).reportWebSocketHealth(
            connected: true,
          );
      _wsReconnectAttempt = 0;
    } catch (_) {}
  }

  void _debouncedInvalidateMessages() {
    _wsDebounceTimer?.cancel();
    _wsDebounceTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      final now = DateTime.now();
      final last = _lastWsInvalidateAt;
      if (last != null &&
          now.difference(last) < const Duration(milliseconds: 800)) {
        return;
      }
      _lastWsInvalidateAt = now;
      ref.invalidate(messagesProvider(widget.conversationId));
    });
  }

  void _handleRoomSocketEvent(dynamic event) {
    if (event is! String) {
      _debouncedInvalidateMessages();
      return;
    }
    Map<String, dynamic>? payload;
    try {
      final decoded = jsonDecode(event);
      if (decoded is Map<String, dynamic>) {
        payload = decoded;
      } else if (decoded is Map) {
        payload = decoded.map(
          (key, value) => MapEntry(key.toString(), value),
        );
      }
    } catch (_) {}
    final type = payload?['type']?.toString();
    switch (type) {
      case 'message_created':
        _debouncedInvalidateMessages();
        return;
      case 'key_rotated':
      case 'member_added':
      case 'device_added':
        ref.invalidate(conversationEventsProvider(widget.conversationId));
        ref.invalidate(memberKeysProvider(widget.conversationId));
        ref.invalidate(memberDeviceDisplayProvider(widget.conversationId));
        ref.invalidate(conversationDetailProvider(widget.conversationId));
        unawaited(_refreshGroupKeysFromState(
          silent: true,
          force: true,
        ));
        return;
      default:
        ref.invalidate(conversationEventsProvider(widget.conversationId));
    }
  }

  void _scheduleReconnect() {
    if (_wsReconnectScheduled) return;
    _wsReconnectScheduled = true;
    _wsHeartbeatTimer?.cancel();
    _wsPongTimeoutTimer?.cancel();
    unawaited(_roomSocketSub?.cancel());
    unawaited(_roomSocket?.sink.close());
    _roomSocketSub = null;
    _roomSocket = null;
    _wsReconnectTimer?.cancel();
    _wsReconnectAttempt += 1;
    final int seconds =
        (_wsReconnectAttempt > 6 ? 30 : (1 << (_wsReconnectAttempt - 1)))
            .clamp(1, 30);
    if (mounted) {
      setState(() => _wsStatus = 'disconnected');
    }
    ref.read(messageSyncControllerProvider.notifier).reportWebSocketHealth(
          connected: false,
          reconnectFailed: true,
        );
    _wsReconnectTimer = Timer(Duration(seconds: seconds), () {
      if (!mounted) return;
      _connectRoomWebSocket();
    });
  }

  String _groupEnvelopeCacheKey({
    required String conversationId,
    required String recipientDeviceId,
  }) {
    return '$conversationId::$recipientDeviceId';
  }

  Future<void> _refreshGroupKeysFromState({
    bool silent = false,
    bool force = false,
  }) async {
    final conversation =
        ref.read(conversationDetailProvider(widget.conversationId)).valueOrNull;
    final senderDeviceId =
        ref.read(identityKeyRecordProvider).valueOrNull?.serverDeviceId;
    if (conversation == null ||
        conversation.kind != 'group' ||
        senderDeviceId == null ||
        senderDeviceId.isEmpty) {
      return;
    }
    await _refreshGroupKeys(
      conversation: conversation,
      senderDeviceId: senderDeviceId,
      silent: silent,
      force: force,
    );
  }

  Future<void> _ensureGroupKeyEnvelopes({
    required String conversationId,
    required String recipientDeviceId,
    int? expectedKeyVersion,
    bool force = false,
  }) async {
    final cacheKey = _groupEnvelopeCacheKey(
      conversationId: conversationId,
      recipientDeviceId: recipientDeviceId,
    );
    if (!force) {
      if (_groupEnvelopeCacheKeys.contains(cacheKey)) return;
      if (expectedKeyVersion != null) {
        final hasKey = await ref.read(messageCryptoServiceProvider).hasGroupKey(
              conversationId: conversationId,
              keyVersion: expectedKeyVersion,
            );
        if (hasKey) {
          _groupEnvelopeCacheKeys.add(cacheKey);
          return;
        }
      }
    }
    final inFlight = _groupEnvelopeInFlight[cacheKey];
    if (inFlight != null) {
      await inFlight;
      return;
    }
    final future = () async {
      final envelopes =
          await ref.read(conversationRepositoryProvider).listGroupKeyEnvelopes(
                conversationId: conversationId,
                recipientDeviceId: recipientDeviceId,
              );
      await ref
          .read(messageCryptoServiceProvider)
          .importGroupKeyEnvelopes(envelopes: envelopes);
      _groupEnvelopeCacheKeys.add(cacheKey);
    }();
    _groupEnvelopeInFlight[cacheKey] = future;
    try {
      await future;
    } finally {
      _groupEnvelopeInFlight.remove(cacheKey);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref
        .read(privacyProtectionControllerProvider.notifier)
        .setAppLifecycleState(state);
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      return;
    }
    if (state != AppLifecycleState.resumed) {
      return;
    }
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId != null) {
      unawaited(_syncPrivacyControls(userId));
    }
    if (_roomSocket == null || _wsStatus == 'disconnected') {
      _scheduleReconnect();
      return;
    }
    try {
      _roomSocket?.sink.add('ping');
      _wsPongTimeoutTimer?.cancel();
      _wsPongTimeoutTimer = Timer(const Duration(seconds: 6), () {
        _scheduleReconnect();
      });
    } catch (_) {
      _scheduleReconnect();
    }
  }

  Future<void> _syncPrivacyControls(String userId) async {
    if (_syncingPrivacyControls) {
      _privacyControlsSyncQueued = true;
      return;
    }
    _syncingPrivacyControls = true;
    try {
      ref
          .read(privacyProtectionControllerProvider.notifier)
          .setActiveConversation(widget.conversationId);
      final settings = ref.read(conversationLocalSettingsProvider);
      final secureScreen = await ref
          .read(conversationRepositoryProvider)
          .getScreenshotProtectionEnabled(widget.conversationId);
      final privacyBlur = await settings.globalPrivacyBlurEnabled(userId);
      if (!mounted) return;
      ref
          .read(privacyProtectionControllerProvider.notifier)
          .setGlobalPrivacyBlurEnabled(privacyBlur);
      if (_lastSecureScreenPreference != secureScreen) {
        _lastSecureScreenPreference = secureScreen;
        ref
            .read(privacyProtectionControllerProvider.notifier)
            .setConversationScreenshotProtectionEnabled(secureScreen);
      }
    } finally {
      _syncingPrivacyControls = false;
      if (_privacyControlsSyncQueued) {
        _privacyControlsSyncQueued = false;
        if (mounted) {
          unawaited(_syncPrivacyControls(userId));
        }
      }
    }
  }

  Future<void> _respondToScreenshotDisableRequest(bool approve) async {
    final currentUserId = ref.read(sessionControllerProvider).user?.id;
    try {
      final repository = ref.read(conversationRepositoryProvider);
      if (approve) {
        await repository.setScreenshotProtectionEnabled(
          widget.conversationId,
          false,
          approveDisable: true,
        );
      } else {
        await repository
            .rejectDisableScreenshotProtection(widget.conversationId);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(approve ? '已同意关闭' : '已拒绝')),
      );
    } on AppError catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } finally {
      _lastSecureScreenPreference = null;
      if (mounted) {
        ref.invalidate(conversationEventsProvider(widget.conversationId));
        ref.invalidate(conversationDetailProvider(widget.conversationId));
        if (currentUserId != null) {
          await _syncPrivacyControls(currentUserId);
        }
      }
    }
  }

  void _scrollToLatest({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent > 0) {
        if (animated) {
          _scrollController.animateTo(
            maxExtent,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        } else {
          _scrollController.jumpTo(maxExtent);
        }
      }
    });
  }

  void _mergeInitialMessages(List<CiphertextMessage> messages, bool hasMore) {
    final wasEmpty = _accumulatedMessages.isEmpty;
    final atBottom = _scrollController.hasClients
        ? (_scrollController.position.maxScrollExtent -
                _scrollController.offset) <
            80
        : true;
    final existingIds = _accumulatedMessages.map((m) => m.id).toSet();
    final newItems =
        messages.where((m) => !existingIds.contains(m.id)).toList();
    if (newItems.isEmpty) {
      if (_hasMoreOlder != hasMore) {
        setState(() => _hasMoreOlder = hasMore);
      }
      return;
    }
    setState(() {
      _accumulatedMessages = [
        ..._accumulatedMessages,
        ...newItems,
      ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      _hasMoreOlder = hasMore;
    });
    if (!wasEmpty && atBottom && widget.focusMessageId == null) {
      _scrollToLatest();
    }
  }

  Future<bool> _loadMoreHistory({bool preserveViewport = true}) async {
    if (_isLoadingHistory || !_hasMoreOlder) return false;
    if (_accumulatedMessages.isEmpty) return false;
    setState(() => _isLoadingHistory = true);
    final oldMaxExtent = _scrollController.hasClients
        ? _scrollController.position.maxScrollExtent
        : 0.0;
    final oldOffset =
        _scrollController.hasClients ? _scrollController.offset : 0.0;
    try {
      final oldest = _accumulatedMessages.first;
      final result = await ref
          .read(conversationRepositoryProvider)
          .listMessages(widget.conversationId,
              before: oldest.createdAt.millisecondsSinceEpoch);
      final existingIds = _accumulatedMessages.map((m) => m.id).toSet();
      final newItems =
          result.messages.where((m) => !existingIds.contains(m.id)).toList();
      if (!mounted) return false;
      setState(() {
        _accumulatedMessages = [
          ...newItems,
          ..._accumulatedMessages,
        ];
        _hasMoreOlder = result.hasMore;
        _isLoadingHistory = false;
      });
      if (preserveViewport) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;
          final nextMaxExtent = _scrollController.position.maxScrollExtent;
          final delta = nextMaxExtent - oldMaxExtent;
          if (delta <= 0) return;
          _scrollController.jumpTo(
            (oldOffset + delta).clamp(
              0.0,
              _scrollController.position.maxScrollExtent,
            ),
          );
        });
      }
      return newItems.isNotEmpty;
    } catch (_) {
      if (mounted) setState(() => _isLoadingHistory = false);
      return false;
    }
  }

  void _scrollToLatestAfterKeyboard() {
    if (!_scrollController.hasClients) return;
    Future.delayed(const Duration(milliseconds: 350), () {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent > 0) {
        _scrollController.animateTo(
          maxExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _scrollToMessage(List<CiphertextMessage> messages) {
    final messageId = widget.focusMessageId;
    if (messageId == null || _didScrollToInitialMessage) return;
    final index = messages.indexWhere((message) => message.id == messageId);
    if (index < 0 || !_scrollController.hasClients) return;
    final anchorKey = _messageAnchorKeys.putIfAbsent(
      messageId,
      () => GlobalKey(debugLabel: 'message_$messageId'),
    );
    final targetContext = anchorKey.currentContext;
    if (targetContext != null) {
      _didScrollToInitialMessage = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final latestContext = anchorKey.currentContext;
        if (latestContext == null) return;
        Scrollable.ensureVisible(
          latestContext,
          alignment: 0.25,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      });
      return;
    }
    if (_initialMessageScrollAttempts >= 3) {
      _didScrollToInitialMessage = true;
      return;
    }
    _initialMessageScrollAttempts += 1;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final estimatedOffset = messages.length <= 1
        ? 0.0
        : (maxExtent * (index / (messages.length - 1))).clamp(0.0, maxExtent);
    _scrollController.jumpTo(estimatedOffset);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _scrollToMessage(messages);
      }
    });
  }

  void _scheduleFocusedMessageResolution(List<CiphertextMessage> messages) {
    final messageId = widget.focusMessageId;
    if (messageId == null ||
        _didScrollToInitialMessage ||
        _didExhaustInitialMessageLookup ||
        _isResolvingFocusedMessage ||
        _focusMessageResolutionQueued) {
      return;
    }
    if (messages.any((message) => message.id == messageId)) {
      _initialMessageScrollAttempts = 0;
      return;
    }
    _focusMessageResolutionQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusMessageResolutionQueued = false;
      if (!mounted) return;
      unawaited(_ensureFocusedMessageLoaded(messageId));
    });
  }

  Future<void> _ensureFocusedMessageLoaded(String messageId) async {
    if (_isResolvingFocusedMessage || _didScrollToInitialMessage) return;
    _isResolvingFocusedMessage = true;
    try {
      while (mounted && !_didScrollToInitialMessage) {
        final found =
            _accumulatedMessages.any((message) => message.id == messageId);
        if (found) {
          _initialMessageScrollAttempts = 0;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _scrollToMessage(_accumulatedMessages);
            }
          });
          return;
        }
        if (!_hasMoreOlder) {
          _didExhaustInitialMessageLookup = true;
          return;
        }
        final loadedMore = await _loadMoreHistory(preserveViewport: false);
        if (!mounted) return;
        if (!loadedMore) {
          _didExhaustInitialMessageLookup = true;
          return;
        }
      }
    } finally {
      _isResolvingFocusedMessage = false;
    }
  }

  String _composeOutgoingText(String text) {
    final trimmed = text.trim();
    final reply = _replyDraft;
    if (reply == null) return trimmed;
    return QuotedMessageContent(
      text: trimmed,
      replyToMessageId: reply.messageId,
      replyPreview: reply.preview,
    ).encode();
  }

  void _startReply(CiphertextMessage message, String preview) {
    setState(() {
      _replyDraft = _ReplyDraft(
        messageId: message.id,
        preview: preview.trim().isEmpty ? '[消息]' : preview.trim(),
      );
    });
    _scrollToLatest();
  }

  Future<void> _recallMessage(CiphertextMessage message) async {
    try {
      await ref.read(conversationRepositoryProvider).recallMessage(message.id);
      ref.invalidate(messagesProvider(widget.conversationId));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('消息已撤回')),
      );
    } on AppError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _sendEncrypted({
    required String senderUserId,
    required DevicePublicKeys recipientDevice,
    required String recipientUserId,
    required String senderDeviceId,
  }) async {
    final plaintext = _composeOutgoingText(_messageController.text);
    if (plaintext.isEmpty) return;
    final displayContent = QuotedMessageContent.decode(plaintext);
    final pendingId = 'pending_${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _sending = true;
      _messageController.clear();
      _replyDraft = null;
      _pendingOutgoing.add(_PendingOutgoingMessage(
        id: pendingId,
        text: displayContent.text,
        quotePreview: displayContent.replyPreview,
      ));
    });
    _scrollToLatest();
    try {
      final clientMessageId = 'client_${DateTime.now().microsecondsSinceEpoch}';
      final encryptedMessage =
          await ref.read(messageCryptoServiceProvider).encryptMessage(
                plaintext: plaintext,
                conversationId: widget.conversationId,
                clientMessageId: clientMessageId,
                senderUserId: senderUserId,
                recipientUserId: recipientUserId,
                recipientDevice: recipientDevice,
              );
      await ref.read(conversationRepositoryProvider).sendEncryptedMessage(
            conversationId: widget.conversationId,
            senderDeviceId: senderDeviceId,
            encryptedMessage: encryptedMessage,
            clientMessageId: clientMessageId,
          );
      _pendingOutgoing.removeWhere((item) => item.id == pendingId);
      ref.invalidate(messagesProvider(widget.conversationId));
      _scrollToLatest();
    } on AppError catch (error) {
      if (mounted) {
        setState(() {
          final index =
              _pendingOutgoing.indexWhere((item) => item.id == pendingId);
          if (index != -1) {
            _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
              failed: true,
              onRetry: () => _retryFailedTextMessage(
                pendingId: pendingId,
                plaintext: plaintext,
                senderUserId: senderUserId,
                recipientUserId: recipientUserId,
                recipientDevice: recipientDevice,
                senderDeviceId: senderDeviceId,
              ),
            );
          }
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on StateError catch (error) {
      if (mounted) {
        setState(() {
          final index =
              _pendingOutgoing.indexWhere((item) => item.id == pendingId);
          if (index != -1) {
            _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
              failed: true,
              onRetry: () => _retryFailedTextMessage(
                pendingId: pendingId,
                plaintext: plaintext,
                senderUserId: senderUserId,
                recipientUserId: recipientUserId,
                recipientDevice: recipientDevice,
                senderDeviceId: senderDeviceId,
              ),
            );
          }
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
        });
      }
    }
  }

  Future<void> _retryFailedTextMessage({
    required String pendingId,
    required String plaintext,
    required String senderUserId,
    required DevicePublicKeys recipientDevice,
    required String recipientUserId,
    required String senderDeviceId,
  }) async {
    setState(() {
      final index = _pendingOutgoing.indexWhere((item) => item.id == pendingId);
      if (index != -1) {
        _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
          failed: false,
          onRetry: null,
        );
      }
      _sending = true;
    });
    try {
      final clientMessageId = 'client_${DateTime.now().microsecondsSinceEpoch}';
      final encryptedMessage =
          await ref.read(messageCryptoServiceProvider).encryptMessage(
                plaintext: plaintext,
                conversationId: widget.conversationId,
                clientMessageId: clientMessageId,
                senderUserId: senderUserId,
                recipientUserId: recipientUserId,
                recipientDevice: recipientDevice,
              );
      await ref.read(conversationRepositoryProvider).sendEncryptedMessage(
            conversationId: widget.conversationId,
            senderDeviceId: senderDeviceId,
            encryptedMessage: encryptedMessage,
            clientMessageId: clientMessageId,
          );
      if (!mounted) return;
      setState(() {
        _pendingOutgoing.removeWhere((item) => item.id == pendingId);
      });
      ref.invalidate(messagesProvider(widget.conversationId));
    } on AppError catch (error) {
      if (!mounted) return;
      setState(() {
        final index =
            _pendingOutgoing.indexWhere((item) => item.id == pendingId);
        if (index != -1) {
          _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
            failed: true,
            onRetry: () => _retryFailedTextMessage(
              pendingId: pendingId,
              plaintext: plaintext,
              senderUserId: senderUserId,
              recipientUserId: recipientUserId,
              recipientDevice: recipientDevice,
              senderDeviceId: senderDeviceId,
            ),
          );
        }
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  Future<void> _sendGroupEncrypted({
    required ConversationSummary conversation,
    required String senderUserId,
    required String senderDeviceId,
  }) async {
    final keyVersion = conversation.currentKeyVersion;
    if (keyVersion == null || keyVersion <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('群组密钥不可用，暂时无法发送消息')),
      );
      return;
    }

    final plaintext = _composeOutgoingText(_messageController.text);
    if (plaintext.isEmpty) return;
    final displayContent = QuotedMessageContent.decode(plaintext);
    final pendingId = 'pending_${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _sending = true;
      _messageController.clear();
      _replyDraft = null;
      _pendingOutgoing.add(_PendingOutgoingMessage(
        id: pendingId,
        text: displayContent.text,
        quotePreview: displayContent.replyPreview,
      ));
    });
    _scrollToLatest();
    try {
      final repository = ref.read(conversationRepositoryProvider);
      await _ensureGroupKeyEnvelopes(
        conversationId: conversation.id,
        recipientDeviceId: senderDeviceId,
        expectedKeyVersion: keyVersion,
      );
      final crypto = ref.read(messageCryptoServiceProvider);
      final clientMessageId = 'client_${DateTime.now().microsecondsSinceEpoch}';
      final encryptedMessage = await crypto.encryptGroupMessage(
        plaintext: plaintext,
        conversationId: conversation.id,
        senderUserId: senderUserId,
        senderDeviceId: senderDeviceId,
        keyVersion: keyVersion,
      );
      await repository.sendEncryptedMessage(
        conversationId: conversation.id,
        senderDeviceId: senderDeviceId,
        encryptedMessage: encryptedMessage,
        clientMessageId: clientMessageId,
        keyVersion: keyVersion,
      );
      _pendingOutgoing.removeWhere((item) => item.id == pendingId);
      ref.invalidate(messagesProvider(widget.conversationId));
      _scrollToLatest();
    } on AppError catch (error) {
      if (mounted) {
        setState(() {
          final index =
              _pendingOutgoing.indexWhere((item) => item.id == pendingId);
          if (index != -1) {
            _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
              failed: true,
              onRetry: () => _retryFailedGroupMessage(
                pendingId: pendingId,
                plaintext: plaintext,
                conversationId: conversation.id,
                senderUserId: senderUserId,
                senderDeviceId: senderDeviceId,
                keyVersion: keyVersion,
              ),
            );
          }
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on StateError catch (error) {
      if (mounted) {
        setState(() {
          final index =
              _pendingOutgoing.indexWhere((item) => item.id == pendingId);
          if (index != -1) {
            _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
              failed: true,
              onRetry: () => _retryFailedGroupMessage(
                pendingId: pendingId,
                plaintext: plaintext,
                conversationId: conversation.id,
                senderUserId: senderUserId,
                senderDeviceId: senderDeviceId,
                keyVersion: keyVersion,
              ),
            );
          }
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
        });
      }
    }
  }

  Future<void> _retryFailedGroupMessage({
    required String pendingId,
    required String plaintext,
    required String conversationId,
    required String senderUserId,
    required String senderDeviceId,
    required int keyVersion,
  }) async {
    setState(() {
      final index = _pendingOutgoing.indexWhere((item) => item.id == pendingId);
      if (index != -1) {
        _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
          failed: false,
          onRetry: null,
        );
      }
      _sending = true;
    });
    try {
      final repository = ref.read(conversationRepositoryProvider);
      await _ensureGroupKeyEnvelopes(
        conversationId: conversationId,
        recipientDeviceId: senderDeviceId,
        expectedKeyVersion: keyVersion,
      );
      final crypto = ref.read(messageCryptoServiceProvider);
      final clientMessageId = 'client_${DateTime.now().microsecondsSinceEpoch}';
      final encryptedMessage = await crypto.encryptGroupMessage(
        plaintext: plaintext,
        conversationId: conversationId,
        senderUserId: senderUserId,
        senderDeviceId: senderDeviceId,
        keyVersion: keyVersion,
      );
      await repository.sendEncryptedMessage(
        conversationId: conversationId,
        senderDeviceId: senderDeviceId,
        encryptedMessage: encryptedMessage,
        clientMessageId: clientMessageId,
        keyVersion: keyVersion,
      );
      if (!mounted) return;
      setState(() {
        _pendingOutgoing.removeWhere((item) => item.id == pendingId);
      });
      ref.invalidate(messagesProvider(widget.conversationId));
    } on AppError catch (error) {
      if (!mounted) return;
      setState(() {
        final index =
            _pendingOutgoing.indexWhere((item) => item.id == pendingId);
        if (index != -1) {
          _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
            failed: true,
            onRetry: () => _retryFailedGroupMessage(
              pendingId: pendingId,
              plaintext: plaintext,
              conversationId: conversationId,
              senderUserId: senderUserId,
              senderDeviceId: senderDeviceId,
              keyVersion: keyVersion,
            ),
          );
        }
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() {
        final index =
            _pendingOutgoing.indexWhere((item) => item.id == pendingId);
        if (index != -1) {
          _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
            failed: true,
            onRetry: () => _retryFailedGroupMessage(
              pendingId: pendingId,
              plaintext: plaintext,
              conversationId: conversationId,
              senderUserId: senderUserId,
              senderDeviceId: senderDeviceId,
              keyVersion: keyVersion,
            ),
          );
        }
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  Future<void> _sendTemporaryPlaceholder({
    required String senderDeviceId,
  }) async {
    final plaintext = _composeOutgoingText(_messageController.text);
    if (plaintext.isEmpty) return;
    final displayContent = QuotedMessageContent.decode(plaintext);
    final pendingId = 'pending_${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _sending = true;
      _messageController.clear();
      _replyDraft = null;
      _pendingOutgoing.add(_PendingOutgoingMessage(
        id: pendingId,
        text: displayContent.text,
        quotePreview: displayContent.replyPreview,
      ));
    });
    _scrollToLatest();
    try {
      await ref
          .read(conversationRepositoryProvider)
          .sendDevelopmentPlaceholderMessage(
            conversationId: widget.conversationId,
            senderDeviceId: senderDeviceId,
            draftText: plaintext,
            keyVersion: 0,
          );
      ref.invalidate(messagesProvider(widget.conversationId));
    } on AppError catch (error) {
      if (mounted) {
        setState(() {
          final index =
              _pendingOutgoing.indexWhere((item) => item.id == pendingId);
          if (index != -1) {
            _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
              failed: true,
            );
          }
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  Future<void> _sendAttachment({
    required AttachmentKind kind,
    required Uint8List bytes,
    required String mimeType,
    required String pendingText,
    required String senderUserId,
    required String senderDeviceId,
    required ConversationSummary? conversation,
    required bool isGroup,
    required bool isTemporary,
    DevicePublicKeys? recipientDevice,
    String? recipientUserId,
    String? fileName,
    int? width,
    int? height,
  }) async {
    if (isTemporary) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('临时群组附件加密尚未接入房间码密钥')),
      );
      return;
    }

    final pendingId = 'pending_${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _sending = true;
      _pendingOutgoing
          .add(_PendingOutgoingMessage(id: pendingId, text: pendingText));
    });
    _scrollToLatest();

    try {
      final payload =
          await ref.read(attachmentRepositoryProvider).sendAttachmentMessage(
                kind: kind,
                conversationId: widget.conversationId,
                bytes: bytes,
                mimeType: mimeType,
                fileName: fileName,
                width: width,
                height: height,
              );
      try {
        await ref
            .read(conversationCacheRepositoryProvider)
            .writeAttachmentBytes(senderUserId, payload.attachmentId, bytes);
      } catch (_) {}
      await _sendPlaintextPayload(
        plaintext: payload.encodeForMessage(),
        senderUserId: senderUserId,
        senderDeviceId: senderDeviceId,
        conversation: conversation,
        isGroup: isGroup,
        recipientDevice: recipientDevice,
        recipientUserId: recipientUserId,
      );
      _pendingOutgoing.removeWhere((item) => item.id == pendingId);
      ref.invalidate(messagesProvider(widget.conversationId));
      _scrollToLatest();
    } on AppError catch (error) {
      if (mounted) {
        setState(() {
          final index =
              _pendingOutgoing.indexWhere((item) => item.id == pendingId);
          if (index != -1) {
            _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
              failed: true,
            );
          }
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on StateError catch (error) {
      if (mounted) {
        setState(() {
          final index =
              _pendingOutgoing.indexWhere((item) => item.id == pendingId);
          if (index != -1) {
            _pendingOutgoing[index] = _pendingOutgoing[index].copyWith(
              failed: true,
            );
          }
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
        });
      }
    }
  }

  Future<void> _sendPlaintextPayload({
    required String plaintext,
    required String senderUserId,
    required String senderDeviceId,
    required ConversationSummary? conversation,
    required bool isGroup,
    DevicePublicKeys? recipientDevice,
    String? recipientUserId,
  }) async {
    if (isGroup) {
      final group = conversation;
      final keyVersion = group?.currentKeyVersion;
      if (group == null || keyVersion == null || keyVersion <= 0) {
        throw StateError('群组密钥不可用，无法发送附件消息');
      }
      final repository = ref.read(conversationRepositoryProvider);
      await _ensureGroupKeyEnvelopes(
        conversationId: group.id,
        recipientDeviceId: senderDeviceId,
        expectedKeyVersion: keyVersion,
      );
      final crypto = ref.read(messageCryptoServiceProvider);
      final encryptedMessage = await crypto.encryptGroupMessage(
        plaintext: plaintext,
        conversationId: group.id,
        senderUserId: senderUserId,
        senderDeviceId: senderDeviceId,
        keyVersion: keyVersion,
      );
      await repository.sendEncryptedMessage(
        conversationId: group.id,
        senderDeviceId: senderDeviceId,
        encryptedMessage: encryptedMessage,
        keyVersion: keyVersion,
      );
      return;
    }

    final device = recipientDevice;
    final peerUserId = recipientUserId;
    if (device == null || peerUserId == null) {
      throw StateError('缺少对方设备密钥，无法发送附件消息');
    }
    final clientMessageId = 'client_${DateTime.now().microsecondsSinceEpoch}';
    final encryptedMessage =
        await ref.read(messageCryptoServiceProvider).encryptMessage(
              plaintext: plaintext,
              conversationId: widget.conversationId,
              clientMessageId: clientMessageId,
              senderUserId: senderUserId,
              recipientUserId: peerUserId,
              recipientDevice: device,
            );
    await ref.read(conversationRepositoryProvider).sendEncryptedMessage(
          conversationId: widget.conversationId,
          senderDeviceId: senderDeviceId,
          encryptedMessage: encryptedMessage,
          clientMessageId: clientMessageId,
        );
  }

  // ignore: unused_element
  Future<void> _showAttachmentSheet({
    required String senderUserId,
    required String senderDeviceId,
    required ConversationSummary? conversation,
    required bool isGroup,
    required bool isTemporary,
    DevicePublicKeys? recipientDevice,
    String? recipientUserId,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('发送图片'),
              onTap: () {
                Navigator.of(context).pop();
                unawaited(_pickAndSendImage(
                  senderUserId: senderUserId,
                  senderDeviceId: senderDeviceId,
                  conversation: conversation,
                  isGroup: isGroup,
                  isTemporary: isTemporary,
                  recipientDevice: recipientDevice,
                  recipientUserId: recipientUserId,
                ));
              },
            ),
            ListTile(
              leading: const Icon(Icons.videocam_outlined),
              title: const Text('发送视频'),
              onTap: () {
                Navigator.of(context).pop();
                unawaited(_pickAndSendVideo(
                  senderUserId: senderUserId,
                  senderDeviceId: senderDeviceId,
                  conversation: conversation,
                  isGroup: isGroup,
                  isTemporary: isTemporary,
                  recipientDevice: recipientDevice,
                  recipientUserId: recipientUserId,
                ));
              },
            ),
            ListTile(
              leading: const Icon(Icons.attach_file),
              title: const Text('发送文件'),
              onTap: () {
                Navigator.of(context).pop();
                unawaited(_pickAndSendFile(
                  senderUserId: senderUserId,
                  senderDeviceId: senderDeviceId,
                  conversation: conversation,
                  isGroup: isGroup,
                  isTemporary: isTemporary,
                  recipientDevice: recipientDevice,
                  recipientUserId: recipientUserId,
                ));
              },
            ),
            ListTile(
              leading: const Icon(Icons.emoji_emotions_outlined),
              title: const Text('发送表情包'),
              onTap: () {
                Navigator.of(context).pop();
                unawaited(_showStickerSheet(
                  senderUserId: senderUserId,
                  senderDeviceId: senderDeviceId,
                  conversation: conversation,
                  isGroup: isGroup,
                  isTemporary: isTemporary,
                  recipientDevice: recipientDevice,
                  recipientUserId: recipientUserId,
                ));
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _toggleInlineAttachmentPanel() {
    final keyboardVisible = MediaQuery.of(context).viewInsets.bottom > 0;
    if (keyboardVisible) {
      FocusScope.of(context).unfocus();
      Future.delayed(const Duration(milliseconds: 160), () {
        if (!mounted) return;
        setState(() => _showAttachmentPanel = true);
      });
      return;
    }
    setState(() => _showAttachmentPanel = !_showAttachmentPanel);
  }

  Future<void> _saveCapturedMediaIfNeeded({
    required String senderUserId,
    required XFile picked,
    required bool isVideo,
  }) async {
    if (PlatformInfo.isWeb) return;
    final shouldSync = await ref
        .read(conversationLocalSettingsProvider)
        .syncCapturedMediaToGallery(senderUserId);
    if (!shouldSync) return;
    try {
      if (isVideo) {
        await Gal.putVideo(picked.path, album: 'NikuChat');
      } else {
        final bytes = await picked.readAsBytes();
        await Gal.putImageBytes(bytes, album: 'NikuChat', name: picked.name);
      }
    } catch (_) {}
  }

  Future<void> _pickAndSendImage({
    required String senderUserId,
    required String senderDeviceId,
    required ConversationSummary? conversation,
    required bool isGroup,
    required bool isTemporary,
    DevicePublicKeys? recipientDevice,
    String? recipientUserId,
  }) async {
    final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final size = await _decodeImageSize(bytes);
    final confirmed = await _confirmAttachmentSend(
      title: '发送图片',
      name: picked.name,
      byteSize: bytes.length,
    );
    if (!confirmed) return;
    await _sendAttachment(
      kind: AttachmentKind.image,
      bytes: bytes,
      mimeType: _mimeFromName(picked.name, fallback: 'image/jpeg'),
      fileName: picked.name,
      width: size?.width,
      height: size?.height,
      pendingText: '图片发送中...',
      senderUserId: senderUserId,
      senderDeviceId: senderDeviceId,
      conversation: conversation,
      isGroup: isGroup,
      isTemporary: isTemporary,
      recipientDevice: recipientDevice,
      recipientUserId: recipientUserId,
    );
  }

  Future<void> _pickAndSendFile({
    required String senderUserId,
    required String senderDeviceId,
    required ConversationSummary? conversation,
    required bool isGroup,
    required bool isTemporary,
    DevicePublicKeys? recipientDevice,
    String? recipientUserId,
  }) async {
    final picked = await FilePicker.platform.pickFiles(withData: true);
    final file = picked?.files.single;
    final bytes = file?.bytes;
    if (file == null || bytes == null) return;
    final confirmed = await _confirmAttachmentSend(
      title: '发送文件',
      name: file.name,
      byteSize: bytes.length,
    );
    if (!confirmed) return;
    await _sendAttachment(
      kind: AttachmentKind.file,
      bytes: bytes,
      mimeType: _mimeFromName(file.name, fallback: 'application/octet-stream'),
      fileName: file.name,
      pendingText: '文件发送中...',
      senderUserId: senderUserId,
      senderDeviceId: senderDeviceId,
      conversation: conversation,
      isGroup: isGroup,
      isTemporary: isTemporary,
      recipientDevice: recipientDevice,
      recipientUserId: recipientUserId,
    );
  }

  Future<void> _pickAndSendVideo({
    required String senderUserId,
    required String senderDeviceId,
    required ConversationSummary? conversation,
    required bool isGroup,
    required bool isTemporary,
    DevicePublicKeys? recipientDevice,
    String? recipientUserId,
  }) async {
    final picked = await _imagePicker.pickVideo(source: ImageSource.gallery);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final confirmed = await _confirmAttachmentSend(
      title: '发送视频',
      name: picked.name,
      byteSize: bytes.length,
    );
    if (!confirmed) return;
    await _sendAttachment(
      kind: AttachmentKind.video,
      bytes: bytes,
      mimeType: _mimeFromName(picked.name, fallback: 'video/mp4'),
      fileName: picked.name,
      pendingText: '视频发送中...',
      senderUserId: senderUserId,
      senderDeviceId: senderDeviceId,
      conversation: conversation,
      isGroup: isGroup,
      isTemporary: isTemporary,
      recipientDevice: recipientDevice,
      recipientUserId: recipientUserId,
    );
  }

  Future<void> _captureAndSendImage({
    required String senderUserId,
    required String senderDeviceId,
    required ConversationSummary? conversation,
    required bool isGroup,
    required bool isTemporary,
    DevicePublicKeys? recipientDevice,
    String? recipientUserId,
  }) async {
    final picked = await _imagePicker.pickImage(source: ImageSource.camera);
    if (picked == null) return;
    await _saveCapturedMediaIfNeeded(
      senderUserId: senderUserId,
      picked: picked,
      isVideo: false,
    );
    final bytes = await picked.readAsBytes();
    final size = await _decodeImageSize(bytes);
    final confirmed = await _confirmAttachmentSend(
      title: '发送照片',
      name: picked.name,
      byteSize: bytes.length,
    );
    if (!confirmed) return;
    await _sendAttachment(
      kind: AttachmentKind.image,
      bytes: bytes,
      mimeType: _mimeFromName(picked.name, fallback: 'image/jpeg'),
      fileName: picked.name,
      width: size?.width,
      height: size?.height,
      pendingText: '照片发送中...',
      senderUserId: senderUserId,
      senderDeviceId: senderDeviceId,
      conversation: conversation,
      isGroup: isGroup,
      isTemporary: isTemporary,
      recipientDevice: recipientDevice,
      recipientUserId: recipientUserId,
    );
  }

  Future<void> _captureAndSendVideo({
    required String senderUserId,
    required String senderDeviceId,
    required ConversationSummary? conversation,
    required bool isGroup,
    required bool isTemporary,
    DevicePublicKeys? recipientDevice,
    String? recipientUserId,
  }) async {
    XFile? picked;
    try {
      picked = await _imagePicker.pickVideo(
        source: ImageSource.camera,
        maxDuration: const Duration(minutes: 3),
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      final denied = error.code.toLowerCase().contains('denied') ||
          error.code.toLowerCase().contains('permission');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            denied ? '请允许相机和麦克风权限后再拍摄视频' : '无法打开相机拍摄视频',
          ),
        ),
      );
      return;
    } on MissingPluginException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前设备暂不支持拍摄视频')),
      );
      return;
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('拍摄视频失败，请稍后重试')),
      );
      return;
    }
    if (picked == null) return;
    await _saveCapturedMediaIfNeeded(
      senderUserId: senderUserId,
      picked: picked,
      isVideo: true,
    );
    final bytes = await picked.readAsBytes();
    final confirmed = await _confirmAttachmentSend(
      title: '发送视频',
      name: picked.name,
      byteSize: bytes.length,
    );
    if (!confirmed) return;
    await _sendAttachment(
      kind: AttachmentKind.video,
      bytes: bytes,
      mimeType: _mimeFromName(picked.name, fallback: 'video/mp4'),
      fileName: picked.name,
      pendingText: '视频发送中...',
      senderUserId: senderUserId,
      senderDeviceId: senderDeviceId,
      conversation: conversation,
      isGroup: isGroup,
      isTemporary: isTemporary,
      recipientDevice: recipientDevice,
      recipientUserId: recipientUserId,
    );
  }

  Future<bool> _confirmAttachmentSend({
    required String title,
    required String name,
    required int byteSize,
  }) async {
    if (byteSize > 100 * 1024 * 1024) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('附件超过 100 MB，当前无法发送')),
      );
      return false;
    }
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text('$name\n${_formatBytes(byteSize)}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('发送'),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _showStickerSheet({
    required String senderUserId,
    required String senderDeviceId,
    required ConversationSummary? conversation,
    required bool isGroup,
    required bool isTemporary,
    DevicePublicKeys? recipientDevice,
    String? recipientUserId,
  }) async {
    final repo = ref.read(stickerRepositoryProvider);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: 420,
          child: StatefulBuilder(
            builder: (context, setModalState) =>
                FutureBuilder<List<Map<String, dynamic>>>(
              future: repo.listStickers(),
              builder: (context, snapshot) {
                final stickers = snapshot.data ?? [];
                return Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.add_photo_alternate_outlined),
                      title: const Text('导入本地表情包图片'),
                      subtitle: const Text('导入后可在会话中复用；长按可删除'),
                      onTap: () async {
                        final picked = await FilePicker.platform.pickFiles(
                          type: FileType.image,
                          withData: true,
                        );
                        final file = picked?.files.single;
                        final bytes = file?.bytes;
                        if (file == null || bytes == null) return;
                        await repo.importSticker(bytes, file.name);
                        setModalState(() {});
                      },
                    ),
                    Expanded(
                      child: stickers.isEmpty
                          ? const Center(child: Text('暂无已导入的表情包'))
                          : GridView.builder(
                              padding: const EdgeInsets.all(12),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                                childAspectRatio: 1,
                              ),
                              itemCount: stickers.length,
                              itemBuilder: (context, index) {
                                final s = stickers[index];
                                final path = s['path'] as String;
                                final name = s['name'] as String;
                                return Stack(
                                  children: [
                                    Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        onTap: () {
                                          Navigator.of(context).pop();
                                          unawaited(() async {
                                            final bytes = await repo
                                                .readStickerBytes(name);
                                            if (bytes == null) return;
                                            final size =
                                                await _decodeImageSize(bytes);
                                            await _sendAttachment(
                                              kind: AttachmentKind.sticker,
                                              bytes: bytes,
                                              mimeType: _mimeFromName(name,
                                                  fallback: 'image/png'),
                                              fileName: name,
                                              width: size?.width,
                                              height: size?.height,
                                              pendingText: '表情包发送中...',
                                              senderUserId: senderUserId,
                                              senderDeviceId: senderDeviceId,
                                              conversation: conversation,
                                              isGroup: isGroup,
                                              isTemporary: isTemporary,
                                              recipientDevice: recipientDevice,
                                              recipientUserId: recipientUserId,
                                            );
                                          }());
                                        },
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          child: Image.file(
                                            File(path),
                                            fit: BoxFit.cover,
                                            width: double.infinity,
                                            height: double.infinity,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      top: 2,
                                      right: 2,
                                      child: GestureDetector(
                                        onTap: () async {
                                          final scaffoldMessenger =
                                              ScaffoldMessenger.of(context);
                                          final sure = await showDialog<bool>(
                                            context: context,
                                            builder: (context) => AlertDialog(
                                              title: const Text('删除表情包'),
                                              content: Text('确定删除 "$name" 吗？'),
                                              actions: [
                                                TextButton(
                                                  onPressed: () =>
                                                      Navigator.of(context)
                                                          .pop(false),
                                                  child: const Text('取消'),
                                                ),
                                                FilledButton(
                                                  onPressed: () =>
                                                      Navigator.of(context)
                                                          .pop(true),
                                                  child: const Text('删除'),
                                                ),
                                              ],
                                            ),
                                          );
                                          if (sure == true) {
                                            await repo.deleteSticker(name);
                                            setModalState(() {});
                                            scaffoldMessenger.showSnackBar(
                                              const SnackBar(
                                                  content: Text('已删除表情包')),
                                            );
                                          }
                                        },
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: Color.fromRGBO(0, 0, 0, 0.4),
                                            borderRadius:
                                                BorderRadius.circular(20),
                                          ),
                                          padding: const EdgeInsets.all(4),
                                          child: const Icon(
                                            Icons.delete_outline,
                                            size: 16,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 8),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<({int width, int height})?> _decodeImageSize(Uint8List bytes) async {
    try {
      final image = await decodeImageFromList(bytes);
      final result = (width: image.width, height: image.height);
      image.dispose();
      return result;
    } catch (_) {
      return null;
    }
  }

  String _mimeFromName(String name, {required String fallback}) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    if (lower.endsWith('.webm')) return 'video/webm';
    return fallback;
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  DevicePublicKeys? _recipientDevice(
    List<ConversationMemberKeys> members,
    String currentUserId,
  ) {
    for (final member in members) {
      if (member.userId != currentUserId && member.devices.isNotEmpty) {
        return member.devices.first;
      }
    }
    return null;
  }

  String? _recipientUserId(
    List<ConversationMemberKeys> members,
    String currentUserId,
  ) {
    for (final member in members) {
      if (member.userId != currentUserId && member.devices.isNotEmpty) {
        return member.userId;
      }
    }
    return null;
  }

  List<ConversationMemberKeys> _mergeMemberProfilesAndKeys(
    List<ConversationMemberKeys> keyedMembers,
    List<ConversationMemberKeys> profileMembers,
  ) {
    final byUserId = <String, ConversationMemberKeys>{};
    for (final member in profileMembers) {
      byUserId[member.userId] = member;
    }
    for (final member in keyedMembers) {
      final profile = byUserId[member.userId];
      byUserId[member.userId] = ConversationMemberKeys(
        userId: member.userId,
        email: member.email.isNotEmpty ? member.email : (profile?.email ?? ''),
        displayName: member.displayName.isNotEmpty
            ? member.displayName
            : (profile?.displayName ?? ''),
        contactCode: member.contactCode ?? profile?.contactCode,
        isGuest: member.isGuest || (profile?.isGuest ?? false),
        devices: member.devices,
        role: member.role ?? profile?.role,
        tempAlias: member.tempAlias ?? profile?.tempAlias,
        joinedAt: member.joinedAt ?? profile?.joinedAt,
        removedAt: member.removedAt ?? profile?.removedAt,
        retainHistory:
            member.retainHistory || (profile?.retainHistory ?? false),
      );
    }
    return byUserId.values.toList(growable: false);
  }

  Future<void> _editRemark({
    required String userId,
    required String currentRemark,
    String? peerUserId,
  }) async {
    final controller = TextEditingController(text: currentRemark);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('聊天备注'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: '备注'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null) return;
    await ref
        .read(conversationLocalSettingsProvider)
        .writeRemark(userId, widget.conversationId, next);
    if (peerUserId != null) {
      final contact = await ref
          .read(contactRepositoryProvider)
          .findById(userId, peerUserId);
      if (contact != null) {
        await ref
            .read(contactRepositoryProvider)
            .updateRemark(userId, peerUserId, next);
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('备注已保存在本机')),
      );
    }
  }

  Future<void> _refreshGroupKeys({
    required ConversationSummary conversation,
    required String senderDeviceId,
    bool silent = false,
    bool force = false,
  }) async {
    try {
      await _ensureGroupKeyEnvelopes(
        conversationId: conversation.id,
        recipientDeviceId: senderDeviceId,
        expectedKeyVersion: conversation.currentKeyVersion,
        force: force,
      );
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Group key envelopes refreshed.')),
        );
      }
      ref.invalidate(messagesProvider(widget.conversationId));
    } on AppError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<List<GroupKeyEnvelopeRequest>> _buildGroupKeyEnvelopes({
    required ConversationSummary conversation,
    required String currentUserId,
    required Set<String> excludedUserIds,
  }) async {
    final repository = ref.read(conversationRepositoryProvider);
    final keyedMembers = await repository.listMemberKeys(
      conversation.id,
      verifySignatures: false,
    );
    final memberProfiles = await repository.listConversationMembers(
      conversation.id,
    );
    final keyedByUserId = {
      for (final member in keyedMembers) member.userId: member,
    };
    final activeProfiles = memberProfiles
        .where((member) =>
            member.removedAt == null &&
            !excludedUserIds.contains(member.userId))
        .toList(growable: false);
    final missingKeys = activeProfiles.where((profile) {
      final keyed = keyedByUserId[profile.userId];
      return keyed == null ||
          keyed.devices.where((device) => device.isActive).isEmpty;
    }).toList(growable: false);
    if (missingKeys.isNotEmpty) {
      final names = missingKeys
          .map((member) =>
              member.displayName.isEmpty ? member.userId : member.displayName)
          .join('、');
      throw StateError('以下成员暂无可验证设备密钥，无法更新群密钥：$names');
    }
    final activeMembers = activeProfiles.map((profile) {
      final keyed = keyedByUserId[profile.userId]!;
      return ConversationMemberKeys(
        userId: profile.userId,
        email: profile.email.isNotEmpty ? profile.email : keyed.email,
        displayName: profile.displayName.isNotEmpty
            ? profile.displayName
            : keyed.displayName,
        contactCode: profile.contactCode ?? keyed.contactCode,
        isGuest: profile.isGuest || keyed.isGuest,
        devices: keyed.devices
            .where((device) => device.isActive)
            .toList(growable: false),
        role: profile.role ?? keyed.role,
        tempAlias: profile.tempAlias ?? keyed.tempAlias,
        joinedAt: profile.joinedAt ?? keyed.joinedAt,
        removedAt: profile.removedAt ?? keyed.removedAt,
        retainHistory: profile.retainHistory || keyed.retainHistory,
      );
    }).toList(growable: false);
    final nextKeyVersion = (conversation.currentKeyVersion ?? 0) + 1;
    final crypto = ref.read(messageCryptoServiceProvider);
    return crypto.createGroupKeyEnvelopes(
      conversationId: conversation.id,
      keyVersion: nextKeyVersion,
      senderUserId: currentUserId,
      members: activeMembers,
    );
  }

  void _showGroupOperationError(AppError error) {
    if (!mounted) return;
    final message = switch (error.code) {
      'INVALID_KEY_ENVELOPES' => '群成员设备密钥不完整或不可验证。请让相关成员先重新上传设备密钥，再重试。',
      'STALE_KEY_VERSION' => '群密钥版本已变化，请刷新聊天后再重试。',
      'VALIDATION_ERROR' => '请求内容不完整，请刷新聊天后再重试。',
      _ => error.message,
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _rotateGroupKey({
    required ConversationSummary conversation,
    required String currentUserId,
    required String senderDeviceId,
    String reason = 'security_rotation',
  }) async {
    try {
      final envelopes = await _buildGroupKeyEnvelopes(
        conversation: conversation,
        currentUserId: currentUserId,
        excludedUserIds: const {},
      );
      await ref.read(conversationRepositoryProvider).createGroupKeyVersion(
            conversationId: conversation.id,
            keyVersion: (conversation.currentKeyVersion ?? 0) + 1,
            senderDeviceId: senderDeviceId,
            reason: reason,
            keyEnvelopes: envelopes,
          );
      ref.invalidate(conversationDetailProvider(widget.conversationId));
      ref.invalidate(conversationEventsProvider(widget.conversationId));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('群组密钥已轮换')),
        );
      }
    } on AppError catch (error) {
      _showGroupOperationError(error);
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _leaveOrRemoveMember({
    required ConversationSummary conversation,
    required String currentUserId,
    required String memberUserId,
  }) async {
    final isSelfRemoval = memberUserId == currentUserId;
    var keepHistory = false;

    if (isSelfRemoval && mounted) {
      bool allowRetain = false;
      try {
        allowRetain = await ref
            .read(conversationRepositoryProvider)
            .getAllowRetainHistoryOnLeave(conversation.id);
      } catch (_) {}
      if (!mounted) return;

      final result = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('退出群聊'),
          content: Text(allowRetain
              ? '是否保留本机聊天记录？保留后可继续查看历史消息，但无法收发新消息。'
              : '退出群聊后将无法查看历史消息。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop('leave'),
              child: const Text('退出'),
            ),
            if (allowRetain)
              FilledButton(
                onPressed: () => Navigator.of(context).pop('leave_retain'),
                child: const Text('退出并保留记录'),
              ),
          ],
        ),
      );
      if (result == null || !mounted) return;
      keepHistory = result == 'leave_retain';
    }

    try {
      final envelopes = await _buildGroupKeyEnvelopes(
        conversation: conversation,
        currentUserId: currentUserId,
        excludedUserIds: {memberUserId},
      );
      await ref.read(conversationRepositoryProvider).removeGroupMember(
            conversationId: conversation.id,
            memberUserId: memberUserId,
            keyVersion: (conversation.currentKeyVersion ?? 0) + 1,
            keyEnvelopes: envelopes,
            keepHistory: keepHistory,
          );
      if (isSelfRemoval && mounted) {
        if (keepHistory) {
          setState(() => _isRetainedMember = true);
          ref.invalidate(messagesProvider(widget.conversationId));
          ref.invalidate(conversationDetailProvider(widget.conversationId));
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('已退出群聊，聊天记录已保留')),
          );
        } else {
          context.go('/chats');
        }
        return;
      }
      ref.invalidate(memberKeysProvider(widget.conversationId));
      ref.invalidate(memberDeviceDisplayProvider(widget.conversationId));
      ref.invalidate(conversationMembersProvider(widget.conversationId));
      ref.invalidate(conversationDetailProvider(widget.conversationId));
    } on AppError catch (error) {
      _showGroupOperationError(error);
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _transferOwner({
    required ConversationSummary conversation,
    required String currentUserId,
    required String newOwnerUserId,
  }) async {
    try {
      final envelopes = await _buildGroupKeyEnvelopes(
        conversation: conversation,
        currentUserId: currentUserId,
        excludedUserIds: const {},
      );
      await ref.read(conversationRepositoryProvider).transferGroupOwner(
            conversationId: conversation.id,
            newOwnerUserId: newOwnerUserId,
            keyVersion: (conversation.currentKeyVersion ?? 0) + 1,
            keyEnvelopes: envelopes,
          );
      ref.invalidate(conversationMembersProvider(widget.conversationId));
      ref.invalidate(conversationEventsProvider(widget.conversationId));
    } on AppError catch (error) {
      _showGroupOperationError(error);
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _dissolveGroup(ConversationSummary conversation) async {
    final currentUserId = ref.read(sessionControllerProvider).user?.id;
    if (currentUserId == null) return;
    final members = await ref
        .read(conversationRepositoryProvider)
        .listMemberKeys(conversation.id);
    final isOwner =
        members.any((m) => m.userId == currentUserId && m.role == 'owner') ||
            conversation.createdByUserId == currentUserId;
    if (!isOwner) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('仅群主可以解散群聊')),
        );
      }
      return;
    }
    try {
      await ref
          .read(conversationRepositoryProvider)
          .dissolveConversation(conversation.id);
      if (mounted) context.go('/chats');
    } on AppError catch (error) {
      _showGroupOperationError(error);
    }
  }

  Future<void> _deleteServerConversation(
    ConversationSummary conversation,
    String currentUserId,
  ) async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('删除服务器聊天记录'),
            content: const Text('将删除服务端保存的加密聊天记录，并同步为该聊天已删除。此操作不能恢复。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('删除'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    try {
      await ref
          .read(conversationRepositoryProvider)
          .dissolveConversation(conversation.id);
      await ref
          .read(conversationCacheRepositoryProvider)
          .hideConversation(currentUserId, conversation.id);
      if (mounted) context.go('/chats');
    } on AppError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _deleteLocalChat(String currentUserId) async {
    await ref
        .read(conversationCacheRepositoryProvider)
        .hideConversation(currentUserId, widget.conversationId);
    if (mounted) {
      context.go('/chats');
    }
  }

  Future<void> _showAddMemberSheet() async {
    final result = await showModalBottomSheet<UserSearchResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => const _AddGroupMemberSheet(),
    );
    if (result == null || !mounted) return;
    await _addGroupMember(
      user: result,
    );
  }

  Future<void> _addGroupMember({
    required UserSearchResult user,
  }) async {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '暂时不能直接添加 ${user.displayName}。后续会改为发送群聊邀请，受邀人同意后再进入群组。',
          ),
        ),
      );
    }
  }

  Future<void> _setPinned(String currentUserId, bool pinned) async {
    await ref
        .read(conversationLocalSettingsProvider)
        .setPinned(currentUserId, widget.conversationId, pinned);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(pinned ? '已置顶聊天' : '已取消置顶')),
      );
    }
  }

  Future<void> _editGroupTitle(ConversationSummary conversation) async {
    final currentUserId = ref.read(sessionControllerProvider).user?.id;
    if (currentUserId == null) return;
    final members = await ref
        .read(conversationRepositoryProvider)
        .listMemberKeys(conversation.id);
    final isOwner =
        members.any((m) => m.userId == currentUserId && m.role == 'owner') ||
            conversation.createdByUserId == currentUserId;
    if (!isOwner) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('仅群主可以修改群名称')),
        );
      }
      return;
    }
    final controller = TextEditingController(text: conversation.title ?? '');
    if (!mounted) {
      controller.dispose();
      return;
    }
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改群名称'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: '群名称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null || next.isEmpty) return;
    try {
      await ref.read(conversationRepositoryProvider).updateConversationTitle(
            conversationId: conversation.id,
            title: next,
          );
      ref.invalidate(conversationDetailProvider(widget.conversationId));
    } on AppError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _showConversationSettings(
    ConversationSummary? conversation,
    List<ConversationMemberKeys> members,
    List<ConversationMemberKeys> memberProfiles,
    List<ConversationEvent> events,
    String? currentUserId,
    String? senderDeviceId,
    bool pinned,
  ) async {
    if (currentUserId == null) return;
    final settings = ref.read(conversationLocalSettingsProvider);
    final remark =
        await settings.readRemark(currentUserId, widget.conversationId) ?? '';
    var secureScreen = false;
    var screenshotDisablePending = false;
    String? screenshotDisableRequestedByUserId;
    if (conversation != null) {
      final settingsPayload = await ref
          .read(conversationRepositoryProvider)
          .getConversationSettings(conversation.id);
      secureScreen = settingsPayload['screenshotProtectionEnabled'] == true;
      screenshotDisablePending =
          settingsPayload['screenshotDisablePending'] == true;
      screenshotDisableRequestedByUserId =
          settingsPayload['screenshotDisableRequestedByUserId']?.toString();
    }
    if (!mounted) return;
    ConversationMemberKeys? peer;
    for (final member in members) {
      if (member.userId != currentUserId) {
        peer = member;
        break;
      }
    }
    final isGroup = conversation?.kind == 'group';
    final isOwner = isGroup &&
        (members.any((m) => m.userId == currentUserId && m.role == 'owner') ||
            conversation?.createdByUserId == currentUserId);
    var allowRetainHistory = false;
    if (isGroup && conversation != null) {
      try {
        allowRetainHistory = await ref
            .read(conversationRepositoryProvider)
            .getAllowRetainHistoryOnLeave(conversation.id);
      } catch (_) {}
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? Colors.black
          : const Color(0xFFF2F2F7),
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height *
                  _chatSettingsSheetMaxHeightFactor,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: ListView(
                shrinkWrap: true,
                children: [
                  Text('聊天设置', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    '本机设置与会话安全选项',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  if (isGroup && conversation != null) ...[
                    Card(
                      elevation: 0,
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.groups_outlined),
                        ),
                        title: Text(conversation.title ?? '群聊'),
                        subtitle: Text(
                          '${members.length} 名成员 · 密钥版本 v${conversation.currentKeyVersion ?? '-'}',
                        ),
                        trailing: senderDeviceId == null
                            ? null
                            : IconButton.filledTonal(
                                tooltip: '刷新群密钥',
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  unawaited(_refreshGroupKeys(
                                    conversation: conversation,
                                    senderDeviceId: senderDeviceId,
                                  ));
                                },
                                icon: const Icon(Icons.key_outlined),
                              ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '消息使用当前群密钥版本；历史消息仍与发送时的密钥版本绑定。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ActionChip(
                          avatar: Icon(
                            pinned ? Icons.push_pin : Icons.push_pin_outlined,
                          ),
                          label: Text(pinned ? '取消置顶' : '置顶聊天'),
                          onPressed: () {
                            Navigator.of(context).pop();
                            unawaited(_setPinned(currentUserId, !pinned));
                          },
                        ),
                        if (senderDeviceId != null)
                          ActionChip(
                            avatar:
                                const Icon(Icons.enhanced_encryption_outlined),
                            label: const Text('手动轮换密钥'),
                            onPressed: () {
                              Navigator.of(context).pop();
                              unawaited(_rotateGroupKey(
                                conversation: conversation,
                                currentUserId: currentUserId,
                                senderDeviceId: senderDeviceId,
                              ));
                            },
                          ),
                        if (isOwner)
                          ActionChip(
                            avatar: const Icon(Icons.edit_outlined),
                            label: const Text('修改群名称'),
                            onPressed: () {
                              Navigator.of(context).pop();
                              unawaited(_editGroupTitle(conversation));
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  ListTile(
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: const Text('删除本地聊天记录'),
                    subtitle: const Text('只删除本机缓存，不删除服务端会话'),
                    onTap: () {
                      Navigator.of(context).pop();
                      unawaited(_deleteLocalChat(currentUserId));
                    },
                  ),
                  if (conversation != null)
                    ListTile(
                      leading: const Icon(Icons.cloud_off_outlined),
                      title: const Text('删除服务器加密聊天记录'),
                      subtitle: const Text('一对一聊天成员或群主可删除服务端会话'),
                      onTap: () {
                        Navigator.of(context).pop();
                        unawaited(
                          _deleteServerConversation(
                              conversation, currentUserId),
                        );
                      },
                    ),
                  if (!isGroup)
                    ListTile(
                      leading: Icon(
                        pinned ? Icons.push_pin : Icons.push_pin_outlined,
                      ),
                      title: Text(pinned ? '取消置顶' : '置顶聊天'),
                      onTap: () {
                        Navigator.of(context).pop();
                        unawaited(_setPinned(currentUserId, !pinned));
                      },
                    ),
                  if (conversation?.kind == 'direct' &&
                      screenshotDisablePending &&
                      screenshotDisableRequestedByUserId != null &&
                      screenshotDisableRequestedByUserId != currentUserId)
                    ListTile(
                      leading: const Icon(Icons.mark_email_unread_outlined),
                      title: const Text('对方申请关闭截图保护'),
                      subtitle: const Text('请手动选择同意或拒绝'),
                      trailing: Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: () {
                              unawaited(() async {
                                await ref
                                    .read(conversationRepositoryProvider)
                                    .rejectDisableScreenshotProtection(
                                        conversation!.id);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('已拒绝')));
                                }
                                _lastSecureScreenPreference = null;
                                ref.invalidate(conversationEventsProvider(
                                    widget.conversationId));
                                await _syncPrivacyControls(currentUserId);
                              }());
                            },
                            child: const Text('拒绝'),
                          ),
                          FilledButton(
                            onPressed: () {
                              unawaited(() async {
                                await ref
                                    .read(conversationRepositoryProvider)
                                    .setScreenshotProtectionEnabled(
                                      conversation!.id,
                                      false,
                                      approveDisable: true,
                                    );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('已同意关闭')));
                                }
                                _lastSecureScreenPreference = null;
                                ref.invalidate(conversationEventsProvider(
                                    widget.conversationId));
                                ref.invalidate(conversationDetailProvider(
                                    widget.conversationId));
                                await _syncPrivacyControls(currentUserId);
                              }());
                            },
                            child: const Text('同意关闭'),
                          ),
                        ],
                      ),
                    ),
                  if (conversation?.kind == 'direct' &&
                      screenshotDisablePending &&
                      screenshotDisableRequestedByUserId == currentUserId)
                    const ListTile(
                      leading: Icon(Icons.hourglass_top_outlined),
                      title: Text('已发送关闭截图保护请求'),
                      subtitle: Text('需要对方同意后才会关闭截图/录屏保护'),
                    ),
                  SwitchListTile(
                    secondary: const Icon(Icons.no_photography_outlined),
                    title: const Text('禁止截图和录屏预览'),
                    subtitle: Text(
                      !isGroup || isOwner
                          ? 'Android 会阻止系统截图；其他平台会尽量保护后台预览'
                          : '仅群主可以开启群聊截图保护',
                    ),
                    value: secureScreen,
                    onChanged: (!isGroup || isOwner)
                        ? (value) {
                            unawaited(() async {
                              final repository =
                                  ref.read(conversationRepositoryProvider);
                              try {
                                if (!value &&
                                    conversation?.kind == 'direct' &&
                                    secureScreen) {
                                  final sendRequest = await showDialog<bool>(
                                    context: context,
                                    builder: (context) => AlertDialog(
                                      title: const Text('关闭需要对方同意'),
                                      content: const Text(
                                        '一对一聊天关闭截图/录屏保护时，必须由对方手动同意。iOS 不能绝对阻止截图，关闭后风险会更高。',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.of(context).pop(false),
                                          child: const Text('取消'),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.of(context).pop(true),
                                          child: const Text('发送请求'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (sendRequest != true) return;
                                  final result = await repository
                                      .setScreenshotProtectionEnabled(
                                    conversation?.id ?? widget.conversationId,
                                    false,
                                  );
                                  if (context.mounted &&
                                      result ==
                                          ScreenshotProtectionUpdateResult
                                              .disableRequestPending) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('已发送关闭截图保护请求'),
                                      ),
                                    );
                                  }
                                } else {
                                  final result = await repository
                                      .setScreenshotProtectionEnabled(
                                    conversation?.id ?? widget.conversationId,
                                    value,
                                  );
                                  if (result ==
                                      ScreenshotProtectionUpdateResult
                                          .updated) {
                                    setSheetState(() => secureScreen = value);
                                  }
                                }
                              } on AppError catch (error) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(error.message)),
                                  );
                                }
                              }
                              _lastSecureScreenPreference = null;
                              ref.invalidate(conversationEventsProvider(
                                  widget.conversationId));
                              ref.invalidate(conversationDetailProvider(
                                  widget.conversationId));
                              await _syncPrivacyControls(currentUserId);
                            }());
                          }
                        : null,
                  ),
                  if (isGroup && isOwner)
                    SwitchListTile(
                      secondary: const Icon(Icons.history_toggle_off_outlined),
                      title: const Text('允许退群成员保留聊天记录'),
                      subtitle: const Text('开启后，成员退出时可选择保留聊天历史'),
                      value: allowRetainHistory,
                      onChanged: (value) {
                        setSheetState(() => allowRetainHistory = value);
                        unawaited(ref
                            .read(conversationRepositoryProvider)
                            .setAllowRetainHistoryOnLeave(
                              conversation!.id,
                              value,
                            ));
                      },
                    ),
                  ListTile(
                    leading: const Icon(Icons.edit_note_outlined),
                    title: const Text('备注'),
                    subtitle: Text(remark.isEmpty ? '未设置' : remark),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.of(context).pop();
                      _editRemark(
                        userId: currentUserId,
                        currentRemark: remark,
                        peerUserId: peer?.userId,
                      );
                    },
                  ),
                  if (!isGroup && peer != null)
                    ListTile(
                      leading: const Icon(Icons.verified_user_outlined),
                      title: const Text('安全码'),
                      subtitle: const Text('校验联系人身份密钥'),
                      onTap: () {
                        Navigator.of(context).pop();
                        unawaited(_showSafetyCodePage(
                          currentUserId: currentUserId,
                          peer: peer!,
                        ));
                      },
                    ),
                  if (!isGroup && peer != null)
                    Builder(builder: (context) {
                      final peerMember = peer!;
                      return ListTile(
                        leading: const Icon(Icons.person_add_alt_1_outlined),
                        title: const Text('添加到联系人'),
                        subtitle: Text(peerMember.displayName),
                        onTap: () async {
                          final existing = await ref
                              .read(contactRepositoryProvider)
                              .findById(
                                currentUserId,
                                peerMember.userId,
                              );
                          await ref.read(contactRepositoryProvider).addEntry(
                                currentUserId,
                                ContactEntry(
                                  id: peerMember.userId,
                                  email: peerMember.email.isNotEmpty
                                      ? peerMember.email
                                      : (existing?.email ?? ''),
                                  displayName: peerMember.displayName,
                                  contactCode: peerMember.contactCode ??
                                      existing?.effectiveContactCode,
                                  isGuest: peerMember.isGuest ||
                                      (existing?.isGuest ?? false),
                                  remark: remark.isEmpty ? null : remark,
                                  conversationId: widget.conversationId,
                                  preferredContactKind:
                                      peerMember.contactCode != null
                                          ? 'contactCode'
                                          : existing?.preferredContactKind,
                                  preferredContactValue:
                                      peerMember.contactCode ??
                                          existing?.preferredContactValue,
                                ),
                              );
                          ref.invalidate(contactsProvider);
                          if (context.mounted) Navigator.of(context).pop();
                          if (mounted) {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text('已添加 ${peerMember.displayName}'),
                              ),
                            );
                          }
                        },
                      );
                    }),
                  Card(
                    elevation: 0,
                    child: ExpansionTile(
                      initiallyExpanded: false,
                      leading: const Icon(Icons.groups_outlined),
                      title: Text(isGroup ? '群成员' : '成员设备'),
                      subtitle: Text('共 ${members.length} 位'),
                      children: [
                        if (isGroup && conversation != null)
                          ListTile(
                            leading: const Icon(Icons.logout),
                            title: const Text('退出群组'),
                            subtitle: const Text('退出后将不再接收该群新消息'),
                            onTap: () {
                              Navigator.of(context).pop();
                              unawaited(_leaveOrRemoveMember(
                                conversation: conversation,
                                currentUserId: currentUserId,
                                memberUserId: currentUserId,
                              ));
                            },
                          ),
                        if (isGroup && isOwner && conversation != null)
                          ListTile(
                            leading: const Icon(Icons.person_add),
                            title: const Text('添加成员'),
                            onTap: () {
                              Navigator.of(context).pop();
                              unawaited(_showAddMemberSheet());
                            },
                          ),
                        for (final member in members)
                          Card(
                            elevation: 0,
                            child: ExpansionTile(
                              leading: Icon(
                                member.userId == currentUserId
                                    ? Icons.person_outline
                                    : Icons.person_pin_outlined,
                              ),
                              title: Text(member.displayName),
                              subtitle: Text(
                                _memberSubtitle(
                                  member,
                                  memberProfiles,
                                  currentUserId,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              children: [
                                if (member.devices.isEmpty)
                                  const ListTile(title: Text('暂无可验证设备密钥')),
                                for (final device in member.devices)
                                  ListTile(
                                    title: SelectableText(
                                        '设备 ID：${device.deviceId}'),
                                    subtitle: SelectableText(
                                      '指纹：${device.publicFingerprint}',
                                    ),
                                  ),
                                if (isGroup && conversation != null)
                                  OverflowBar(
                                    alignment: MainAxisAlignment.start,
                                    children: [
                                      if (member.userId != currentUserId &&
                                          isOwner) ...[
                                        TextButton.icon(
                                          onPressed: () {
                                            Navigator.of(context).pop();
                                            unawaited(_leaveOrRemoveMember(
                                              conversation: conversation,
                                              currentUserId: currentUserId,
                                              memberUserId: member.userId,
                                            ));
                                          },
                                          icon: const Icon(
                                              Icons.person_remove_outlined),
                                          label: const Text('移除'),
                                        ),
                                        TextButton.icon(
                                          onPressed: () {
                                            Navigator.of(context).pop();
                                            unawaited(_transferOwner(
                                              conversation: conversation,
                                              currentUserId: currentUserId,
                                              newOwnerUserId: member.userId,
                                            ));
                                          },
                                          icon: const Icon(
                                              Icons.workspace_premium_outlined),
                                          label: const Text('转让群主'),
                                        ),
                                      ],
                                    ],
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (isGroup && isOwner && conversation != null)
                    ListTile(
                      leading: const Icon(Icons.delete_forever_outlined),
                      title: const Text('解散群聊'),
                      onTap: () {
                        Navigator.of(context).pop();
                        unawaited(_dissolveGroup(conversation));
                      },
                    ),
                  if (isGroup && events.isNotEmpty)
                    Card(
                      elevation: 0,
                      child: ExpansionTile(
                        initiallyExpanded: false,
                        leading: const Icon(Icons.history_outlined),
                        title: const Text('群状态记录'),
                        subtitle: Text('最近 ${events.take(12).length} 条'),
                        children: [
                          for (final event in events.take(12))
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.history_outlined),
                              title: Text(_eventLabel(event.eventType)),
                              subtitle: Text(
                                [
                                  if (event.actorUserId != null)
                                    'actor ${event.actorUserId}',
                                  if (event.targetUserId != null)
                                    'target ${event.targetUserId}',
                                  if (event.keyVersion != null)
                                    'key v${event.keyVersion}',
                                ].join(' · '),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<ConversationEvent> _directChatSecurityEvents({
    required ConversationSummary? conversation,
    required List<ConversationEvent> events,
    required String? currentUserId,
  }) {
    if (conversation?.kind != 'direct' || currentUserId == null) {
      return const [];
    }
    final items = events
        .where((event) => _chatTimelineEventTypes.contains(event.eventType))
        .toList(growable: false)
      ..sort(_compareConversationEvents);
    return items;
  }

  String? _pendingScreenshotDisableRequestEventId(
    List<ConversationEvent> events,
  ) {
    String? pendingEventId;
    for (final event in events) {
      switch (event.eventType) {
        case 'screenshot_protection_disable_requested':
          pendingEventId = event.id;
          break;
        case 'screenshot_protection_disable_approved':
        case 'screenshot_protection_disable_rejected':
          pendingEventId = null;
          break;
      }
    }
    return pendingEventId;
  }

  List<_ChatTimelineItem> _buildChatTimelineItems({
    required List<CiphertextMessage> messages,
    required List<_PendingOutgoingMessage> pendingOutgoing,
    required List<int> warningOffsets,
    required List<ConversationEvent> events,
  }) {
    final items = <_ChatTimelineItem>[];
    final warningAnchors = warningOffsets.toSet();
    var eventIndex = 0;

    void addEventsThrough(DateTime marker) {
      while (eventIndex < events.length &&
          !events[eventIndex].createdAt.isAfter(marker)) {
        items.add(_EventTimelineItem(events[eventIndex]));
        eventIndex += 1;
      }
    }

    for (var index = 0; index < messages.length; index += 1) {
      if (warningAnchors.contains(index)) {
        items.add(const _WarningTimelineItem());
      }
      addEventsThrough(messages[index].createdAt);
      items.add(_MessageTimelineItem(messages[index], index));
    }

    if (warningAnchors.contains(messages.length)) {
      items.add(const _WarningTimelineItem());
    }
    while (eventIndex < events.length) {
      items.add(_EventTimelineItem(events[eventIndex]));
      eventIndex += 1;
    }
    for (final pending in pendingOutgoing) {
      items.add(_PendingTimelineItem(pending));
    }
    return items;
  }

  String _memberSubtitle(
    ConversationMemberKeys member,
    List<ConversationMemberKeys> memberProfiles,
    String currentUserId,
  ) {
    final profile = memberProfiles.firstWhere(
      (item) => item.userId == member.userId,
      orElse: () => member,
    );
    return [
      if (member.userId == currentUserId) '我',
      if (member.removedAt != null) '已退出',
      profile.role ?? 'member',
      if (profile.tempAlias != null) '临时编号 ${profile.tempAlias}',
    ].join(' · ');
  }

  Future<void> _showSafetyCodePage({
    required String currentUserId,
    required ConversationMemberKeys peer,
  }) async {
    final myRecord = ref.read(identityKeyRecordProvider).valueOrNull;
    final peerDevice = peer.devices.isEmpty ? null : peer.devices.first;
    if (myRecord == null || peerDevice == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('缺少可校验的身份密钥')),
      );
      return;
    }
    final code = SafetyCode.generate(
      myUserId: currentUserId,
      peerUserId: peer.userId,
      myIdentityPublicKey: myRecord.identityPublicKey,
      peerIdentityPublicKey: peerDevice.identityPublicKey,
    );
    final qrProfile = await SafetyCodeQrProfile.create(
      contactId: currentUserId,
      identityFingerprint: myRecord.fingerprint,
      deviceFingerprint: myRecord.fingerprint,
      sign: (payload) =>
          ref.read(identityKeyManagerProvider).signIdentityPayload(payload),
    );
    final store = SafetyVerificationStore();
    final status = await store.isStillVerified(
      myUserId: currentUserId,
      peerUserId: peer.userId,
      peerKeyId: peerDevice.keyId,
      peerFingerprint: peerDevice.publicFingerprint,
      safetyCodeHash: code.rawHashHex,
    );
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _SafetyCodePage(
          peerName: peer.displayName,
          myFingerprint: myRecord.fingerprint,
          peerFingerprint: peerDevice.publicFingerprint,
          safetyCode: code,
          qrData: qrProfile.encode(),
          status: status,
          onMarkVerified: () async {
            await store.write(
              myUserId: currentUserId,
              record: SafetyVerificationRecord(
                peerUserId: peer.userId,
                peerKeyId: peerDevice.keyId,
                peerFingerprint: peerDevice.publicFingerprint,
                safetyCodeHash: code.rawHashHex,
                verifiedAt: DateTime.now(),
              ),
            );
          },
          onClear: () => store.delete(
            myUserId: currentUserId,
            peerUserId: peer.userId,
          ),
        ),
      ),
    );
  }

  String _eventLabel(String eventType) {
    switch (eventType) {
      case 'screenshot_protection_disable_requested':
        return '对方发起了关闭截图保护请求';
      case 'screenshot_protection_disable_approved':
        return '截图保护已由对方同意关闭';
      case 'screenshot_protection_disable_rejected':
        return '对方拒绝了关闭截图保护请求';
      case 'screenshot_or_recording_detected':
        return '对方可能截图';
      default:
        return eventType;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(messageSyncControllerProvider, (previous, next) {
      if (previous?.lastSyncedAt != next.lastSyncedAt) {
        ref.invalidate(messagesProvider(widget.conversationId));
        ref.invalidate(conversationEventsProvider(widget.conversationId));
      }
    });
    ref.listen<PrivacyProtectionState>(privacyProtectionControllerProvider,
        (previous, next) {
      final captureStarted =
          previous?.isScreenCaptured != true && next.isScreenCaptured;
      final screenshotDetected = previous?.recentScreenshotDetected != true &&
          next.recentScreenshotDetected;
      if (!mounted || (!captureStarted && !screenshotDetected)) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(captureStarted ? '检测到录屏，聊天内容已隐藏' : '检测到截图，聊天内容已隐藏'),
        ),
      );
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted) {
          ref.invalidate(conversationEventsProvider(widget.conversationId));
        }
      });
      Future<void>.delayed(const Duration(seconds: 3), () {
        if (mounted) {
          ref.invalidate(conversationEventsProvider(widget.conversationId));
        }
      });
    });

    final session = ref.watch(sessionControllerProvider);
    final currentUser = session.user;
    final messages = ref.watch(messagesProvider(widget.conversationId));
    final conversation =
        ref.watch(conversationDetailProvider(widget.conversationId));
    final memberKeys = ref.watch(memberKeysProvider(widget.conversationId));
    final memberDeviceDisplay =
        ref.watch(memberDeviceDisplayProvider(widget.conversationId));
    final memberProfilesValue =
        ref.watch(conversationMembersProvider(widget.conversationId));
    final eventsValue =
        ref.watch(conversationEventsProvider(widget.conversationId));
    final localKey = ref.watch(identityKeyRecordProvider);
    final connectivity = ref.watch(serviceConnectivityProvider);
    final contacts =
        ref.watch(contactsProvider).valueOrNull ?? const <ContactEntry>[];
    final contactRemarkByUserId = {
      for (final contact in contacts)
        if ((contact.remark ?? '').trim().isNotEmpty)
          contact.id: contact.remark!.trim(),
    };

    ref.listen(memberKeysProvider(widget.conversationId), (previous, next) {
      if (previous == null || !mounted) return;
      final uid = ref.read(sessionControllerProvider).user?.id;
      if (uid == null) return;
      String? fingerprint(List<ConversationMemberKeys> members) {
        for (final m in members) {
          if (m.userId != uid && m.devices.isNotEmpty) {
            final d = m.devices.first;
            return '${d.deviceId}::${d.publicFingerprint}';
          }
        }
        return null;
      }

      final prev = fingerprint(previous.valueOrNull ?? []);
      final curr = fingerprint(next.valueOrNull ?? []);
      if (prev != null && curr != null && prev != curr) {
        if (mounted) {
          setState(() {
            _deviceChangeWarningAnchors.add(_accumulatedMessages.length);
          });
        }
      }
    });

    ref.listen(conversationEventsProvider(widget.conversationId),
        (previous, next) {
      if (previous == null || !mounted) return;
      final prevIds =
          previous.valueOrNull?.map((e) => e.id).toSet() ?? <String>{};
      final newEvents =
          next.valueOrNull?.where((e) => !prevIds.contains(e.id)).toList() ??
              [];
      const triggerTypes = {
        'member_added',
        'key_rotated',
        'device_added',
      };
      final hasTrigger =
          newEvents.any((e) => triggerTypes.contains(e.eventType));
      if (!hasTrigger) return;
      final conversation = ref
          .read(conversationDetailProvider(widget.conversationId))
          .valueOrNull;
      final sdId =
          ref.read(identityKeyRecordProvider).valueOrNull?.serverDeviceId;
      if (conversation == null || sdId == null) return;
      if (conversation.kind != 'group') return;
      if (_isRetainedMember) return;
      unawaited(_refreshGroupKeys(
        conversation: conversation,
        senderDeviceId: sdId,
        silent: true,
        force: true,
      ));
    });

    final localRecord = localKey.valueOrNull;
    final keyedMembers =
        memberKeys.valueOrNull ?? const <ConversationMemberKeys>[];
    final displayKeyedMembers = memberDeviceDisplay.valueOrNull ?? keyedMembers;
    final memberProfiles =
        memberProfilesValue.valueOrNull ?? const <ConversationMemberKeys>[];
    final members = _mergeMemberProfilesAndKeys(keyedMembers, memberProfiles);
    final displayMembers =
        _mergeMemberProfilesAndKeys(displayKeyedMembers, memberProfiles);
    final events = eventsValue.valueOrNull ?? const <ConversationEvent>[];
    final conversationValue = conversation.valueOrNull;
    final isGroup = conversationValue?.kind == 'group';

    if (isGroup && currentUser != null && memberKeys.hasValue) {
      final self = displayMembers.cast<ConversationMemberKeys?>().firstWhere(
            (m) => m?.userId == currentUser.id,
            orElse: () => null,
          );
      final isRemoved = self?.removedAt != null;
      if (isRemoved && !_isRetainedMember) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _isRetainedMember = true);
        });
      }
    }
    final recipientDevice =
        currentUser == null ? null : _recipientDevice(members, currentUser.id);
    final recipientUserId =
        currentUser == null ? null : _recipientUserId(members, currentUser.id);
    final senderDeviceId = localRecord?.serverDeviceId;
    if (isGroup &&
        !_initialGroupKeyWarmupDone &&
        conversationValue != null &&
        senderDeviceId != null &&
        senderDeviceId.isNotEmpty) {
      _initialGroupKeyWarmupDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_ensureGroupKeyEnvelopes(
          conversationId: conversationValue.id,
          recipientDeviceId: senderDeviceId,
          expectedKeyVersion: conversationValue.currentKeyVersion,
        ));
      });
    }
    final hasLocalDeviceKeys = localRecord != null &&
        senderDeviceId != null &&
        senderDeviceId.isNotEmpty;
    if (!isGroup && currentUser != null && recipientUserId != null) {
      ref
          .read(contactRepositoryProvider)
          .findById(
            currentUser.id,
            recipientUserId,
          )
          .then((contact) {
        if (contact != null && contact.blocked && mounted) {
          setState(() => _isBlockedByContact = true);
        }
      });
    }
    final isTemporary = conversationValue?.kind == 'temporary';
    final pinnedFuture = currentUser == null
        ? Future<bool>.value(false)
        : ref
            .read(conversationLocalSettingsProvider)
            .isPinned(currentUser.id, widget.conversationId);
    final canSend = canSendEncryptedMessage(
          currentUserId: currentUser?.id,
          localRecord: localRecord,
          recipientDevice: isGroup
              ? const DevicePublicKeys(
                  keyId: 'group',
                  deviceId: 'group',
                  identityPublicKey: 'group',
                  identityAlgorithm: 'Group',
                  encryptionPublicKey: 'group',
                  encryptionAlgorithm: 'Group',
                  publicFingerprint: 'GROUP',
                )
              : isTemporary
                  ? const DevicePublicKeys(
                      keyId: 'temporary',
                      deviceId: 'temporary',
                      identityPublicKey: 'temporary',
                      identityAlgorithm: 'RoomCode',
                      encryptionPublicKey: 'temporary',
                      encryptionAlgorithm: 'RoomCode',
                      publicFingerprint: 'TEMP',
                    )
                  : recipientDevice,
          recipientUserId: (isGroup || isTemporary)
              ? widget.conversationId
              : recipientUserId,
          sending: _sending,
        ) &&
        !(isGroup && _isRetainedMember);
    final titleFuture = currentUser == null
        ? Future<String?>.value(null)
        : ref
            .read(conversationLocalSettingsProvider)
            .readRemark(currentUser.id, widget.conversationId);

    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    if (bottomInset > 0 && _lastBottomInset == 0) {
      if (_showAttachmentPanel) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _showAttachmentPanel) {
            setState(() => _showAttachmentPanel = false);
          }
        });
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToLatestAfterKeyboard();
      });
    }
    _lastBottomInset = bottomInset;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(
        leading: BackButton(
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              context.go('/chats');
            }
          },
        ),
        title: FutureBuilder<String?>(
          future: titleFuture,
          builder: (context, snapshot) {
            final remark = snapshot.data?.trim();
            String? peerName;
            for (final member in displayMembers) {
              if (member.userId != currentUser?.id) {
                peerName = member.displayName;
                break;
              }
            }
            final fallbackTitle = isGroup
                ? (conversationValue?.title ?? '群聊')
                : (peerName ?? '会话');
            final title =
                remark == null || remark.isEmpty ? fallbackTitle : remark;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (!connectivity.reachable)
                  Text(
                    connectivity.message ?? '无法连接至服务端',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                  ),
                Text(
                  _wsStatus == 'disconnected'
                      ? (isGroup ? '🔒 群聊已加密 · 实时连接断开' : '🔒 已加密 · 实时连接断开')
                      : (isGroup ? '🔒 群聊已加密' : '🔒 已加密'),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            );
          },
        ),
        actions: [
          IconButton(
            tooltip: '聊天设置',
            onPressed: () async => _showConversationSettings(
              conversationValue,
              displayMembers,
              memberProfiles,
              events,
              currentUser?.id,
              senderDeviceId,
              await pinnedFuture,
            ),
            icon: const Icon(Icons.more_horiz),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              if (!hasLocalDeviceKeys)
                const _StatusBanner(text: '请先在密钥管理页生成设备密钥'),
              if (hasLocalDeviceKeys &&
                  memberKeys.hasValue &&
                  recipientDevice == null &&
                  !isGroup)
                const _StatusBanner(text: '对方尚未上传设备密钥，无法加密消息'),
              if (hasLocalDeviceKeys &&
                  isGroup &&
                  conversationValue?.currentKeyVersion != null)
                _GroupKeyStatusBanner(
                  conversationId: widget.conversationId,
                  keyVersion: conversationValue!.currentKeyVersion!,
                ),
              if (_isRetainedMember)
                const _StatusBanner(
                  text: '无法在已退出的群聊里发送信息',
                ),
              if (_isBlockedByContact)
                const _StatusBanner(
                  text: '你已将对方拉黑，无法发送消息',
                ),
              Expanded(
                child: GestureDetector(
                  onTap: () => FocusScope.of(context).unfocus(),
                  behavior: HitTestBehavior.translucent,
                  child: messages.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, _) => Center(child: Text(error.toString())),
                    data: (result) {
                      final items = result.messages;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          _mergeInitialMessages(items, result.hasMore);
                        }
                      });
                      final displayItems = _accumulatedMessages.isEmpty
                          ? items
                          : _accumulatedMessages;
                      final warningOffsets = _deviceChangeWarningAnchors
                          .where((anchor) =>
                              anchor >= 0 && anchor <= displayItems.length)
                          .toList()
                        ..sort();
                      final securityEvents = _directChatSecurityEvents(
                        conversation: conversationValue,
                        events: events,
                        currentUserId: currentUser?.id,
                      );
                      final pendingDisableRequestEventId =
                          _pendingScreenshotDisableRequestEventId(
                        securityEvents,
                      );
                      final timelineItems = _buildChatTimelineItems(
                        messages: displayItems,
                        pendingOutgoing: _pendingOutgoing,
                        warningOffsets: warningOffsets,
                        events: securityEvents,
                      );
                      if (widget.focusMessageId == null &&
                          !_hasInitialScrolledToLatest &&
                          timelineItems.isNotEmpty) {
                        _hasInitialScrolledToLatest = true;
                        _scrollToLatest(animated: false);
                      }
                      if (widget.focusMessageId != null &&
                          !_didScrollToInitialMessage) {
                        _scheduleFocusedMessageResolution(displayItems);
                        _scrollToMessage(displayItems);
                        _highlightMessageId = widget.focusMessageId;
                      }
                      if (timelineItems.isEmpty) {
                        return RefreshIndicator(
                          onRefresh: () async {
                            if (isGroup && _isRetainedMember) return;
                            ref.invalidate(
                                messagesProvider(widget.conversationId));
                            ref.invalidate(conversationEventsProvider(
                                widget.conversationId));
                            await ref
                                .read(messageSyncControllerProvider.notifier)
                                .syncNow();
                          },
                          child: ListView(
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: const [
                              SizedBox(height: 220),
                              Center(child: Text('暂无密文消息')),
                            ],
                          ),
                        );
                      }
                      return RefreshIndicator(
                        onRefresh: () async {
                          if (isGroup && _isRetainedMember) return;
                          ref.invalidate(
                              messagesProvider(widget.conversationId));
                          ref.invalidate(conversationEventsProvider(
                              widget.conversationId));
                          await ref
                              .read(messageSyncControllerProvider.notifier)
                              .syncNow();
                        },
                        child: ListView.builder(
                          controller: _scrollController,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          itemCount: timelineItems.length +
                              (_isLoadingHistory ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (_isLoadingHistory && index == 0) {
                              return const Padding(
                                padding: EdgeInsets.only(bottom: 10),
                                child: Center(
                                  child: SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  ),
                                ),
                              );
                            }
                            final timelineIndex =
                                _isLoadingHistory ? index - 1 : index;
                            final timelineItem = timelineItems[timelineIndex];
                            if (timelineItem is _WarningTimelineItem) {
                              return const Padding(
                                padding: EdgeInsets.only(bottom: 10),
                                child: _InlineSecurityNotice(
                                  text: '对方可能更换了设备，请注意消息安全',
                                ),
                              );
                            }
                            if (timelineItem is _EventTimelineItem) {
                              final event = timelineItem.event;
                              return _MessageAppear(
                                key: ValueKey('event_${event.id}'),
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: _ConversationSecurityEventCard(
                                    event: event,
                                    currentUserId: currentUser?.id,
                                    pendingRequest: event.id ==
                                        pendingDisableRequestEventId,
                                    onApprove: () =>
                                        _respondToScreenshotDisableRequest(
                                            true),
                                    onReject: () =>
                                        _respondToScreenshotDisableRequest(
                                            false),
                                  ),
                                ),
                              );
                            }
                            if (timelineItem is _PendingTimelineItem) {
                              final pending = timelineItem.message;
                              return _MessageAppear(
                                key: ValueKey('pending_${pending.id}'),
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child:
                                      _PendingMessageBubble(message: pending),
                                ),
                              );
                            }
                            final messageItem =
                                timelineItem as _MessageTimelineItem;
                            final messageIndex = messageItem.messageIndex;
                            final message = messageItem.message;
                            final previousMessage = messageIndex > 0
                                ? displayItems[messageIndex - 1]
                                : null;
                            final nextMessage =
                                messageIndex + 1 < displayItems.length
                                    ? displayItems[messageIndex + 1]
                                    : null;
                            final sameAsPrevious = previousMessage != null &&
                                previousMessage.senderUserId ==
                                    message.senderUserId;
                            final sameAsNext = nextMessage != null &&
                                nextMessage.senderUserId ==
                                    message.senderUserId;
                            final groupPosition = !sameAsPrevious && !sameAsNext
                                ? MessageBubbleGroupPosition.single
                                : !sameAsPrevious
                                    ? MessageBubbleGroupPosition.first
                                    : sameAsNext
                                        ? MessageBubbleGroupPosition.middle
                                        : MessageBubbleGroupPosition.last;
                            return _MessageAppear(
                              key: _messageAnchorKeys.putIfAbsent(
                                message.id,
                                () => GlobalKey(
                                  debugLabel: 'message_${message.id}',
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _DecryptingMessageBubble(
                                  message: message,
                                  currentUserId: currentUser?.id,
                                  conversationId: widget.conversationId,
                                  senderDeviceId: senderDeviceId,
                                  isGroup: isGroup,
                                  members: members,
                                  contactRemarkByUserId: contactRemarkByUserId,
                                  onReply: _startReply,
                                  onRecall:
                                      message.senderUserId == currentUser?.id
                                          ? () => _recallMessage(message)
                                          : null,
                                  highlightedMessageId: _highlightMessageId,
                                  showTimestamp: !sameAsNext,
                                  groupPosition: groupPosition,
                                  showSenderName: !sameAsPrevious,
                                ),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ),
              if (_replyDraft != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.reply, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _replyDraft!.preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          tooltip: '取消引用',
                          onPressed: () => setState(() => _replyDraft = null),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          IconButton.filledTonal(
                            tooltip: '附件',
                            onPressed:
                                canSend ? _toggleInlineAttachmentPanel : null,
                            icon: Icon(
                                _showAttachmentPanel ? Icons.close : Icons.add),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _messageController,
                              minLines: 1,
                              maxLines: 4,
                              onTap: () {
                                if (_showAttachmentPanel) {
                                  setState(() => _showAttachmentPanel = false);
                                }
                                _scrollToLatestAfterKeyboard();
                              },
                              onEditingComplete: () =>
                                  FocusScope.of(context).unfocus(),
                              decoration: const InputDecoration(
                                hintText: '输入后在本地加密再发送',
                                filled: true,
                                border: OutlineInputBorder(
                                  borderRadius:
                                      BorderRadius.all(Radius.circular(22)),
                                  borderSide: BorderSide.none,
                                ),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filled(
                            tooltip: '发送',
                            onPressed: canSend
                                ? () {
                                    if (isGroup && conversationValue != null) {
                                      unawaited(_sendGroupEncrypted(
                                        conversation: conversationValue,
                                        senderUserId: currentUser!.id,
                                        senderDeviceId: senderDeviceId!,
                                      ));
                                      return;
                                    }
                                    if (isTemporary) {
                                      unawaited(_sendTemporaryPlaceholder(
                                        senderDeviceId: senderDeviceId!,
                                      ));
                                      return;
                                    }
                                    unawaited(_sendEncrypted(
                                      senderUserId: currentUser!.id,
                                      recipientUserId: recipientUserId!,
                                      recipientDevice: recipientDevice!,
                                      senderDeviceId: senderDeviceId!,
                                    ));
                                  }
                                : null,
                            icon: _sending
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(Icons.send),
                          ),
                        ],
                      ),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) {
                          return SizeTransition(
                            sizeFactor: animation,
                            axisAlignment: -1,
                            child: FadeTransition(
                              opacity: animation,
                              child: child,
                            ),
                          );
                        },
                        child: _showAttachmentPanel &&
                                MediaQuery.of(context).viewInsets.bottom == 0
                            ? Padding(
                                key: const ValueKey('attachment-panel'),
                                padding: const EdgeInsets.only(top: 8),
                                child: _InlineAttachmentPanel(
                                  onCaptureImage: canSend
                                      ? () => unawaited(_captureAndSendImage(
                                            senderUserId: currentUser!.id,
                                            senderDeviceId: senderDeviceId!,
                                            conversation: conversationValue,
                                            isGroup: isGroup,
                                            isTemporary: isTemporary,
                                            recipientDevice: recipientDevice,
                                            recipientUserId: recipientUserId,
                                          ))
                                      : null,
                                  onCaptureVideo: canSend
                                      ? () => unawaited(_captureAndSendVideo(
                                            senderUserId: currentUser!.id,
                                            senderDeviceId: senderDeviceId!,
                                            conversation: conversationValue,
                                            isGroup: isGroup,
                                            isTemporary: isTemporary,
                                            recipientDevice: recipientDevice,
                                            recipientUserId: recipientUserId,
                                          ))
                                      : null,
                                  onPickImage: canSend
                                      ? () => unawaited(_pickAndSendImage(
                                            senderUserId: currentUser!.id,
                                            senderDeviceId: senderDeviceId!,
                                            conversation: conversationValue,
                                            isGroup: isGroup,
                                            isTemporary: isTemporary,
                                            recipientDevice: recipientDevice,
                                            recipientUserId: recipientUserId,
                                          ))
                                      : null,
                                  onPickVideo: canSend
                                      ? () => unawaited(_pickAndSendVideo(
                                            senderUserId: currentUser!.id,
                                            senderDeviceId: senderDeviceId!,
                                            conversation: conversationValue,
                                            isGroup: isGroup,
                                            isTemporary: isTemporary,
                                            recipientDevice: recipientDevice,
                                            recipientUserId: recipientUserId,
                                          ))
                                      : null,
                                  onPickFile: canSend
                                      ? () => unawaited(_pickAndSendFile(
                                            senderUserId: currentUser!.id,
                                            senderDeviceId: senderDeviceId!,
                                            conversation: conversationValue,
                                            isGroup: isGroup,
                                            isTemporary: isTemporary,
                                            recipientDevice: recipientDevice,
                                            recipientUserId: recipientUserId,
                                          ))
                                      : null,
                                  onSticker: canSend
                                      ? () => unawaited(_showStickerSheet(
                                            senderUserId: currentUser!.id,
                                            senderDeviceId: senderDeviceId!,
                                            conversation: conversationValue,
                                            isGroup: isGroup,
                                            isTemporary: isTemporary,
                                            recipientDevice: recipientDevice,
                                            recipientUserId: recipientUserId,
                                          ))
                                      : null,
                                ),
                              )
                            : const SizedBox.shrink(
                                key: ValueKey('attachment-panel-empty'),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InlineAttachmentPanel extends StatelessWidget {
  const _InlineAttachmentPanel({
    required this.onCaptureImage,
    required this.onCaptureVideo,
    required this.onPickImage,
    required this.onPickVideo,
    required this.onPickFile,
    required this.onSticker,
  });

  final VoidCallback? onCaptureImage;
  final VoidCallback? onCaptureVideo;
  final VoidCallback? onPickImage;
  final VoidCallback? onPickVideo;
  final VoidCallback? onPickFile;
  final VoidCallback? onSticker;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 212,
      child: GridView.count(
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 4,
        childAspectRatio: 1.15,
        children: [
          _AttachmentAction(
              icon: Icons.camera_alt_outlined,
              label: '拍照',
              onTap: onCaptureImage),
          _AttachmentAction(
              icon: Icons.videocam_outlined,
              label: '拍视频',
              onTap: onCaptureVideo),
          _AttachmentAction(
              icon: Icons.photo_library_outlined,
              label: '相册',
              onTap: onPickImage),
          _AttachmentAction(
              icon: Icons.video_library_outlined,
              label: '视频',
              onTap: onPickVideo),
          _AttachmentAction(
              icon: Icons.attach_file, label: '文件', onTap: onPickFile),
          _AttachmentAction(
              icon: Icons.emoji_emotions_outlined,
              label: '表情',
              onTap: onSticker),
        ],
      ),
    );
  }
}

class _SafetyCodePage extends StatefulWidget {
  const _SafetyCodePage({
    required this.peerName,
    required this.myFingerprint,
    required this.peerFingerprint,
    required this.safetyCode,
    required this.qrData,
    required this.status,
    required this.onMarkVerified,
    required this.onClear,
  });

  final String peerName;
  final String myFingerprint;
  final String peerFingerprint;
  final SafetyCode safetyCode;
  final String qrData;
  final SafetyVerificationStatus status;
  final Future<void> Function() onMarkVerified;
  final Future<void> Function() onClear;

  @override
  State<_SafetyCodePage> createState() => _SafetyCodePageState();
}

class _SafetyCodePageState extends State<_SafetyCodePage> {
  late SafetyVerificationStatus _status = widget.status;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('安全码')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            child: ListTile(
              leading: Icon(_statusIcon(_status)),
              title: Text(_statusTitle(_status)),
              subtitle: Text('联系人：${widget.peerName}'),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  QrImageView(
                    data: widget.qrData,
                    version: QrVersions.auto,
                    size: 220,
                    backgroundColor: Colors.white,
                  ),
                  const SizedBox(height: 16),
                  SelectableText(
                    widget.safetyCode.displayCode,
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            child: Column(
              children: [
                ListTile(
                  title: const Text('我的指纹'),
                  subtitle: SelectableText(widget.myFingerprint),
                ),
                ListTile(
                  title: const Text('对方指纹'),
                  subtitle: SelectableText(widget.peerFingerprint),
                ),
                ListTile(
                  title: const Text('短指纹'),
                  subtitle: SelectableText(widget.safetyCode.shortFingerprint),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    await widget.onMarkVerified();
                    if (!mounted) return;
                    setState(() {
                      _status = SafetyVerificationStatus.verified;
                      _busy = false;
                    });
                  },
            icon: const Icon(Icons.verified_outlined),
            label: const Text('标记为已验证'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => context.push('/safety-code/scan'),
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('扫描安全码'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    await widget.onClear();
                    if (!mounted) return;
                    setState(() {
                      _status = SafetyVerificationStatus.missing;
                      _busy = false;
                    });
                  },
            icon: const Icon(Icons.delete_outline),
            label: const Text('清除验证状态'),
          ),
        ],
      ),
    );
  }

  IconData _statusIcon(SafetyVerificationStatus status) {
    return switch (status) {
      SafetyVerificationStatus.verified => Icons.verified_user_outlined,
      SafetyVerificationStatus.changed => Icons.warning_amber_outlined,
      SafetyVerificationStatus.missing => Icons.info_outline,
    };
  }

  String _statusTitle(SafetyVerificationStatus status) {
    return switch (status) {
      SafetyVerificationStatus.verified => '已验证',
      SafetyVerificationStatus.changed => '安全码已更改，需要重新验证',
      SafetyVerificationStatus.missing => '未验证',
    };
  }
}

class _AttachmentAction extends StatelessWidget {
  const _AttachmentAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon),
          const SizedBox(height: 6),
          Text(label, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }
}

class _AddGroupMemberSheet extends ConsumerStatefulWidget {
  const _AddGroupMemberSheet();

  @override
  ConsumerState<_AddGroupMemberSheet> createState() =>
      _AddGroupMemberSheetState();
}

class _AddGroupMemberSheetState extends ConsumerState<_AddGroupMemberSheet> {
  final _controller = TextEditingController();
  bool _searching = false;
  String? _error;
  UserSearchResult? _result;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final email = _controller.text.trim();
    if (email.isEmpty) {
      setState(() => _error = '请输入邮箱地址');
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final resolved =
          await ref.read(conversationRepositoryProvider).resolveUser(
                kind: 'email',
                value: email,
              );
      if (mounted) {
        setState(() => _result = resolved);
      }
    } on AppError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('添加成员', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: '输入邮箱查找用户',
                prefixIcon: Icon(Icons.email_outlined),
              ),
              onSubmitted: (_) => _search(),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _searching ? null : _search,
              icon: _searching
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.person_search_outlined),
              label: const Text('查找'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person)),
                  title: Text(_result!.displayName),
                  subtitle: Text(_result!.email),
                  trailing: FilledButton(
                    onPressed: () => Navigator.of(context).pop(_result),
                    child: const Text('添加'),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReplyDraft {
  const _ReplyDraft({
    required this.messageId,
    required this.preview,
  });

  final String messageId;
  final String preview;
}

class _PendingOutgoingMessage {
  const _PendingOutgoingMessage({
    required this.id,
    required this.text,
    this.quotePreview,
    this.failed = false,
    this.onRetry,
  });

  final String id;
  final String text;
  final String? quotePreview;
  final bool failed;
  final VoidCallback? onRetry;

  _PendingOutgoingMessage copyWith({
    String? quotePreview,
    bool? failed,
    VoidCallback? onRetry,
  }) {
    return _PendingOutgoingMessage(
      id: id,
      text: text,
      quotePreview: quotePreview ?? this.quotePreview,
      failed: failed ?? this.failed,
      onRetry: onRetry,
    );
  }
}

abstract class _ChatTimelineItem {
  const _ChatTimelineItem();
}

class _MessageTimelineItem extends _ChatTimelineItem {
  const _MessageTimelineItem(this.message, this.messageIndex);

  final CiphertextMessage message;
  final int messageIndex;
}

class _PendingTimelineItem extends _ChatTimelineItem {
  const _PendingTimelineItem(this.message);

  final _PendingOutgoingMessage message;
}

class _WarningTimelineItem extends _ChatTimelineItem {
  const _WarningTimelineItem();
}

class _EventTimelineItem extends _ChatTimelineItem {
  const _EventTimelineItem(this.event);

  final ConversationEvent event;
}

class _ConversationSecurityEventCard extends StatelessWidget {
  const _ConversationSecurityEventCard({
    required this.event,
    required this.currentUserId,
    required this.pendingRequest,
    required this.onApprove,
    required this.onReject,
  });

  final ConversationEvent event;
  final String? currentUserId;
  final bool pendingRequest;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final isMine = currentUserId != null && event.actorUserId == currentUserId;
    final scheme = Theme.of(context).colorScheme;
    final isScreenshotRisk =
        event.eventType == 'screenshot_or_recording_detected';
    final background = isScreenshotRisk && !isMine
        ? scheme.errorContainer
        : isMine
            ? scheme.primaryContainer
            : scheme.surfaceContainerHighest;
    final foreground = isScreenshotRisk && !isMine
        ? scheme.onErrorContainer
        : isMine
            ? scheme.onPrimaryContainer
            : scheme.onSurface;
    final maxWidth = MediaQuery.sizeOf(context).width * 0.76;
    final content = _eventContent(isMine);
    final showActions =
        event.eventType == 'screenshot_protection_disable_requested' &&
            pendingRequest &&
            !isMine;
    final cardMaxWidth = maxWidth > 420 ? 420.0 : maxWidth;

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: cardMaxWidth),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: foreground.withValues(alpha: 0.10),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(content.icon, color: foreground, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            content.title,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(
                                  color: foreground,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            content.subtitle,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: foreground.withValues(alpha: 0.78),
                                    ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (showActions) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: onReject,
                        child: const Text('拒绝'),
                      ),
                      FilledButton(
                        onPressed: onApprove,
                        child: const Text('同意关闭'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    _timeText(event.createdAt),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: foreground.withValues(alpha: 0.62),
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  ({IconData icon, String title, String subtitle}) _eventContent(bool isMine) {
    switch (event.eventType) {
      case 'screenshot_or_recording_detected':
        return (
          icon: Icons.no_photography_outlined,
          title: isMine ? '已提示对方：你可能截图' : '对方可能截图',
          subtitle: isMine ? '检测到截图/录屏行为，系统已向对方发送风险提示。' : '系统检测到对方设备可能截图或录屏。'
        );
      case 'screenshot_protection_disable_requested':
        return (
          icon: Icons.mark_email_unread_outlined,
          title: isMine ? '已发送关闭阻止截图请求' : '对方申请关闭阻止截图',
          subtitle: pendingRequest
              ? (isMine ? '需要对方同意后才会关闭截图/录屏保护。' : '同意后，此聊天将不再阻止截图/录屏。')
              : '该请求已处理。'
        );
      case 'screenshot_protection_disable_approved':
        return (
          icon: Icons.verified_user_outlined,
          title: isMine ? '你已同意关闭阻止截图' : '对方同意关闭阻止截图',
          subtitle: '此聊天的截图/录屏保护已关闭。'
        );
      case 'screenshot_protection_disable_rejected':
        return (
          icon: Icons.gpp_bad_outlined,
          title: isMine ? '你已拒绝关闭阻止截图' : '对方拒绝关闭阻止截图',
          subtitle: '截图/录屏保护保持开启。'
        );
      default:
        return (
          icon: Icons.info_outline,
          title: event.eventType,
          subtitle: '安全状态已更新。'
        );
    }
  }

  String _timeText(DateTime value) {
    final local = value.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}

class _PendingMessageBubble extends StatelessWidget {
  const _PendingMessageBubble({required this.message});

  final _PendingOutgoingMessage message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bubbleColor = message.failed
        ? colorScheme.errorContainer
        : colorScheme.primaryContainer;
    final textColor = message.failed
        ? colorScheme.onErrorContainer
        : colorScheme.onPrimaryContainer;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (message.quotePreview != null &&
                          message.quotePreview!.isNotEmpty) ...[
                        Text(
                          message.quotePreview!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: textColor.withValues(alpha: 0.72),
                                  ),
                        ),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        message.text,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: textColor,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (message.failed)
                  IconButton(
                    tooltip: '重新发送',
                    onPressed: message.onRetry,
                    icon: Icon(Icons.refresh, color: textColor),
                  )
                else
                  SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: textColor,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageAppear extends StatefulWidget {
  const _MessageAppear({required this.child, super.key});

  final Widget child;

  @override
  State<_MessageAppear> createState() => _MessageAppearState();
}

class _MessageAppearState extends State<_MessageAppear>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..forward();
  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.06),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

class _DecryptingMessageBubble extends ConsumerWidget {
  const _DecryptingMessageBubble({
    required this.message,
    required this.currentUserId,
    required this.conversationId,
    required this.senderDeviceId,
    required this.onReply,
    this.isGroup = false,
    this.members = const [],
    this.contactRemarkByUserId = const {},
    this.highlightedMessageId,
    this.onRecall,
    this.showTimestamp = true,
    this.groupPosition = MessageBubbleGroupPosition.single,
    this.showSenderName = true,
  });

  final CiphertextMessage message;
  final String? currentUserId;
  final String conversationId;
  final String? senderDeviceId;
  final bool isGroup;
  final List<ConversationMemberKeys> members;
  final Map<String, String> contactRemarkByUserId;
  final String? highlightedMessageId;
  final void Function(CiphertextMessage message, String preview) onReply;
  final VoidCallback? onRecall;
  final bool showTimestamp;
  final MessageBubbleGroupPosition groupPosition;
  final bool showSenderName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = currentUserId;
    String? resolveSenderName(WidgetRef ref) {
      if (!showSenderName || !isGroup || userId == message.senderUserId) {
        return null;
      }
      final localRemark = contactRemarkByUserId[message.senderUserId];
      if (localRemark != null && localRemark.isNotEmpty) {
        return localRemark;
      }
      for (final member in members) {
        if (member.userId == message.senderUserId) {
          final displayName = member.displayName.trim();
          if (displayName.isNotEmpty) return displayName;
        }
      }
      return message.senderUserId;
    }

    final senderName = resolveSenderName(ref);
    if (userId == null) {
      return MessageBubble(
        message: message,
        text: '消息无法解密',
        isMine: false,
        failed: true,
        highlighted: highlightedMessageId == message.id,
        showTimestamp: showTimestamp,
        groupPosition: groupPosition,
      );
    }
    if (message.isRecalled) {
      return MessageBubble(
        message: message,
        text: '',
        isMine: message.senderUserId == userId,
        recalled: true,
        highlighted: highlightedMessageId == message.id,
        showTimestamp: showTimestamp,
        groupPosition: groupPosition,
      );
    }

    return FutureBuilder<DecryptedMessage>(
      future: _decryptOrReadCache(ref, userId),
      builder: (context, snapshot) {
        final decrypted = snapshot.data;
        if (decrypted == null) {
          return MessageBubble(
            message: message,
            text: '消息',
            isMine: message.senderUserId == userId,
            senderName: senderName,
            highlighted: highlightedMessageId == message.id,
            showTimestamp: showTimestamp,
            groupPosition: groupPosition,
          );
        }
        if (!decrypted.failed) {
          final attachment = AttachmentMessagePayload.tryDecode(decrypted.text);
          if (attachment != null) {
            return AttachmentMessageBubble(
              message: message,
              payload: attachment,
              isMine: message.senderUserId == userId,
              senderName: senderName,
              onReply: () => onReply(message, _attachmentPreview(attachment)),
              onRecall: onRecall,
            );
          }
        }
        final content = decrypted.failed
            ? QuotedMessageContent(text: decrypted.text)
            : QuotedMessageContent.decode(decrypted.text);
        return MessageBubble(
          message: message,
          text: content.text,
          isMine: message.senderUserId == userId,
          failed: decrypted.failed,
          placeholder: decrypted.isPlaceholder,
          quotePreview: content.replyPreview,
          senderName: senderName,
          onReply:
              decrypted.failed ? null : () => onReply(message, content.text),
          onRecall: onRecall,
          highlighted: highlightedMessageId == message.id,
          showTimestamp: showTimestamp,
          groupPosition: groupPosition,
        );
      },
    );
  }

  String _groupEnvelopeCacheKey({
    required String conversationId,
    required String recipientDeviceId,
  }) {
    return '$conversationId::$recipientDeviceId';
  }

  int? _groupMessageKeyVersion(CiphertextMessage message) {
    if (message.keyVersion != null) return message.keyVersion;
    try {
      final decoded = jsonDecode(message.headerJson);
      if (decoded is Map) {
        return int.tryParse(decoded['keyVersion']?.toString() ?? '');
      }
    } catch (_) {}
    return null;
  }

  Future<void> _ensureGroupKeyEnvelopes({
    required WidgetRef ref,
    required String conversationId,
    required String recipientDeviceId,
    int? expectedKeyVersion,
    bool force = false,
  }) async {
    final cacheKey = _groupEnvelopeCacheKey(
      conversationId: conversationId,
      recipientDeviceId: recipientDeviceId,
    );
    if (!force) {
      if (_groupEnvelopeCacheKeys.contains(cacheKey)) return;
      if (expectedKeyVersion != null) {
        final hasKey = await ref.read(messageCryptoServiceProvider).hasGroupKey(
              conversationId: conversationId,
              keyVersion: expectedKeyVersion,
            );
        if (hasKey) {
          _groupEnvelopeCacheKeys.add(cacheKey);
          return;
        }
      }
    }
    final inFlight = _groupEnvelopeInFlight[cacheKey];
    if (inFlight != null) {
      await inFlight;
      return;
    }
    final future = () async {
      final envelopes =
          await ref.read(conversationRepositoryProvider).listGroupKeyEnvelopes(
                conversationId: conversationId,
                recipientDeviceId: recipientDeviceId,
              );
      await ref
          .read(messageCryptoServiceProvider)
          .importGroupKeyEnvelopes(envelopes: envelopes);
      _groupEnvelopeCacheKeys.add(cacheKey);
    }();
    _groupEnvelopeInFlight[cacheKey] = future;
    try {
      await future;
    } finally {
      _groupEnvelopeInFlight.remove(cacheKey);
    }
  }

  Future<DecryptedMessage> _decryptOrReadCache(
    WidgetRef ref,
    String userId,
  ) async {
    final cache = ref.read(conversationCacheRepositoryProvider);
    final cached = await cache.readPlaintext(
      userId,
      conversationId,
      message.id,
    );
    if (cached != null) {
      return DecryptedMessage.plaintext(cached);
    }

    final crypto = ref.read(messageCryptoServiceProvider);
    final deviceId = senderDeviceId;
    final requiredGroupKeyVersion = _groupMessageKeyVersion(message);
    if (deviceId != null &&
        deviceId.isNotEmpty &&
        requiredGroupKeyVersion != null) {
      await _ensureGroupKeyEnvelopes(
        ref: ref,
        conversationId: conversationId,
        recipientDeviceId: deviceId,
        expectedKeyVersion: requiredGroupKeyVersion,
      );
    }
    var decrypted = await crypto.decryptMessage(
      message: message,
      currentUserId: userId,
    );
    if (decrypted.failed &&
        deviceId != null &&
        deviceId.isNotEmpty &&
        requiredGroupKeyVersion != null) {
      final hasKey = await crypto.hasGroupKey(
        conversationId: conversationId,
        keyVersion: requiredGroupKeyVersion,
      );
      if (!hasKey) {
        await _ensureGroupKeyEnvelopes(
          ref: ref,
          conversationId: conversationId,
          recipientDeviceId: deviceId,
          expectedKeyVersion: requiredGroupKeyVersion,
          force: true,
        );
        decrypted = await crypto.decryptMessage(
          message: message,
          currentUserId: userId,
        );
      }
    }
    if (!decrypted.failed && !decrypted.isPlaceholder) {
      await cache.writePlaintext(
        userId,
        conversationId,
        message.id,
        decrypted.text,
      );
    }
    return decrypted;
  }

  String _attachmentPreview(AttachmentMessagePayload attachment) {
    return switch (attachment.type) {
      AttachmentKind.image => '[图片]',
      AttachmentKind.video => '[视频]',
      AttachmentKind.sticker => '[表情]',
      AttachmentKind.file => attachment.fileName?.trim().isNotEmpty == true
          ? '[文件] ${attachment.fileName!.trim()}'
          : '[文件]',
    };
  }
}

class _GroupKeyStatusBanner extends ConsumerWidget {
  const _GroupKeyStatusBanner({
    required this.conversationId,
    required this.keyVersion,
  });

  final String conversationId;
  final int keyVersion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<bool>(
      future: ref.read(messageCryptoServiceProvider).hasGroupKey(
            conversationId: conversationId,
            keyVersion: keyVersion,
          ),
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data == true) {
          return const SizedBox.shrink();
        }
        return _StatusBanner(
          text: '当前设备缺少群组密钥 v$keyVersion，请在聊天设置中刷新群组密钥。',
        );
      },
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(Icons.info_outline),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}

class _InlineSecurityNotice extends StatelessWidget {
  const _InlineSecurityNotice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
