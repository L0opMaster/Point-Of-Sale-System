# Stage 10: Items, categories, modifiers, units

Follow `00_README_RULES.md`. Goal: product management on phone, including image upload.

## Read first
- `item_management_screen.dart` (about 2000 lines: read by section with grep), `category_management_screen.dart`, `create_modifier.dart`, `modifier_management.dart`, `modifier_product_assignment_screen.dart`, `unit_management_screen.dart`.

## Do
1. Port each to phone layouts: list + search + form page.
2. Product form: both name fields (English and Khmer), price, SKU/barcode with Generate buttons, image URL plus upload from gallery (`POST /api/media/upload`), tracking and tax switches.
3. Use `image_picker`; request camera/gallery permission properly on Android and iOS (add `NSPhotoLibraryUsageDescription`).

## Done when
- Create a product with an image and see it on the Register page.
- Categories, modifiers and units can be managed.
- analyze has no errors.

