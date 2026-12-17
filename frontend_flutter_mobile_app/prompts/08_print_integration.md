# Stage 08: Print integration

Follow `00_README_RULES.md`. Goal: every print button prints through the right path.

## Read first
- `features/pos/services/print_service.dart` (grep for `printReceipt`, `printBill`, `printTicketSlip`, `printWaitingNumberTicket`; read only those methods) and `ThermalPrinterService`.

## Do
1. Wire Print/Reprint on the receipt page and after payment (auto print setting).
2. Wire Print Bill on held tickets and table sessions, per-ticket print on order chips, and single-item "fire to kitchen" slips. Ticket slips always use the image path.
3. Wire waiting-number tickets if present in the desktop app.
4. Show a clear error message for: printer not set, Bluetooth permission denied, printer off or out of range, Wi-Fi unreachable. Never fail silently.
5. Add one widget test that builds a ticket slip in English and in Khmer and checks the Qty column is in the output.

## Done when
- All print buttons call the service and show success/failure.
- The two tests pass.
- If a printer is available: print an English slip, a Khmer slip, a receipt on 58mm and 80mm, over Bluetooth and over Wi-Fi, and record the results and model in PROGRESS.md. If not, write "untested on hardware".

