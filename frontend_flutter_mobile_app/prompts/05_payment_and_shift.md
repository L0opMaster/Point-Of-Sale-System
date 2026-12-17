# Stage 05: Payment and shift

Follow `00_README_RULES.md`. Goal: take payment and open/close shifts.

## Read first
- `features/pos/screens/payment_screen.dart` (long: grep for sections), `shift_screen.dart`, `shift_history_screen.dart`, `providers/shift_provider.dart`, `core/utils/tax_calculator.dart`, `money.dart`.

## Do
1. Port payment to a phone layout: total at top, payment method chips, cash tendered with quick-amount buttons, change due, KHR/USD handling as the desktop app does, Charge button.
2. Include discount, tax mode and loyalty reward use exactly as the desktop app computes them. Reuse `tax_calculator.dart`; do not rewrite maths.
3. Port shift open/close and shift history. Respect the "require shift for sales" setting.
4. After payment, go to a receipt result page (print buttons wired in stage 08).

## Done when
- A cash sale and a card sale complete against the backend; totals, tax and change match the desktop POS for the same cart.
- Shift open/close works and blocks sales when required.
- analyze has no errors.

