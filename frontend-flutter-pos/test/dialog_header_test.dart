import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/widgets/dialog_header.dart';

void main() {
  testWidgets('the header paints the main colour with white title text',
      (tester) async {
    var closed = false;
    await tester.pumpWidget(MaterialApp(
      theme: PosTheme.lightTheme,
      home: Scaffold(
        body: Center(
          child: AlertDialog(
            clipBehavior: Clip.antiAlias,
            titlePadding: EdgeInsets.zero,
            title: DialogHeader(
              icon: Icons.history,
              title: 'Held Tickets',
              onClose: () => closed = true,
            ),
            content: const Text('body'),
          ),
        ),
      ),
    ));

    final box = tester.widget<Container>(find
        .descendant(
            of: find.byType(DialogHeader), matching: find.byType(Container))
        .first);
    expect(box.color, PosTheme.primaryGreen);
    final text = tester.widget<Text>(find.text('Held Tickets'));
    expect(text.style?.color, Colors.white);
    expect(find.byIcon(Icons.history), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    expect(closed, isTrue);
  });

  onPrimaryContrastTests();
}

void _contrast(ThemeData theme, Color color) {
  final double a = theme.colorScheme.primary.computeLuminance(), b = theme.colorScheme.onPrimary.computeLuminance();
  final double ratio = ((a > b ? a : b) + 0.05) / ((a > b ? b : a) + 0.05);
  expect(ratio, greaterThanOrEqualTo(3), reason: '$color');
}

void onPrimaryContrastTests() {
  // kMainColorOptions, and the palest a store could choose
  const colors = [Color(0xFF009688), Color(0xFF4CAF50), Color(0xFF2196F3), Color(0xFF9C27B0), Color(0xFFFF9800), Color(0xFFE53935), Color(0xFFFFEB3B)];
  tearDown(() => PosTheme.applyMainColor(colors.first));

  test('a header stays readable on every main colour, in the light and the dark theme', () {
    for (final Color c in colors) {
      PosTheme.applyMainColor(c);
      _contrast(PosTheme.lightTheme, c);
      _contrast(PosTheme.darkTheme, c);
    }
  });

  test('the default colour keeps its white text', () {
    PosTheme.applyMainColor(colors.first);
    expect(PosTheme.lightTheme.colorScheme.onPrimary, Colors.white);
    expect(PosTheme.darkTheme.colorScheme.onPrimary, Colors.white);
  });
}
