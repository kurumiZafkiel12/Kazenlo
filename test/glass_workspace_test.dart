import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazenlo/theme.dart';
import 'package:kazenlo/visuals.dart';

void main() {
  test('auto recognizes the inclusive 4 GiB limit and two-core machines', () {
    const fourGiB = 4 * 1024 * 1024 * 1024;
    expect(lowCapacity(memoryBytes: fourGiB, processors: 8), isTrue);
    expect(lowCapacity(memoryBytes: fourGiB + 1, processors: 8), isFalse);
    expect(lowCapacity(memoryBytes: null, processors: 2), isTrue);
    expect(lowCapacity(memoryBytes: null, processors: 8), isFalse);
  });

  test('auto fallback needs sustained misses, not an isolated slow frame', () {
    final frames = FrameBudget();
    bool record(int i, int cost) =>
        frames.record(timestampUs: i * 16667, workUs: cost, budgetUs: 16667);
    for (var i = 0; i < 80; i++) {
      expect(record(i, i == 5 ? 50000 : 4000), isFalse);
    }
    for (var i = 80; i < 97; i++) {
      expect(record(i, 23000), isFalse);
    }
    expect(record(97, 23000), isTrue);
  });

  test('isolated bursts separated by idle time do not accumulate', () {
    final frames = FrameBudget();
    for (var burst = 0; burst < 8; burst++) {
      for (var i = 0; i < 20; i++) {
        expect(
          frames.record(
            timestampUs: burst * 2000000 + i * 22000,
            workUs: 21000,
            budgetUs: 16667,
          ),
          isFalse,
        );
      }
    }
  });

  test('explicit appearance wins over auto; a narrow window stays compact', () {
    expect(VisualPreference.auto.useGlass(constrained: true), isFalse);
    expect(VisualPreference.auto.useGlass(constrained: false), isTrue);
    expect(VisualPreference.full.useGlass(constrained: true), isTrue);
    expect(VisualPreference.simple.useGlass(constrained: false), isFalse);
    expect(
      const WorkspaceVisuals(
        glass: true,
        compact: true,
        child: SizedBox.shrink(),
      ).blur,
      isFalse,
    );
  });

  testWidgets('only full-size command chrome incurs backdrop blur', (
    tester,
  ) async {
    Future<void> pump({required bool glass, required bool compact}) =>
        tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: WorkspaceVisuals(
              glass: glass,
              compact: compact,
              child: const CommandGlass(
                child: SizedBox(width: 300, height: 48),
              ),
            ),
          ),
        );
    await pump(glass: true, compact: false);
    expect(find.byType(BackdropFilter), findsOneWidget);
    await pump(glass: true, compact: true);
    expect(find.byType(BackdropFilter), findsNothing);
    await pump(glass: false, compact: false);
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
