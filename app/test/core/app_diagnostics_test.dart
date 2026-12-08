import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/logging/app_diagnostics.dart';
import 'package:logging/logging.dart';

void main() {
  testWidgets('release diagnostics observe input, lifecycle and timer activity',
      (tester) async {
    final records = <String>[];
    final subscription = Logger('AppDiagnostics').onRecord.listen((record) {
      records.add(record.message);
    });
    final diagnostics = AppDiagnostics();
    addTearDown(subscription.cancel);
    addTearDown(diagnostics.dispose);
    diagnostics.start();
    diagnostics.start(); // Starting twice must not create duplicate timers.
    await tester.pumpWidget(const SizedBox());

    tester.binding.pointerRouter.route(const PointerDownEvent(pointer: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 30));

    expect(records.where((r) => r.startsWith('pointer-down')), hasLength(1));
    expect(records,
        contains(contains('lifecycle-change=AppLifecycleState.resumed')));
    final beats = records.where((r) => r.startsWith('heartbeat')).toList();
    expect(beats, hasLength(1));
    expect(beats.single, contains('pointerDowns=1'));
    expect(beats.single, contains('framesEnabled=true'));

    diagnostics.dispose();
    records.clear();
    tester.binding.pointerRouter.route(const PointerDownEvent(pointer: 2));
    await tester.pump(const Duration(seconds: 60));
    expect(records, isEmpty, reason: 'dispose removes routes and timer');
  });
}
