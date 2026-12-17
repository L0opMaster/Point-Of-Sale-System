import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/device_register_context.dart';
import '../providers/device_register_provider.dart';
import '../providers/me_provider.dart';
import '../providers/my_stores_provider.dart';
import '../providers/store_context_provider.dart';
import '../utils/l10n_extensions.dart';

/// Read-only "where am I" label for the app bar: "[Store] • [Register]", or "[Store] • No Register" on a device that is not bound.
///
/// The store is the one the app is working in ([activeStoreIdProvider]: the owner's switcher choice, else the device's store); the
/// register is the one this device is bound to. When an owner looks at a store other than the device's, the register is followed by
/// the store it belongs to, so the label never suggests the register is in the store being viewed. While the device context is still
/// loading (or could not be read) only the store is shown: "No Register" is said only when the backend said the device has none.
/// Draws nothing when neither is known.
class StoreRegisterBadge extends ConsumerWidget {
  const StoreRegisterBadge({super.key, this.foreground});

  /// Text/icon colour; defaults to the surrounding [IconTheme] (white on the POS app bar).
  final Color? foreground;

  /// The label for [activeStoreId] / [activeStoreName] on a device with [device] (null = not known yet); null when there is nothing to say.
  static String? labelFor({
    required final int? activeStoreId,
    required final String? activeStoreName,
    required final DeviceRegisterContext? device,
    required final String noRegister,
    final bool showNoRegister = true,
    final bool showStoreName = true,
  }) {
    final deviceStore = _clean(device?.storeName);
    // The device's store is the active one when nothing else is chosen, or when the switcher points at it.
    final onDeviceStore = activeStoreId == null || activeStoreId == device?.storeId;
    final store = showStoreName ? (_clean(activeStoreName) ?? (onDeviceStore ? deviceStore : null)) : null;

    String? register;
    if (device != null) {
      if (device.deviceBound) {
        register = _clean(device.registerName) ?? _clean(device.registerLabel);
        if (showStoreName && register != null && !onDeviceStore && deviceStore != null) {
          register = '$register ($deviceStore)';
        }
      } else if (showNoRegister && device.requireRegisterBinding) {
        register = noRegister;
      }
    }
    if (store == null) return register;
    return register == null ? store : '$store • $register';
  }

  static String? _clean(final String? text) {
    final trimmed = text?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final activeId = ref.watch(activeStoreIdProvider);
    final stores = ref.watch(myStoresProvider).valueOrNull;
    final device = ref.watch(deviceRegisterProvider).valueOrNull;
    final requireBinding = ref.watch(deviceControlPolicyProvider.select((p) => p.requireDeviceRegisterBinding));
    String? activeName;
    for (final s in stores ?? const []) {
      if (s.id == activeId) activeName = s.name;
    }
    final label = labelFor(
      activeStoreId: activeId,
      activeStoreName: activeName,
      device: device,
      noRegister: context.l10n.storeRegisterBadgeNoRegister,
      showNoRegister: requireBinding,
      showStoreName: stores == null || stores.length > 1,
    );
    if (label == null) return const SizedBox.shrink();
    final color = (foreground ?? IconTheme.of(context).color ?? Colors.white).withValues(alpha: 0.85);
    final tid = _clean(device?.terminalId);
    final tooltipMessage = tid != null ? '$label\nDevice ID: $tid' : label;
    return Tooltip(
      message: tooltipMessage,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: ConstrainedBox(
          // fixed-size actions sit beside it: never let the label take more than a fifth of a narrow bar
          constraints: BoxConstraints(maxWidth: math.min(240, MediaQuery.sizeOf(context).width * 0.2)),
          child: Row(
            key: const ValueKey('store-register-badge'),
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.storefront_outlined, size: 14, color: color),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
