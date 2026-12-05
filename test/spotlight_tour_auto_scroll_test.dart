import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sewakasir/core/theme/app_theme.dart';
import 'package:sewakasir/core/widgets/spotlight_tour_overlay.dart';

void main() {
  testWidgets(
    'advancing to an off-screen step auto-scrolls the target into view and aligns the spotlight cutout',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final topKey = GlobalKey();
      final bottomKey = GlobalKey();
      final controller = SpotlightTourController();
      late BuildContext hostCtx;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hostCtx = context;
                return SingleChildScrollView(
                  child: Column(
                    children: [
                      const SizedBox(height: 24),
                      SizedBox(
                        key: topKey,
                        width: 240,
                        height: 48,
                        child: const Text('Top Target'),
                      ),
                      const SizedBox(height: 1400),
                      SizedBox(
                        key: bottomKey,
                        width: 240,
                        height: 56,
                        child: const Text('Bottom Target'),
                      ),
                      const SizedBox(height: 600),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      controller.start(
        hostCtx,
        steps: [
          SpotlightTourStep(
            targetKey: topKey,
            title: 'Langkah 1',
            description: 'Target di atas layar.',
          ),
          SpotlightTourStep(
            targetKey: bottomKey,
            title: 'Langkah 2',
            description: 'Target jauh di bawah lipatan layar.',
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text('1 dari 2'), findsOneWidget);
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(scrollable.position.pixels, 0.0);

      await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
      await tester.pumpAndSettle();

      expect(find.text('2 dari 2'), findsOneWidget);
      expect(scrollable.position.pixels, greaterThan(0.0));

      final targetRect = tester.getRect(find.byKey(bottomKey));
      expect(targetRect.top, greaterThanOrEqualTo(0.0));
      expect(targetRect.bottom, lessThanOrEqualTo(800.0));

      final scrim = tester.widget<CustomPaint>(
        find.byKey(const Key('spotlight_tour_scrim_paint')),
      );
      final cutout = (scrim.painter as dynamic).spotlightRect as Rect;
      expect(cutout.contains(targetRect.center), isTrue);
      expect(cutout.top, closeTo(targetRect.top - 6, 1.0));
      expect(cutout.bottom, closeTo(targetRect.bottom + 6, 1.0));
    },
  );
}
