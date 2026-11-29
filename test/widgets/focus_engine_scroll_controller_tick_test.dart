import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scroll_spy/scroll_spy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FocusEngine - ScrollController tick path', () {
    testWidgets(
      'perFrame policy recomputes on programmatic jumpTo when notifications are filtered out',
      (tester) async {
        final controller = ScrollSpyController<int>();
        final scrollController = ScrollController();
        addTearDown(controller.dispose);
        addTearDown(scrollController.dispose);

        await tester.pumpWidget(_host(controller, scrollController));
        await tester.pump(); // registrations
        await tester.pump(); // engine compute

        await _pumpUntil(
          tester,
          () => controller.snapshot.value.items.length == 30,
          reason:
              'Expected all items to be registered before programmatic scroll.',
        );

        expect(controller.primaryId.value, 1);

        scrollController.jumpTo(120);
        await tester.pump();
        await tester.pump();

        expect(
          controller.primaryId.value,
          2,
          reason: 'Programmatic scroll should recompute via ScrollController listener even when notifications are filtered.',
        );
      },
    );

    testWidgets(
      'onScrollEnd debounces programmatic jumps and animations when notifications are filtered out',
      (tester) async {
        final controller = ScrollSpyController<int>();
        final scrollController = ScrollController();
        addTearDown(controller.dispose);
        addTearDown(scrollController.dispose);

        const debounce = Duration(milliseconds: 200);

        final policy = ScrollSpyUpdatePolicy.onScrollEnd(debounce: debounce);
        await tester.pumpWidget(
          _host(controller, scrollController, policy: policy),
        );
        await tester.pump();
        await tester.pump();

        await _pumpUntil(
          tester,
          () => controller.snapshot.value.items.length == 30,
          reason:
              'Expected all items to be registered before programmatic scroll.',
        );

        final initialPrimary = controller.primaryId.value;
        expect(initialPrimary, 1);

        scrollController.jumpTo(120);
        await tester.pump();

        // Still within debounce => no update yet.
        await tester.pump(const Duration(milliseconds: 199));
        expect(controller.primaryId.value, initialPrimary);

        // Cross debounce boundary; then run post-frame compute.
        await tester.pump(const Duration(milliseconds: 2));
        await tester.pump();

        expect(controller.primaryId.value, 2);

        final animation = scrollController.animateTo(
          320,
          duration: const Duration(milliseconds: 300),
          curve: Curves.linear,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump(const Duration(milliseconds: 151));
        await animation;
        await tester.pump(const Duration(milliseconds: 199));
        expect(controller.primaryId.value, 2);
        await tester.pump(const Duration(milliseconds: 1));
        expect(controller.primaryId.value, 4);

        // Keep drag notifications but filter scroll-end. The controller still
        // observes the position settling when the finger is lifted.
        await tester.pumpWidget(
          _host(
            controller,
            scrollController,
            policy: policy,
            filterOnlyEnd: true,
          ),
        );
        await tester.pump();
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(ListView)),
        );
        await finger.moveBy(const Offset(0, -120));
        await tester.pump(debounce);
        expect(controller.primaryId.value, 4);
        await finger.up();
        await tester.pump(debounce);
        expect(controller.primaryId.value, 5);

        scrollController.jumpTo(220);
        await tester.pump(const Duration(milliseconds: 199));
        expect(controller.primaryId.value, 5);
        await tester.pump(const Duration(milliseconds: 1));
        expect(controller.primaryId.value, 3);
      },
    );

    testWidgets(
      'hybrid throttles controller-only animation and publishes the final offset',
      (tester) async {
        final focus = ScrollSpyController<int>();
        final scroll = ScrollController();
        addTearDown(focus.dispose);
        addTearDown(scroll.dispose);
        final policy = ScrollSpyUpdatePolicy.hybrid(
          computePerFrameWhileDragging: false,
          ballisticInterval: const Duration(milliseconds: 300),
        );
        await tester.pumpWidget(_host(focus, scroll, policy: policy));
        await tester.pumpAndSettle();
        final animation = scroll.animateTo(
          600,
          duration: const Duration(seconds: 1),
          curve: Curves.linear,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(focus.primaryId.value, 2);
        await tester.pump(const Duration(milliseconds: 150));
        expect(focus.primaryId.value, 2);
        await tester.pump(const Duration(milliseconds: 151));
        expect(focus.primaryId.value, 4);
        await tester.pump(const Duration(milliseconds: 550));
        await animation;
        await tester.pump(const Duration(milliseconds: 80));
        expect(focus.primaryId.value, 7);
      },
    );

    testWidgets('filtered scroll follows changes to the position owner', (
      tester,
    ) async {
      final focus = ScrollSpyController<int>();
      final observed = ScrollController();
      final other = ScrollController();
      addTearDown(focus.dispose);
      addTearDown(observed.dispose);
      addTearDown(other.dispose);

      Widget host(ScrollController owner) =>
          _host(focus, observed, listController: owner);
      await tester.pumpWidget(host(other));
      await tester.pumpAndSettle();
      final position = other.position;
      expect(focus.primaryId.value, 1);

      await tester.pumpWidget(host(observed));
      expect(observed.position, same(position));
      observed.jumpTo(220);
      await tester.pump();
      expect(focus.primaryId.value, 3);

      await tester.pumpWidget(host(other));
      expect(other.position, same(position));
      other.jumpTo(420);
      await tester.pump();
      expect(focus.primaryId.value, 3);

      await tester.pumpWidget(host(observed));
      observed.jumpTo(620);
      await tester.pump();
      expect(focus.primaryId.value, 7);
    });

    const debounce = Duration(milliseconds: 200);
    for (final policy in [
      ScrollSpyUpdatePolicy.onScrollEnd(debounce: debounce),
      ScrollSpyUpdatePolicy.hybrid(
        scrollEndDebounce: debounce,
        computePerFrameWhileDragging: false,
      ),
    ]) {
      for (final initiallyWired in [false, true]) {
        for (final changeDuringDrag in [false, true]) {
          testWidgets(
            '$policy preserves the active drag and settle delay when controller wiring changes '
            '(initially wired: $initiallyWired, during drag: $changeDuringDrag)',
            (tester) async {
              final focus = ScrollSpyController<int>();
              final scroll = ScrollController();
              addTearDown(focus.dispose);
              addTearDown(scroll.dispose);
              Widget host(bool wired) => _host(
                focus,
                scroll,
                policy: policy,
                acceptAll: true,
                wireController: wired,
              );
              await tester.pumpWidget(host(initiallyWired));
              await tester.pumpAndSettle();
              final position = scroll.position;
              final finger = await tester.startGesture(
                tester.getCenter(find.byType(ListView)),
              );
              await finger.moveBy(const Offset(0, -120));
              await tester.pump(debounce);
              expect(focus.primaryId.value, 1);
              if (changeDuringDrag) {
                await tester.pumpWidget(host(!initiallyWired));
                await tester.pump(debounce);
                expect(focus.primaryId.value, 1);
              }
              await finger.up();
              await tester.pump(const Duration(milliseconds: 100));
              if (!changeDuringDrag) {
                await tester.pumpWidget(host(!initiallyWired));
              }
              expect(scroll.position, same(position));
              await tester.pump(const Duration(milliseconds: 99));
              expect(focus.primaryId.value, 1);
              await tester.pump(const Duration(milliseconds: 1));
              expect(focus.primaryId.value, 2);
            },
          );
        }
      }
    }

    testWidgets(
      'the scroll position follows a controller transfer during a held drag',
      (tester) async {
        final focus = ScrollSpyController<int>();
        final first = ScrollController();
        final next = ScrollController();
        addTearDown(focus.dispose);
        addTearDown(first.dispose);
        addTearDown(next.dispose);
        final policy = ScrollSpyUpdatePolicy.onScrollEnd();
        await tester.pumpWidget(
          _host(focus, first, policy: policy, filterOnlyEnd: true),
        );
        await tester.pumpAndSettle();
        final position = first.position;
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(ListView)),
        );
        await finger.moveBy(const Offset(0, -120));
        await tester.pump();
        await tester.pumpWidget(
          _host(focus, next, policy: policy, filterOnlyEnd: true),
        );
        expect(next.position, same(position));
        await tester.pump(const Duration(milliseconds: 100));
        expect(focus.primaryId.value, 1);
        await finger.up();
        await tester.pump(const Duration(milliseconds: 100));
        expect(focus.primaryId.value, 2);
      },
    );

    testWidgets(
      'another position on a shared controller can settle while the tracked drag is held',
      (tester) async {
        final focus = ScrollSpyController<int>();
        final scroll = ScrollController();
        addTearDown(focus.dispose);
        addTearDown(scroll.dispose);
        final policy = ScrollSpyUpdatePolicy.onScrollEnd();
        await tester.pumpWidget(
          Column(
            children: [
              Expanded(
                child: _host(
                  focus,
                  scroll,
                  policy: policy,
                  filterOnlyEnd: true,
                ),
              ),
              Expanded(
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: ListView.builder(
                    controller: scroll,
                    itemCount: 30,
                    itemExtent: 100,
                    itemBuilder: (context, index) => const SizedBox.expand(),
                  ),
                ),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();
        final other = tester
            .state<ScrollableState>(find.byType(Scrollable).last)
            .position;
        final animation = other.animateTo(
          500,
          duration: const Duration(milliseconds: 300),
          curve: Curves.linear,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(ListView).first),
        );
        await finger.moveBy(const Offset(0, -120));
        await tester.pump(const Duration(milliseconds: 201));
        await animation;
        await tester.pump(const Duration(milliseconds: 100));
        expect(focus.primaryId.value, 1);
        await finger.up();
        await tester.pump(const Duration(milliseconds: 100));
        expect(focus.primaryId.value, 2);
      },
    );

    for (final replaceController in [false, true]) {
      testWidgets(
        'replacing a moving scrollable publishes the new items (replace controller: $replaceController)',
        (tester) async {
          final focus = ScrollSpyController<int>();
          final first = ScrollController();
          final next = replaceController ? ScrollController() : first;
          addTearDown(focus.dispose);
          addTearDown(first.dispose);
          if (replaceController) addTearDown(next.dispose);
          final policy = ScrollSpyUpdatePolicy.onScrollEnd();
          // With one controller, filter all notifications and rely on the
          // position listener. With a new controller, also exercise drag state.
          await tester.pumpWidget(
            _host(
              focus,
              first,
              policy: policy,
              filterOnlyEnd: replaceController,
            ),
          );
          await tester.pumpAndSettle();
          expect(focus.primaryId.value, 1);
          final animation = first.animateTo(
            600,
            duration: const Duration(seconds: 1),
            curve: Curves.linear,
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          expect(first.position.isScrollingNotifier.value, isTrue);
          await tester.pumpWidget(
            _host(focus, next, policy: policy, idOffset: 100),
          );
          await animation;
          await tester.pumpAndSettle();
          expect(focus.primaryId.value, 101);
        },
      );
    }
  });
}

