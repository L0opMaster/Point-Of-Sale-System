import 'package:flutter/material.dart';

import '../../../l10n/generated/app_localizations.dart';

enum PaymentMethod {
  cash,
  card,
  aba,
  khqr,
  bankTransfer,
  wing,
  acleda,
  trueMoney,
  check,
  other,
}

extension PaymentMethodX on PaymentMethod {
  String label(AppLocalizations l10n) {
    switch (this) {
      case PaymentMethod.cash:
        return l10n.cartCash;
      case PaymentMethod.card:
        return l10n.cartCard;
      case PaymentMethod.aba:
        return l10n.paymentScreenMethodAba;
      case PaymentMethod.khqr:
        return l10n.cartKhqr;
      case PaymentMethod.bankTransfer:
        return l10n.paymentScreenMethodBankTransfer;
      case PaymentMethod.wing:
        return l10n.paymentScreenMethodWing;
      case PaymentMethod.acleda:
        return l10n.paymentScreenMethodAcleda;
      case PaymentMethod.trueMoney:
        return 'TrueMoney';
      case PaymentMethod.check:
        return l10n.paymentScreenMethodCheck;
      case PaymentMethod.other:
        return l10n.paymentScreenMethodOther;
    }
  }

  String get code {
    switch (this) {
      case PaymentMethod.cash:
        return 'CASH';
      case PaymentMethod.card:
        return 'CARD';
      case PaymentMethod.aba:
        return 'ABA';
      case PaymentMethod.khqr:
        return 'KHQR';
      case PaymentMethod.bankTransfer:
        return 'BANK_TRANSFER';
      case PaymentMethod.wing:
        return 'WING';
      case PaymentMethod.acleda:
        return 'ACLEDA';
      case PaymentMethod.trueMoney:
        return 'TRUE_MONEY';
      case PaymentMethod.check:
        return 'CHECK';
      case PaymentMethod.other:
        return 'OTHER';
    }
  }

  IconData get icon {
    switch (this) {
      case PaymentMethod.cash:
        return Icons.money;
      case PaymentMethod.card:
        return Icons.credit_card;
      case PaymentMethod.aba:
        return Icons.phone_android;
      case PaymentMethod.khqr:
        return Icons.qr_code;
      case PaymentMethod.bankTransfer:
        return Icons.account_balance;
      case PaymentMethod.wing:
        return Icons.phone_iphone;
      case PaymentMethod.acleda:
        return Icons.account_balance;
      case PaymentMethod.trueMoney:
        return Icons.account_balance_wallet;
      case PaymentMethod.check:
        return Icons.receipt;
      case PaymentMethod.other:
        return Icons.payment;
    }
  }

  Color get color {
    switch (this) {
      case PaymentMethod.cash:
        return const Color(0xFF4CAF50);
      case PaymentMethod.card:
        return const Color(0xFF2196F3);
      case PaymentMethod.aba:
        return const Color(0xFFE91E63);
      case PaymentMethod.khqr:
        return const Color(0xFF9C27B0);
      case PaymentMethod.bankTransfer:
        return const Color(0xFF607D8B);
      case PaymentMethod.wing:
        return const Color(0xFFFF5722);
      case PaymentMethod.acleda:
        return const Color(0xFF795548);
      case PaymentMethod.trueMoney:
        return const Color(0xFFFF6D00);
      case PaymentMethod.check:
        return const Color(0xFFFF9800);
      case PaymentMethod.other:
        return const Color(0xFF9E9E9E);
    }
  }

  static PaymentMethod fromCode(String code) {
    switch (code.toUpperCase()) {
      case 'CASH':
        return PaymentMethod.cash;
      case 'CARD':
        return PaymentMethod.card;
      case 'ABA':
        return PaymentMethod.aba;
      case 'KHQR':
        return PaymentMethod.khqr;
      case 'BANK_TRANSFER':
        return PaymentMethod.bankTransfer;
      case 'WING':
        return PaymentMethod.wing;
      case 'ACLEDA':
        return PaymentMethod.acleda;
      case 'TRUE_MONEY':
        return PaymentMethod.trueMoney;
      case 'CHECK':
        return PaymentMethod.check;
      default:
        return PaymentMethod.other;
    }
  }
}
