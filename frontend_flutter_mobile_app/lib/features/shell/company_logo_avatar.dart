import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/config/app_config.dart';
import '../../core/config/pos_theme.dart';

/// Round badge showing the company logo from Settings → Company Profile.
/// [logoUrl] may be a `data:` URI, an absolute URL, or a server-relative path
/// such as `/media/logo.png`. With no logo, or if it fails to load, the
/// default register icon is shown instead.
class CompanyLogoAvatar extends StatelessWidget {
  const CompanyLogoAvatar({super.key, required this.logoUrl, this.radius = 24});

  final String? logoUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(
      Icons.point_of_sale,
      color: PosTheme.primaryGreen,
      size: radius * 1.2,
    );
    final image = _image(fallback);
    return CircleAvatar(
      radius: radius,
      backgroundColor: Colors.white,
      child: image == null ? fallback : ClipOval(child: image),
    );
  }

  Widget? _image(Widget fallback) {
    final raw = logoUrl?.trim();
    if (raw == null || raw.isEmpty) return null;
    Widget error(BuildContext _, Object __, StackTrace? ___) => fallback;
    final size = radius * 2;
    if (raw.startsWith('data:')) {
      final comma = raw.indexOf(',');
      if (comma == -1) return null;
      try {
        return Image.memory(
          base64Decode(raw.substring(comma + 1)),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: error,
        );
      } catch (_) {
        return null;
      }
    }
    final url = raw.startsWith('/') ? '${AppConfig.baseUrl}$raw' : raw;
    return Image.network(
      url,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: error,
    );
  }
}
