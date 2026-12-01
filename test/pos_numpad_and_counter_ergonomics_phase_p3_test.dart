import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/add_branch_expense_modal.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/cash_drawer_shift_modal.dart';

void main() {
  group('Phase P3 — Counter Cash Denomination Chips Tests', () {
    testWidgets('CashDrawerShiftModal quick float chips fill opening amount', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: CashDrawerShiftModal(activeShift: null),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Rp 500.000'), findsOneWidget);
      await tester.tap(find.text('Rp 500.000'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, '500000'), findsOneWidget);
    });

    testWidgets('AddBranchExpenseModal quick add buttons increment expense amount', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: AddBranchExpenseModal(branchId: 1),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('+50k'), findsOneWidget);
      await tester.tap(find.text('+50k'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, '50000'), findsOneWidget);
    });
  });
}
