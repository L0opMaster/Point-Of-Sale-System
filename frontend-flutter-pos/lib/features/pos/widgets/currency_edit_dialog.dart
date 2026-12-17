import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/dialog_header.dart';

/// What the currency dialog hands back when the user taps Save.
class CurrencyEdit {
  const CurrencyEdit({required this.name, required this.symbol, required this.rateText});

  final String name;
  final String symbol;

  /// The exchange rate as typed (units of the currency per 1 USD). When the user may not change rates it is the currency's own rate, unchanged.
  final String rateText;
}

/// Edits a currency's name, symbol and exchange rate (`PUT /api/settings/currencies/{id}`).
///
/// The exchange rate is a separate right (`SETTINGS_CURRENCIES_RATE_MANAGE`): without it the rate field is
/// read-only and says so, while the name and symbol stay editable - the server refuses a changed rate from a caller who lacks the right.
class CurrencyEditDialog extends StatefulWidget {
  const CurrencyEditDialog({super.key, required this.currency, required this.canEditRate});

  final Map<String, dynamic> currency;
  final bool canEditRate;

  @override
  State<CurrencyEditDialog> createState() => _CurrencyEditDialogState();
}

class _CurrencyEditDialogState extends State<CurrencyEditDialog> {
  late final TextEditingController _nameCtl = TextEditingController(text: '${widget.currency['name'] ?? ''}');
  late final TextEditingController _symbolCtl = TextEditingController(text: '${widget.currency['symbol'] ?? ''}');
  late final TextEditingController _rateCtl = TextEditingController(text: '${(widget.currency['exchangeRate'] as num?) ?? ''}');

  @override
  void dispose() {
    _nameCtl.dispose();
    _symbolCtl.dispose();
    _rateCtl.dispose();
    super.dispose();
  }

  Widget _field(final Key key, final TextEditingController controller, final String label,
      {final bool readOnly = false, final String? helper, final TextInputType? keyboardType, final List<TextInputFormatter>? formatters}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        key: key,
        controller: controller,
        readOnly: readOnly,
        enabled: !readOnly,
        keyboardType: keyboardType,
        inputFormatters: formatters,
        decoration: InputDecoration(labelText: label, helperText: helper),
      ),
    );
  }

  @override
  Widget build(final BuildContext context) {
    final l10n = context.l10n;
    return HeaderedAlertDialog(
      title: Text('${l10n.settingsCurrencies} — ${widget.currency['code']}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _field(const ValueKey('currency-name-field'), _nameCtl, l10n.commonName),
          _field(const ValueKey('currency-symbol-field'), _symbolCtl, l10n.settingsCurrencySymbol),
          _field(
            const ValueKey('currency-rate-field'),
            _rateCtl,
            l10n.settingsExchangeRatePerUsd,
            readOnly: !widget.canEditRate,
            helper: widget.canEditRate ? null : l10n.settingsNoPermissionToChange,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('currency-cancel'),
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.commonCancel),
        ),
        ElevatedButton(
          key: const ValueKey('currency-save'),
          onPressed: () => Navigator.pop(
            context,
            CurrencyEdit(name: _nameCtl.text.trim(), symbol: _symbolCtl.text.trim(), rateText: _rateCtl.text.trim()),
          ),
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}
