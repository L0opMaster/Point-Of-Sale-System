# Stage 06: Receipts list and reprint screen

Follow `00_README_RULES.md`. Goal: view past receipts and open a receipt detail (no printing yet).

## Read first
- `features/pos/screens/receipts_screen.dart`, `widgets/receipt_preview_screen.dart`, `widgets/receipt_paper_view.dart` (read the public class only), `providers/receipt_provider.dart`.

## Do
1. Copy the receipt models, services, provider.
2. Phone Receipts tab: list with search/date filter, tap to open a detail page that shows `ReceiptPaperView` scaled to the phone width.
3. Refund menu and void as in the desktop app, if present.
4. Leave Print and Reprint buttons visible but disabled with a TODO; stage 08 wires them.

## Done when
- Receipts list and detail show correctly, Khmer included.
- analyze has no errors.

