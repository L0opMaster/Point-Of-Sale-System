import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/device_status_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/widgets/language_switch.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/kitchen_ticket.dart';
import '../providers/kitchen_ticket_events_provider.dart';
import '../providers/kitchen_tickets_provider.dart';
import '../services/kitchen_ticket_events_client.dart';
import '../services/printing/kitchen_ticket_escpos_builder.dart';
import '../services/printing/kitchen_ticket_pdf_service.dart';
import '../services/printing/kitchen_ticket_printer_service.dart';
import '../services/printing/printer_profile.dart';
import '../widgets/kitchen_status_column.dart';
import 'account_settings_screen.dart';
import 'kitchen_printer_settings_screen.dart';

/// Kitchen Display screen: three status columns (WAITING / COOKING /
/// FINISHED), all live — driven by `waitingTicketsProvider`/
/// `cookingTicketsProvider`/`finishedTicketsProvider`, fed by
/// `KITCHEN_TICKET_CREATED`/`KITCHEN_STATUS_CHANGED` events received over
/// the backend's existing `/ws/qr-orders` feed (see
/// `kitchen_ticket_events_client.dart` and `kitchen_tickets_provider.dart`).
/// "Start Cooking" on a WAITING card moves it to COOKING; "Finish" on a
/// COOKING card moves it to FINISHED. FINISHED cards have no further kitchen
/// action — delivery confirmation (CUSTOMER_RECEIVED) is the Waiter app's
/// job, never shown or triggered here (see `KitchenTicket.status`'s doc
/// comment). "Print Ticket" is available on every card, independent of
/// status — a Khmer-safe manual print (see `kitchen_ticket_pdf_service.dart`)
/// is the only way a ticket ever gets printed; nothing prints automatically.
class KitchenDisplayScreen extends ConsumerWidget {
  const KitchenDisplayScreen({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final l10n = AppLocalizations.of(context);
    // Zero-execution gate: when SUPER_ADMIN disables KITCHEN_DISPLAY, do not fetch tickets or open WebSockets.
    if (!(user?.hasModule(ModuleKeys.kitchenDisplay) ?? true)) {
      return Scaffold(
        appBar: AppBar(
          title: Text(l10n.appTitle),
          actions: [
            IconButton(
              icon: const Icon(Icons.logout),
              tooltip: l10n.kitchenLogout,
              onPressed: () => ref.read(authProvider.notifier).logout(),
            ),
          ],
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.extension_off_outlined, size: 56),
                const SizedBox(height: 16),
                Text(
                  l10n.kitchenModuleDisabledTitle,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.kitchenModuleDisabledBody,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: () => ref.read(authProvider.notifier).refreshMe(),
                  icon: const Icon(Icons.refresh),
                  label: Text(l10n.kitchenRefreshStatus),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final waitingTickets = ref.watch(waitingTicketsProvider);
    final cookingTickets = ref.watch(cookingTicketsProvider);
    final finishedTickets = ref.watch(finishedTicketsProvider);
    final connectionState = ref.watch(kitchenTicketEventsProvider);
    final syncError = ref.watch(kitchenSyncErrorProvider);
    final cancelledTicket = ref.watch(lastCancelledTicketProvider);
    final muted = ref.watch(kitchenSoundMutedProvider);
    final storeName = ref.watch(
      deviceAssignmentProvider.select((v) => v.valueOrNull?.storeName),
    );
    final language = ref.watch(appLanguageProvider);
    final bool isConnected =
        connectionState == KitchenTicketEventsConnectionState.connected;
    final bool canOperate = PermissionNames.holdsAny(
      user?.permissions,
      const [PermissionNames.diningKitchenOperate, 'KITCHEN_OPERATE'],
    );

    ref.listen<KitchenTicket?>(lastCancelledTicketProvider, (prev, next) {
      if (next != null && next != prev && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Theme.of(context).colorScheme.error,
            content: Text(
              l10n.kitchenOrderCancelled(next.saleNumber),
              style: TextStyle(color: Theme.of(context).colorScheme.onError),
            ),
          ),
        );
      }
    });

    Future<void> printTicket(final KitchenTicket ticket) async {
      try {
        final printerService = ref.read(kitchenTicketPrinterServiceProvider);
        final config = await printerService.loadConfig();
        if (!context.mounted) return;
        if (config.transportType != PrinterTransportType.pdfDriver) {
          final needsBitmap = language == AppLanguage.km ||
              KitchenTicketEscPosBuilder.ticketHasNonAscii(ticket);
          final bitmap = needsBitmap
              ? await ref
                  .read(kitchenTicketPdfServiceProvider)
                  .renderBitmapImage(
                    context,
                    ticket,
                    language: language,
                    l10n: l10n,
                  )
              : null;
          await printerService.printTicket(
            ticket,
            config,
            bitmapImage: bitmap,
          );
          return;
        }
        final pdfBytes = await ref.read(kitchenTicketPdfServiceProvider).buildPdf(
              context,
              ticket,
              language: language,
              l10n: l10n,
              paperSize: config.paperSize,
            );
        await ref.read(kitchenTicketPdfServiceProvider).printPdf(pdfBytes);
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Theme.of(context).colorScheme.error,
            content: Text(
              l10n.kitchenPrintFailed('$e'),
              style: TextStyle(color: Theme.of(context).colorScheme.onError),
            ),
          ),
        );
      }
    }

    final waitingColumn = KitchenStatusColumn(
      title: l10n.statusWaiting,
      color: Colors.orange.shade800,
      tickets: waitingTickets,
      language: language,
      onPrint: printTicket,
      action: canOperate
          ? KitchenTicketAction(
              label: l10n.actionStartCooking,
              icon: Icons.local_fire_department,
              onPressed: (final ticket) => ref
                  .read(kitchenTicketsProvider.notifier)
                  .startCooking(ticket.id),
            )
          : null,
    );

    final cookingColumn = KitchenStatusColumn(
      title: l10n.statusCooking,
      color: Colors.blue.shade700,
      tickets: cookingTickets,
      language: language,
      onPrint: printTicket,
      action: canOperate
          ? KitchenTicketAction(
              label: l10n.actionFinish,
              icon: Icons.check_circle,
              onPressed: (final ticket) =>
                  ref.read(kitchenTicketsProvider.notifier).finish(ticket.id),
            )
          : null,
    );

    final finishedColumn = KitchenStatusColumn(
      title: l10n.statusFinished,
      color: Colors.green.shade700,
      tickets: finishedTickets,
      language: language,
      onPrint: printTicket,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          (storeName != null && storeName.isNotEmpty)
              ? '${l10n.appTitle} — $storeName'
              : l10n.appTitle,
        ),
        actions: [
          Tooltip(
            message: isConnected
                ? l10n.kitchenLiveConnected
                : l10n.kitchenOfflineReconnecting,
            child: Semantics(
              label: isConnected
                  ? l10n.kitchenConnectedSemantic
                  : l10n.kitchenDisconnectedSemantic,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Center(
                  child: Icon(
                    Icons.circle,
                    size: 12,
                    color: isConnected ? Colors.green : Colors.red,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              muted ? Icons.volume_off_outlined : Icons.volume_up_outlined,
            ),
            tooltip: muted ? l10n.kitchenUnmuteSound : l10n.kitchenMuteSound,
            onPressed: () =>
                ref.read(kitchenSoundMutedProvider.notifier).state = !muted,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l10n.kitchenRefreshTooltip,
            onPressed: () {
              if (!isConnected) {
                unawaited(
                  ref.read(kitchenTicketEventsProvider.notifier).connect(),
                );
              }
              unawaited(ref.read(kitchenTicketsProvider.notifier).refresh());
            },
          ),
          const LanguageSwitch(),
          if (user != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Center(
                  child: Text(user.fullName, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: l10n.kitchenPrinterSettings,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const KitchenPrinterSettingsScreen(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: l10n.kitchenAccountSettings,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AccountSettingsScreen(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: l10n.kitchenLogout,
            onPressed: () => ref.read(authProvider.notifier).logout(),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!isConnected)
            Container(
              width: double.infinity,
              color: Colors.orange.shade800,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
              child: Text(
                l10n.kitchenOfflineBanner,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
          if (syncError != null)
            Container(
              width: double.infinity,
              color: Colors.amber.shade800,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
              child: Text(
                l10n.kitchenSyncErrorBanner,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
          if (cancelledTicket != null)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.error,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.kitchenOrderCancelled(cancelledTicket.saleNumber),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onError,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        ref.read(lastCancelledTicketProvider.notifier).state =
                            null,
                    child: Text(
                      l10n.kitchenDismiss,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onError,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 680) {
                  return DefaultTabController(
                    length: 3,
                    child: Column(
                      children: [
                        TabBar(
                          tabs: [
                            Tab(text: '${l10n.statusWaiting} (${waitingTickets.length})'),
                            Tab(text: '${l10n.statusCooking} (${cookingTickets.length})'),
                            Tab(text: '${l10n.statusFinished} (${finishedTickets.length})'),
                          ],
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: TabBarView(
                              children: [
                                waitingColumn,
                                cookingColumn,
                                finishedColumn,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: waitingColumn),
                      const SizedBox(width: 20),
                      Expanded(child: cookingColumn),
                      const SizedBox(width: 20),
                      Expanded(child: finishedColumn),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
