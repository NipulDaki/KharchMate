import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kharch_mate/enum/payment_mode.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';
import 'package:kharch_mate/services/sms_draft_service.dart';
import 'package:kharch_mate/services/sms_transaction_parser.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const parser = SmsTransactionParser();

  group('SmsTransactionParser', () {
    test('parses UPI debit SMS and generates quick-confirm headline', () {
      final draft = parser.parse(
        id: '101',
        sender: 'HDFCBK',
        body:
            'Rs 450.00 debited from A/c **1234 via UPI to SWIGGY on 30-12-26. Ref 123456.',
      );

      expect(draft, isNotNull);
      expect(draft!.amount, equals(450.0));
      expect(draft.type, equals(TransactionType.expense));
      expect(draft.paymentMode, equals(PaymentMode.upi));
      expect(draft.merchant, equals('SWIGGY'));
      expect(draft.headline, equals('Log ₹450 UPI expense?'));
    });

    test('parses Card spend SMS with comma-formatted amount', () {
      final draft = parser.parse(
        id: '102',
        sender: 'ICICIB',
        body:
            'INR 1,249.50 spent on Credit Card XX5678 at AMAZON PAY on 30-Dec.',
      );

      expect(draft, isNotNull);
      expect(draft!.amount, equals(1249.50));
      expect(draft.type, equals(TransactionType.expense));
      expect(draft.paymentMode, equals(PaymentMode.card));
      expect(draft.merchant, equals('AMAZON PAY'));
      expect(draft.headline, equals('Log ₹1249.50 Card expense?'));
    });

    test('parses Bank credit SMS as income', () {
      final draft = parser.parse(
        id: '103',
        sender: 'SBIINB',
        body: 'Your A/c XX9012 is credited with Rs.25,000.00 by NEFT.',
      );

      expect(draft, isNotNull);
      expect(draft!.amount, equals(25000.0));
      expect(draft.type, equals(TransactionType.income));
      expect(draft.paymentMode, equals(PaymentMode.bank));
      expect(draft.headline, equals('Log ₹25000 Bank income?'));
    });

    test('ignores OTP, failed, and promotional messages', () {
      expect(
        parser.parse(
          id: '201',
          body: '482910 is your OTP for Rs 450 transaction. Do not share.',
        ),
        isNull,
      );
      expect(
        parser.parse(
          id: '202',
          body: 'UPI transaction of Rs 450 to Zomato failed due to timeout.',
        ),
        isNull,
      );
      expect(
        parser.parse(
          id: '203',
          body: 'Pre-approved loan of Rs 50,000! Apply now.',
        ),
        isNull,
      );
    });
  });

  group('SmsDraftService', () {
    const channel = MethodChannel('com.nipuldaki.kharchamate/sms_reader');

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('defaults to disabled and fetches drafts only when enabled', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'requestSmsPermission':
          case 'hasSmsPermission':
            return true;
          case 'getRecentSms':
            return [
              {
                'id': 'sms_1',
                'address': 'HDFCBK',
                'body': 'Rs 450 debited via UPI to Swiggy on 30-12-26.',
                'date': 1767072000000,
              },
              {
                'id': 'sms_2',
                'address': 'HDFCBK',
                'body': '123456 is your OTP for Rs 450.',
                'date': 1767072000000,
              },
            ];
          default:
            return null;
        }
      });

      final storage = SecureStorageService();
      final service = SmsDraftService(
        storageService: storage,
        isAndroidOverride: true,
      );
      await service.init();

      expect(service.isEnabled, isFalse);
      expect(await service.fetchPendingDrafts(), isEmpty);

      final enabled = await service.setEnabled(true);
      expect(enabled, isTrue);
      expect(service.isEnabled, isTrue);

      final drafts = await service.fetchPendingDrafts();
      expect(drafts, hasLength(1));
      expect(drafts.first.headline, equals('Log ₹450 UPI expense?'));

      await service.markDraftHandled('sms_1');
      expect(await service.fetchPendingDrafts(), isEmpty);
    });
  });
}