Widget _host(
  ScrollSpyController<int> focus,
  ScrollController scroll, {
  ScrollSpyUpdatePolicy policy = const ScrollSpyUpdatePolicy.perFrame(),
  bool filterOnlyEnd = false,
  bool acceptAll = false,
  bool wireController = true,
  ScrollController? listController,
  int idOffset = 0,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(400, 300)),
      child: Center(
        child: SizedBox(
          width: 400,
          height: 300,
          child: ScrollSpyScope<int>(
            controller: focus,
            region: const ScrollSpyRegion.zone(
              anchor: ScrollSpyAnchor.fraction(0.5),
              extentPx: 100,
            ),
            policy: const ScrollSpyPolicy<int>.closestToAnchor(),
            updatePolicy: policy,
            scrollController: wireController ? scroll : null,
            notificationDepth: filterOnlyEnd || acceptAll ? 0 : 1,
            notificationPredicate: acceptAll
                ? null
                : (n) => n is! ScrollEndNotification,
            child: ListView.builder(
              key: ValueKey(idOffset),
              controller: listController ?? scroll,
              itemExtent: 100,
              itemCount: 30,
              scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(5000),
              itemBuilder: (context, index) => ScrollSpyItem<int>(
                id: idOffset + index,
                child: const SizedBox.expand(),
                builder: (context, focus, child) => child!,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() predicate, {
  required String reason,
  int maxPumps = 60,
}) async {
  for (var i = 0; i < maxPumps; i++) {
    if (predicate()) return;
    await tester.pump();
  }
  expect(predicate(), isTrue, reason: reason);
}
