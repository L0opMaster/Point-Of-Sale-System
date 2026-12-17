import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/language_provider.dart';

/// Khmer/English toggle for the AppBar — same affordance as the other
/// apps in the fleet, backed by `appLanguageProvider` (persisted).
class LanguageSwitch extends ConsumerWidget {
  const LanguageSwitch({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final language = ref.watch(appLanguageProvider);

    return PopupMenuButton<AppLanguage>(
      tooltip: 'Language',
      icon: const Icon(Icons.language),
      initialValue: language,
      onSelected: (final selected) =>
          ref.read(appLanguageProvider.notifier).setLanguage(selected),
      itemBuilder: (final context) => [
        CheckedPopupMenuItem(
          value: AppLanguage.en,
          checked: language == AppLanguage.en,
          child: const Text('English'),
        ),
        CheckedPopupMenuItem(
          value: AppLanguage.km,
          checked: language == AppLanguage.km,
          child: const Text('ខ្មែរ'),
        ),
      ],
    );
  }
}
