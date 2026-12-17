import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers/main_color_provider.dart';
import 'features/display/screens/connect_screen.dart';

void main() {
  runApp(const ProviderScope(child: CustomerDisplayApp()));
}

class CustomerDisplayApp extends ConsumerWidget {
  const CustomerDisplayApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color seed = ref.watch(mainColorProvider);
    return MaterialApp(
      title: 'K.Order Display',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const ConnectScreen(),
    );
  }
}
