import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/utils/auto_print_runner.dart';

void main() {
  test('setting off: nothing is printed and the UI is never told printing started',
      () async {
    var printed = false;
    var started = false;

    final outcome = await runAutoPrint(
      isEnabled: () async => false,
      attemptPrint: () async {
        printed = true;
        return true;
      },
      onPrintStarted: () => started = true,
    );

    expect(outcome, AutoPrintOutcome.skipped);
    expect(printed, isFalse);
    expect(started, isFalse);
  });

  test('setting unreadable (null or throws): treated as off, nothing printed',
      () async {
    var printed = false;
    Future<bool> print() async {
      printed = true;
      return true;
    }

    expect(
      await runAutoPrint(isEnabled: () async => null, attemptPrint: print),
      AutoPrintOutcome.skipped,
    );
    expect(
      await runAutoPrint(
          isEnabled: () async => throw StateError('offline'),
          attemptPrint: print),
      AutoPrintOutcome.skipped,
    );
    expect(printed, isFalse);
  });

  test('setting on and print succeeds: printed, and started fires exactly once',
      () async {
    var started = 0;

    final outcome = await runAutoPrint(
      isEnabled: () async => true,
      attemptPrint: () async => true,
      onPrintStarted: () => started++,
    );

    expect(outcome, AutoPrintOutcome.printed);
    expect(started, 1);
  });

  test('setting on but the print reports failure: failed', () async {
    final outcome = await runAutoPrint(
      isEnabled: () async => true,
      attemptPrint: () async => false,
    );

    expect(outcome, AutoPrintOutcome.failed);
  });

  test('setting on but the print throws: failed, never rethrown', () async {
    final outcome = await runAutoPrint(
      isEnabled: () async => true,
      attemptPrint: () async => throw StateError('printer offline'),
    );

    expect(outcome, AutoPrintOutcome.failed);
  });

  test('a hung printer is cut off at the timeout instead of blocking forever',
      () async {
    final outcome = await runAutoPrint(
      isEnabled: () async => true,
      attemptPrint: () => Completer<bool>().future,
      timeout: const Duration(milliseconds: 50),
    );

    expect(outcome, AutoPrintOutcome.failed);
  });
}
