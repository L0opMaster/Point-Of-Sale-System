# Stage 11: Inventory

Follow `00_README_RULES.md`. Goal: inventory screens on phone.

## Read first
- `features/inventory/screens/*` (13 files; do one at a time) and `features/inventory/{models,services,providers}`.

## Do
Copy models, services, providers. Port the hub and each screen to a phone layout: purchase orders, suppliers, transfer orders, stock adjustments, counts, productions, history, valuation, recipes. Forms with many rows use a list of cards, not wide tables. Do about 3 screens, then update PROGRESS.md; if not finished, mark PARTIAL and list the screens left.

## Done when
- All inventory screens open, load and save against the backend (or are listed as left in PROGRESS.md).
- analyze has no errors.

