-- V206: retire the last broad legacy permissions, step 2 of 2 - the purge. Runs right after V205 gave every holder the granular equivalents.
--  * No guard accepts these names any more (same release), so their rows open nothing; deleting them also stops the role editor and the
--    per-user grants from handing them out ("Unknown permission").
--  * role_permissions and user_permissions reference permissions ON DELETE CASCADE (V1, V185), so every grant of these names goes with the
--    rows. role_permission_audit keeps permission names as text, so the audit history keeps them.
--  * CATEGORY_MANAGE never had a row of that name: an early seed stored it as 'PERM_CATEGORY_MANAGE', which became the authority
--    PERM_PERM_CATEGORY_MANAGE and so never matched any guard. That malformed row is deleted with the others; it opened nothing, so V205 maps
--    nothing for it.

DELETE FROM permissions
WHERE name IN ('PRODUCT_MANAGE', 'SUPPLIER_MANAGE', 'MODIFIER_MANAGE', 'TRANSFER_MANAGE', 'DISCOUNT_MANAGE', 'CATEGORY_MANAGE', 'PERM_CATEGORY_MANAGE',
               'INVENTORY_ADJUST');
