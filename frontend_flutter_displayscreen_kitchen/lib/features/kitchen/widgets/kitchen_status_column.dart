import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/kitchen_ticket.dart';

/// A single action a ticket card can offer — "Start Cooking" on a WAITING
/// card, "Finish" on a COOKING card. Bundled as one value (rather than
/// separate `onStartCooking`/`onFinish` callbacks) so `KitchenStatusColumn`
/// and `_KitchenTicketCard` don't need to know which specific transition
/// they're rendering, just that at most one action applies per column.
class KitchenTicketAction {
  const KitchenTicketAction({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final Future<void> Function(KitchenTicket ticket) onPressed;
}

/// A single status column (WAITING / COOKING / FINISHED) on the kitchen
/// display board. Renders whatever tickets are passed in as cards, in a
/// large, touch-friendly layout meant to be read and tapped from a
/// distance on a kitchen wall/counter display.
///
/// [action], when provided, renders a button on each card — "Start
/// Cooking" for the WAITING column (moves WAITING -> COOKING), "Finish"
/// for the COOKING column (moves COOKING -> FINISHED). The FINISHED
/// column passes `null`: there is no further action for a finished
/// ticket on this board (delivery confirmation is the Waiter app's job,
/// never the Kitchen Display's — see `KitchenTicket.status`'s doc
/// comment).
class KitchenStatusColumn extends StatelessWidget {
  const KitchenStatusColumn({
    super.key,
    required this.title,
    required this.color,
    required this.tickets,
    required this.language,
    this.action,
    this.onPrint,
  });

  final String title;
  final Color color;
  final List<KitchenTicket> tickets;
  final AppLanguage language;
  final KitchenTicketAction? action;

  /// Renders a "Print Ticket" button on every card when provided — the
  /// Khmer-safe PDF print path (see `kitchen_ticket_pdf_service.dart`).
  /// This is the only way a ticket ever gets printed; nothing prints
  /// automatically on arrival (see `kitchen_tickets_provider.dart`).
  final Future<void> Function(KitchenTicket ticket)? onPrint;

  @override
  Widget build(final BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: color,
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              '$title (${tickets.length})',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 22,
                letterSpacing: 1,
              ),
            ),
          ),
          Expanded(
            child: tickets.isEmpty
                ? Center(
                    child: Text(
                      l10n.ticketNoTickets,
                      style: TextStyle(
                        fontSize: 16,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: tickets.length,
                    separatorBuilder: (final _, final _) =>
                        const SizedBox(height: 16),
                    itemBuilder: (final context, final index) =>
                        _KitchenTicketCard(
                      key: ValueKey(tickets[index].id),
                      ticket: tickets[index],
                      accentColor: color,
                      language: language,
                      action: action,
                      onPrint: onPrint,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _KitchenTicketCard extends StatefulWidget {
  const _KitchenTicketCard({
    super.key,
    required this.ticket,
    required this.accentColor,
    required this.language,
    required this.action,
    required this.onPrint,
  });

  final KitchenTicket ticket;
  final Color accentColor;
  final AppLanguage language;
  final KitchenTicketAction? action;
  final Future<void> Function(KitchenTicket ticket)? onPrint;

  @override
  State<_KitchenTicketCard> createState() => _KitchenTicketCardState();
}

class _KitchenTicketCardState extends State<_KitchenTicketCard> {
  bool _isRunningAction = false;
  bool _isPrinting = false;
  Timer? _ageTimer;

  @override
  void initState() {
    super.initState();
    if (widget.ticket.status == 'WAITING' ||
        widget.ticket.status == 'COOKING') {
      _ageTimer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _ageTimer?.cancel();
    super.dispose();
  }

  int? _elapsedMinutes(final String? iso) {
    if (iso == null) return null;
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return null;
    final mins = DateTime.now().difference(parsed.toLocal()).inMinutes;
    return mins < 0 ? 0 : mins;
  }

  Future<void> _handleAction() async {
    final action = widget.action;
    if (action == null || _isRunningAction) return;
    setState(() => _isRunningAction = true);
    try {
      await action.onPressed(widget.ticket);
    } catch (error) {
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.kitchenActionFailed(action.label, '$error')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isRunningAction = false);
    }
  }

  Future<void> _handlePrint() async {
    final onPrint = widget.onPrint;
    if (onPrint == null || _isPrinting) return;
    setState(() => _isPrinting = true);
    try {
      await onPrint(widget.ticket);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }

  String? _formatTime(final String? iso) {
    if (iso == null) return null;
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return null;
    final local = parsed.toLocal();
    String two(final int v) => v.toString().padLeft(2, '0');
    return '${two(local.hour)}:${two(local.minute)}';
  }

  /// Below this card width (the three columns squeezed side by side on a small
  /// window or a phone) the card switches to a compact form: tighter padding
  /// and icon-only buttons. A button with an icon AND a label needs ~120px
  /// even with its text wrapped, so it can't be made to fit a narrower card.
  static const double _compactCardWidth = 160;

  @override
  Widget build(final BuildContext context) {
    final ticket = widget.ticket;
    final action = widget.action;
    final l10n = AppLocalizations.of(context);
    final time = _formatTime(ticket.createdAt);
    final elapsedMins = (ticket.status == 'WAITING' ||
            ticket.status == 'COOKING')
        ? _elapsedMinutes(ticket.createdAt)
        : null;
    final Color? urgencyColor = elapsedMins == null
        ? null
        : elapsedMins >= 20
            ? Theme.of(context).colorScheme.error
            : elapsedMins >= 10
                ? Colors.orange.shade800
                : null;

    return LayoutBuilder(
      builder: (final context, final constraints) {
        final compact = constraints.maxWidth < _compactCardWidth;
        return Container(
          decoration: BoxDecoration(
            border: Border.all(color: widget.accentColor.withValues(alpha: 0.4), width: 1.5),
            borderRadius: BorderRadius.circular(12),
          ),
          padding: EdgeInsets.all(compact ? 10 : 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // A Wrap, not a Row: on a narrow card the ticket number kept its
              // full width and starved the table name (one letter per line)
              // and overflowed. Here both stay on one line (name left, number
              // right) when they fit, and the number drops to its own line
              // when they don't.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 2,
                children: [
                  Text(
                    ticket.tableNumber != null
                        ? l10n.ticketTable(ticket.tableNumber!)
                        : (ticket.waitingNumber != null &&
                                ticket.waitingNumber!.isNotEmpty
                            ? l10n.kitchenQueueNumber(ticket.waitingNumber!)
                            : l10n.ticketTakeaway),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                    ),
                  ),
                  Text(
                    '#${ticket.saleNumber}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
              if (time != null) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(Icons.access_time,
                        size: 16,
                        color: urgencyColor ??
                            Theme.of(context).colorScheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    // Flexible so the time can shrink instead of overflowing.
                    Flexible(
                      child: Text(
                        elapsedMins != null ? '$time (${elapsedMins}m)' : time,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              urgencyColor != null ? FontWeight.w700 : null,
                          color: urgencyColor ??
                              Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const Divider(height: 20),
              for (final line in ticket.lines)
                _KitchenTicketLineRow(line: line, language: widget.language, l10n: l10n),
              if (action != null || widget.onPrint != null) ...[
                const SizedBox(height: 12),
                // An OverflowBar, not a Row: the buttons sit side by side while
                // they fit at their natural width, and stack one above the
                // other when the card is too narrow for both. In a Row the
                // action button was squeezed until its label broke ("F i") and
                // the two still overflowed the card.
                OverflowBar(
                  alignment: MainAxisAlignment.start,
                  spacing: 8,
                  overflowSpacing: 8,
                  overflowAlignment: OverflowBarAlignment.start,
                  children: [
                    if (action != null)
                      _buildActionButton(action, compact: compact),
                    if (widget.onPrint != null)
                      _buildPrintButton(l10n, compact: compact),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildActionButton(final KitchenTicketAction action,
      {required final bool compact}) {
    final Widget icon = _isRunningAction
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(action.icon, size: 22);
    final VoidCallback? onPressed = _isRunningAction ? null : _handleAction;
    return SizedBox(
      height: 52,
      child: compact
          // Icon only — the label is the tooltip (and the screen-reader name).
          ? Tooltip(
              message: action.label,
              child: FilledButton(onPressed: onPressed, child: icon),
            )
          : FilledButton.icon(
              onPressed: onPressed,
              icon: icon,
              label: Text(
                action.label,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
    );
  }

  Widget _buildPrintButton(final AppLocalizations l10n,
      {required final bool compact}) {
    final Widget icon = _isPrinting
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.print, size: 22);
    final VoidCallback? onPressed = _isPrinting ? null : _handlePrint;
    return SizedBox(
      height: 52,
      child: compact
          ? Tooltip(
              message: l10n.kitchenPrintTicket,
              child: OutlinedButton(onPressed: onPressed, child: icon),
            )
          : OutlinedButton.icon(
              onPressed: onPressed,
              icon: icon,
              label: Text(l10n.kitchenPrintTicket),
            ),
    );
  }
}

class _KitchenTicketLineRow extends StatelessWidget {
  const _KitchenTicketLineRow({
    required this.line,
    required this.language,
    required this.l10n,
  });

  final KitchenTicketLine line;
  final AppLanguage language;
  final AppLocalizations l10n;

  @override
  Widget build(final BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            child: Text(
              l10n.ticketQuantityShort(_formatQuantity(line.quantity)),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.localizedName(language),
                  style: const TextStyle(fontSize: 18),
                ),
                if (line.modifierSummary != null &&
                    line.modifierSummary!.isNotEmpty)
                  Text(
                    line.modifierSummary!,
                    style: TextStyle(
                      fontSize: 14,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (line.note != null && line.note!.isNotEmpty)
                  Text(
                    '${l10n.ticketNote}: ${line.note}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _formatQuantity(final double quantity) {
  return quantity == quantity.roundToDouble()
      ? quantity.toStringAsFixed(0)
      : quantity.toString();
}
