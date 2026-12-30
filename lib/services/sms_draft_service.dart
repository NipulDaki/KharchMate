import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';
import 'package:kharch_mate/services/sms_transaction_parser.dart';

/// Opt-in offline Android SMS draft service that reads local bank/UPI SMS
/// messages and surfaces quick-confirm transaction drafts.
class SmsDraftService extends ChangeNotifier {
  SmsDraftService({
    required this.storageService,
    SmsTransactionParser? parser,
    this.isAndroidOverride,
  }) : _parser = parser ?? const SmsTransactionParser();

  final SecureStorageService storageService;
  final SmsTransactionParser _parser;
  final bool? isAndroidOverride;

  static const MethodChannel _smsChannel = MethodChannel(
    'com.nipuldaki.kharchamate/sms_reader',
  );

  bool _isEnabled = false;
  final Set<String> _handledIds = <String>{};

  bool get isSupported => isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);
  bool get isEnabled => isSupported && _isEnabled;

  Future<void> init() async {
    _isEnabled =
        await storageService.getBool(SecureStorageService.keySmsDraftsEnabled) ??
        false;

    final rawIds = await storageService.getString(
      SecureStorageService.keySmsDraftsDismissedIds,
    );
    if (rawIds != null && rawIds.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawIds);
        if (decoded is List) {
          _handledIds
            ..clear()
            ..addAll(decoded.whereType<String>());
        }
      } catch (_) {}
    }
  }

  /// Enables or disables local SMS draft scanning. When enabling on Android,
  /// requests runtime `READ_SMS` permission first.
  Future<bool> setEnabled(bool enable) async {
    if (!isSupported) return false;

    if (!enable) {
      _isEnabled = false;
      await storageService.writeSecureData(
        SecureStorageService.keySmsDraftsEnabled,
        false,
      );
      notifyListeners();
      return true;
    }

    bool granted = false;
    try {
      granted =
          await _smsChannel.invokeMethod<bool>('requestSmsPermission') ?? false;
    } catch (_) {
      granted = false;
    }

    if (!granted) {
      _isEnabled = false;
      await storageService.writeSecureData(
        SecureStorageService.keySmsDraftsEnabled,
        false,
      );
      notifyListeners();
      return false;
    }

    _isEnabled = true;
    await storageService.writeSecureData(
      SecureStorageService.keySmsDraftsEnabled,
      true,
    );
    notifyListeners();
    return true;
  }

  /// Reads recent inbox SMS on Android and returns un-handled transaction drafts.
  Future<List<SmsTransactionDraft>> fetchPendingDrafts({
    int days = 7,
    int limit = 5,
  }) async {
    if (!isEnabled) return const [];

    try {
      final hasPermission =
          await _smsChannel.invokeMethod<bool>('hasSmsPermission') ?? false;
      if (!hasPermission) return const [];

      final rawList = await _smsChannel.invokeListMethod<dynamic>(
        'getRecentSms',
        {'days': days, 'limit': 40},
      );
      if (rawList == null || rawList.isEmpty) return const [];

      final drafts = <SmsTransactionDraft>[];
      for (final item in rawList) {
        if (item is! Map) continue;
        final id = (item['id'] ?? '').toString();
        final body = (item['body'] ?? '').toString();
        final sender = (item['address'] ?? '').toString();
        final timestampMs = item['date'] is int ? item['date'] as int : 0;

        if (id.isEmpty || _handledIds.contains(id)) continue;

        final draft = _parser.parse(
          id: id,
          body: body,
          sender: sender,
          date: timestampMs > 0
              ? DateTime.fromMillisecondsSinceEpoch(timestampMs)
              : DateTime.now(),
        );
        if (draft != null) {
          drafts.add(draft);
          if (drafts.length >= limit) break;
        }
      }
      return drafts;
    } catch (_) {
      return const [];
    }
  }

  /// Marks an SMS draft as logged or dismissed so it does not reappear.
  Future<void> markDraftHandled(String draftId) async {
    if (draftId.isEmpty) return;
    _handledIds.add(draftId);

    // Keep storage bounded to the 100 most recent handled IDs.
    final list = _handledIds.toList();
    if (list.length > 100) {
      _handledIds
        ..clear()
        ..addAll(list.sublist(list.length - 100));
    }

    await storageService.writeSecureData(
      SecureStorageService.keySmsDraftsDismissedIds,
      jsonEncode(_handledIds.toList()),
    );
    notifyListeners();
  }
}
