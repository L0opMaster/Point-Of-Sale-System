import 'package:flutter/material.dart';

import '../config/pos_theme.dart';

/// Button overlay that shows [base] as a visible tint on hover/focus/press.
///
/// Material's own default derives the overlay from the button's *foreground*
/// color, which for this app's neutral-text buttons is a barely-visible grey.
/// Pass the main color for a normal button, or black for one that is already
/// a solid main-color fill (a main-color tint would be invisible on itself).
WidgetStateProperty<Color?> mainColorOverlay(Color base) =>
    WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed)) {
        return base.withValues(alpha: 0.16);
      }
      if (states.contains(WidgetState.hovered)) {
        return base.withValues(alpha: 0.10);
      }
      if (states.contains(WidgetState.focused)) {
        return base.withValues(alpha: 0.12);
      }
      return null;
    });

/// Border that turns the main color on hover/press. [restColor] is the border
/// at rest; leave it null to fall back to the button's/theme's own resting
/// border instead.
WidgetStateProperty<BorderSide?> mainColorHoverSide([Color? restColor]) =>
    WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.pressed)) {
        return BorderSide(color: PosTheme.primaryGreen);
      }
      return restColor == null ? null : BorderSide(color: restColor);
    });
