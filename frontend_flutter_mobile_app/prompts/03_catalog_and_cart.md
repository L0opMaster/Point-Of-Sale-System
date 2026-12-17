# Stage 03: Catalog and cart

Follow `00_README_RULES.md`. Goal: browse products, search, and build a cart on a phone.

## Read first
- `frontend-flutter-pos/lib/features/pos/screens/pos_screen.dart` (grep for the product grid and search parts), `widgets/product_card.dart`, `widgets/category_tabs.dart`, `widgets/cart_panel.dart`, `widgets/cart_items_list.dart`, `providers/cart_provider.dart`, `providers/product_provider.dart`.

## Do
1. Copy providers, models and services for products, categories, cart, modifiers (no UI yet) and fix imports.
2. Phone Register page: category chips on top, search box, product grid of 2 columns, a floating cart bar at the bottom ("3 items, 12,000" tap to open).
3. Cart page or bottom sheet: change quantity, remove, note, discount button (can be a placeholder), modifier sheet (`product_modifier_sheet.dart`, adapt for phone width).
4. Barcode scan button using `mobile_scanner` (see `phone_scanner_receiver_button.dart` and `pairing_qr_scan_screen.dart` for the existing pattern).
5. Show product images with `cached_network_image`; no image shows the default icon.

## Done when
- Products load from the backend in both languages and show Khmer text correctly.
- Add, change and remove items works; totals match the desktop POS for the same items.
- Scanning a barcode adds the product.
- analyze has no errors.

Keep the item name rule from the desktop app: both name fields are always filled; show the field for the current language as stored. Do not invent fallbacks.
