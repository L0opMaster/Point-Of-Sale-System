-- V222: Flexible POS Device & Register Policy overrides (Super Admin controlled)
-- NULL (default): Inherit environment config (preserving existing strict/dev defaults until toggled).
-- require_device_register_binding: 1 = POS must bind to a register; 0 = Zero-Setup Easy Mode (POS & Shifts work without binding).
-- show_pos_device_controls:        1 = Show Register & POS Device / Devices menus in POS; 0 = Hide device/register UI in POS.
-- require_device_secret:           1 = New devices must enroll with a 10-char code; 0 = Sign in seamlessly with terminalId.

ALTER TABLE business_settings
    ADD COLUMN require_device_register_binding TINYINT(1) NULL DEFAULT NULL,
    ADD COLUMN show_pos_device_controls TINYINT(1) NULL DEFAULT NULL,
    ADD COLUMN require_device_secret TINYINT(1) NULL DEFAULT NULL;
