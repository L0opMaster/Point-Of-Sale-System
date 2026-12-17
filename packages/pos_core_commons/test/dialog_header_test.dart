import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

final ThemeData _theme = ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal));

/// Opens [dialog] from a button and remembers what it was closed with: [_Result.open] until it closes.
class _Result {
  static const Object open = Object();
  Object? value = open;
}

Future<_Result> _open(WidgetTester tester, WidgetBuilder dialog) async {
  final result = _Result();
  await tester.pumpWidget(MaterialApp(
    theme: _theme,
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result.value = await showDialog<bool>(context: context, builder: dialog),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return result;
}

final Finder _close = find.byKey(const ValueKey('dialog-close'));

/// The dialog's visible card: an AlertDialog itself fills the screen around it.
final Finder _card = find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first;

void main() {
  testWidgets('the bar is the primary colour, edge to edge, with onPrimary text and the X at the far right', (tester) async {
    await _open(tester, (_) => const HeaderedAlertDialog(title: Text('Edit'), content: Text('body')));
    final Container bar = tester.widget<Container>(find.descendant(of: find.byType(DialogHeader), matching: find.byType(Container)).first);
    expect(bar.color, _theme.colorScheme.primary);

    final Element title = tester.element(find.text('Edit'));
    expect(DefaultTextStyle.of(title).style.color, _theme.colorScheme.onPrimary);

    final Rect dialog = tester.getRect(_card);
    final Rect header = tester.getRect(find.byType(DialogHeader));
    expect((header.left, header.right, header.top), (dialog.left, dialog.right, dialog.top));
    expect(tester.getTopRight(_close).dx, greaterThan(tester.getTopRight(find.text('Edit')).dx));
    expect(tester.getTopRight(_close).dx, greaterThan(dialog.right - 24));
  });

  testWidgets('the X closes the dialog as tapping outside it would: the caller gets null', (tester) async {
    final _Result result = await _open(tester, (_) => const HeaderedAlertDialog(title: Text('Edit')));
    await tester.tap(_close);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(result.value, isNull);
  });

  testWidgets('while the dialog is busy the X does nothing', (tester) async {
    final _Result result = await _open(tester, (_) => const HeaderedAlertDialog(title: Text('Edit'), closeEnabled: false));
    expect(tester.widget<IconButton>(_close).onPressed, isNull);
    await tester.tap(_close, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(result.value, same(_Result.open));
  });

  testWidgets('a dialog that refuses to close stays open', (tester) async {
    await _open(tester, (_) => const PopScope(canPop: false, child: HeaderedAlertDialog(title: Text('Edit'))));
    await tester.tap(_close);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('a long title wraps instead of pushing the X away or overflowing', (tester) async {
    final String long = 'A very long title that cannot possibly fit ' * 4;
    await _open(tester, (_) => HeaderedAlertDialog(title: Text(long)));
    expect(tester.takeException(), isNull);
    expect(tester.getRect(_close).right, lessThanOrEqualTo(tester.getRect(_card).right));
  });

  testWidgets('the leading icon and the extra buttons take the header\'s colour, and the extra buttons sit before the X', (tester) async {
    await _open(
      tester,
      (_) => HeaderedAlertDialog(
        title: const Text('Edit'),
        icon: Icons.history,
        headerActions: [IconButton(key: const ValueKey('extra'), onPressed: () {}, icon: const Icon(Icons.refresh))],
      ),
    );
    expect(IconTheme.of(tester.element(find.byIcon(Icons.history))).color, _theme.colorScheme.onPrimary);
    expect(tester.getTopLeft(find.byKey(const ValueKey('extra'))).dx, lessThan(tester.getTopLeft(_close).dx));
  });

  testWidgets('a header without onClose has no X', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: _theme, home: const Scaffold(body: DialogHeader(title: 'Plain'))));
    expect(_close, findsNothing);
    expect(find.text('Plain'), findsOneWidget);
  });
}
