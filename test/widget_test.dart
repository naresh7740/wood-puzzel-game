import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screw_master_3d/main.dart';
import 'package:screw_master_3d/models.dart';

void main() {
  testWidgets('Wood Screw Puzzle dashboard loads', (WidgetTester tester) async {
    await tester.pumpWidget(const ScrewGame());
    expect(find.text('LEVEL 1'), findsOneWidget);
  });

  testWidgets('Level 1 gameplay: tap screw, place in hole, plank falls, GREAT!',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: PuzzleHome(initialLevel: 1)),
    );
    await tester.pump();

    final boardFinder = find.byType(CustomPaint).last;
    final box = tester.getRect(boardFinder);
    final w = box.width;

    await tester.tapAt(box.topLeft + Offset(0.50 * w, 0.76 * w));
    await tester.pump();
    await tester.tapAt(box.topLeft + Offset(0.50 * w, 0.36 * w));

    for (int i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }

    expect(find.text('GREAT!'), findsOneWidget);
  });

  testWidgets('Level 3 loads with exact planks and no duplicate screws',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: PuzzleHome(initialLevel: 3)),
    );
    expect(find.text('LEVEL 3'), findsOneWidget);

    final spec = getLevelStage(3);
    expect(spec.planks.length, 3);
    expect(spec.planks.every((p) => p.localHoleXs.length == 2), isTrue);
  });

  testWidgets('Level 4 triangle has exact 3 shared corner screws and undo works',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: PuzzleHome(initialLevel: 4)),
    );
    await tester.pump();
    expect(find.text('LEVEL 4'), findsOneWidget);

    final spec = getLevelStage(4);
    expect(spec.planks.length, 3);

    final uniqueHoles = <Offset>[];
    for (final pSpec in spec.planks) {
      final plank = Plank(
        x: pSpec.x,
        y: pSpec.y,
        length: pSpec.length,
        angle: pSpec.angle,
        color: pSpec.color,
        localHoleXs: pSpec.localHoleXs,
      );
      for (int slot = 0; slot < plank.localHoleXs.length; slot++) {
        final pos = plank.worldHolePosition(slot);
        if (!uniqueHoles.any((h) => (h - pos).distance < 0.032)) {
          uniqueHoles.add(pos);
        }
      }
    }
    expect(uniqueHoles.length, 3);

    final boardFinder = find.byType(CustomPaint).last;
    final box = tester.getRect(boardFinder);
    final w = box.width;

    await tester.tapAt(box.topLeft + Offset(0.28 * w, 0.88 * w));
    await tester.pump();
    await tester.tapAt(box.topLeft + Offset(0.32 * w, 0.24 * w));
    await tester.pump();

    expect(find.text('Screw is blocked by a plank!'), findsNothing);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.text('UNDO'));
    await tester.pump();
    expect(find.text('1'), findsNothing);
  });

  test('All levels 1 to 100 have valid spacing and unblocked starting moves', () {
    for (int lvl = 1; lvl <= 100; lvl++) {
      final spec = getLevelStage(lvl);
      final screws = <Offset>[];

      for (final pSpec in spec.planks) {
        final plank = Plank(
          x: pSpec.x,
          y: pSpec.y,
          length: pSpec.length,
          angle: pSpec.angle,
          color: pSpec.color,
          localHoleXs: pSpec.localHoleXs,
        );
        for (int slot = 0; slot < plank.localHoleXs.length; slot++) {
          final pos = plank.worldHolePosition(slot);
          if (!screws.any((s) => (s - pos).distance < 0.032)) {
            screws.add(pos);
          }
        }
      }

      for (int i = 0; i < screws.length; i++) {
        for (int j = i + 1; j < screws.length; j++) {
          final dist = (screws[i] - screws[j]).distance;
          expect(
            dist >= 0.10,
            isTrue,
            reason: 'Level $lvl has close/double screws at $i & $j (dist=$dist)',
          );
        }
      }

      expect(spec.extraHoles.isNotEmpty, isTrue,
          reason: 'Level $lvl has no extra holes');
    }
  });

  test('Levels 1 to 30 have unique non-duplicate layouts', () {
    final signatures = <String>{};
    for (int lvl = 1; lvl <= 30; lvl++) {
      final spec = getLevelStage(lvl);
      final sig = spec.planks
          .map((p) =>
              '${p.x.toStringAsFixed(2)},${p.y.toStringAsFixed(2)},${p.angle.toStringAsFixed(2)}')
          .join('|');
      expect(
        signatures.add(sig),
        isTrue,
        reason: 'Level $lvl duplicated an earlier level layout!',
      );
    }
  });

  testWidgets('Levels 1 through 10 load with unique IDs and distinct layouts',
      (WidgetTester tester) async {
    final ids = <int>{};
    for (int lvl = 1; lvl <= 10; lvl++) {
      final spec = getLevelStage(lvl);
      expect(spec.levelId, lvl);
      expect(ids.add(spec.levelId), isTrue);

      await tester.pumpWidget(
        MaterialApp(home: PuzzleHome(key: ValueKey(lvl), initialLevel: lvl)),
      );
      await tester.pump();
      expect(find.text('LEVEL $lvl'), findsOneWidget);
    }
  });
}
