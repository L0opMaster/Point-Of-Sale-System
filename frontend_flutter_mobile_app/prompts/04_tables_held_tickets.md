# Stage 04: Tables, held tickets, dining sessions

Follow `00_README_RULES.md`. Goal: dine-in flow: pick a table, hold tickets, see table sessions.

## Read first
- `features/pos/screens/table_selection_screen.dart`, `open_ticket_page.dart`, `widgets/held_tickets_dialog.dart`, `widgets/dining_session_ticket_card.dart`, `providers/held_ticket_provider.dart`, `providers/dining_session_provider.dart`, `table_provider.dart`. Grep and read only the relevant parts.

## Do
1. Copy models, services and providers for tables, held tickets, dining sessions.
2. Phone screens: table picker (grid), "Hold" action from the cart, Held Tickets as a full page (not a dialog) with table sessions and individual tickets.
3. Include the existing behaviour: Pay Bill, Credit, Move Table, Print Bill buttons (printing buttons can be wired in stage 08; leave a TODO), the SESSION and UNPAID badges.
4. The "Send to Kitchen" switch lives in Settings. Read `kitchenSendEnabledProvider` in `settings_service.dart`: default is off; when off, hide the Send to Kitchen buttons and the NEW badge.
5. Live updates: connect the `/ws/qr-orders` WebSocket (see `qr_order_events_provider.dart`) and show the new-order notification and chime.

## Done when
- A table can be chosen, an order held, resumed and shown under its table session.
- The kitchen switch hides/shows the buttons and the NEW badge correctly.
- analyze has no errors.

