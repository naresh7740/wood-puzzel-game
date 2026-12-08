import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Board aspect ratio (width / height).
/// World coordinates use x in [0, 1] and y in [0, 1 / boardAspect].
const double boardAspect = 0.72;
const double boardWorldHeight = 1.0 / boardAspect;

class Plank {
  double x;
  double y;
  double angle;
  final double length;
  final double thickness;
  final Color color;
  final List<double> localHoleXs;
  final List<int?> attachedScrewIds;

  double vx = 0;
  double vy = 0;
  double angularVelocity = 0;
  bool fallen = false;
  bool rewarded = false;

  Plank({
    required this.x,
    required this.y,
    required this.length,
    required this.angle,
    required this.color,
    required this.localHoleXs,
    this.thickness = 0.088,
  }) : attachedScrewIds = List<int?>.filled(localHoleXs.length, null);

  int get attachedCount => attachedScrewIds.where((id) => id != null).length;

  Offset worldHolePosition(int slotIndex) {
    final lx = localHoleXs[slotIndex];
    return Offset(
      x + lx * math.cos(angle),
      y + lx * math.sin(angle),
    );
  }

  bool containsPoint(Offset point, {double padding = 0.0}) {
    final dx = point.dx - x;
    final dy = point.dy - y;
    final cosA = math.cos(angle);
    final sinA = math.sin(angle);
    final localX = dx * cosA + dy * sinA;
    final localY = -dx * sinA + dy * cosA;
    return localX.abs() < (length * 0.5 + padding) &&
        localY.abs() < (thickness * 0.5 + padding);
  }
}

class BoardHole {
  final Offset position;
  bool active;
  bool isExtraLocked;
  int? screwId;

  BoardHole(
    this.position, {
    this.active = true,
    this.isExtraLocked = false,
  });
}

class ScrewState {
  int holeId;

  ScrewState(this.holeId);
}

class PlankDetachSnapshot {
  final int plankId;
  final int slotIndex;
  final double x;
  final double y;
  final double angle;

  PlankDetachSnapshot({
    required this.plankId,
    required this.slotIndex,
    required this.x,
    required this.y,
    required this.angle,
  });
}

class MoveRecord {
  final int screwId;
  final int fromHoleId;
  final int toHoleId;
  final List<PlankDetachSnapshot> detached;
  final List<({int plankId, int slotIndex})> reattached;

  MoveRecord({
    required this.screwId,
    required this.fromHoleId,
    required this.toHoleId,
    required this.detached,
    this.reattached = const [],
  });
}

class Particle {
  Offset position;
  Offset velocity;
  Color color;
  double size;
  double life;
  double maxLife;
  bool isStar;

  Particle({
    required this.position,
    required this.velocity,
    required this.color,
    required this.size,
    required this.maxLife,
    this.isStar = false,
  }) : life = maxLife;
}

class PlankSpec {
  final double x;
  final double y;
  final double length;
  final double angle;
  final Color color;
  final List<double> localHoleXs;

  const PlankSpec({
    required this.x,
    required this.y,
    required this.length,
    required this.angle,
    required this.color,
    required this.localHoleXs,
  });
}

class StageSpec {
  final int levelId;
  final List<PlankSpec> planks;
  final List<Offset> extraHoles;
  final List<Offset> lockedExtraHoles;
  final bool isTutorial;

  const StageSpec({
    this.levelId = 0,
    required this.planks,
    this.extraHoles = const [],
    this.lockedExtraHoles = const [],
    this.isTutorial = false,
  });

  StageSpec withLevelId(int id) => StageSpec(
        levelId: id,
        planks: planks,
        extraHoles: extraHoles,
        lockedExtraHoles: lockedExtraHoles,
        isTutorial: isTutorial,
      );
}

class GameColors {
  static const Color woodBrown = Color(0xFFB86B35);
  static const Color blue = Color(0xFF1D88D8);
  static const Color green = Color(0xFF2CB85C);
  static const Color red = Color(0xFFD94A3D);
  static const Color yellow = Color(0xFFE6A825);
  static const Color purple = Color(0xFF8C52C9);
}

class BoardTheme {
  final String name;
  final int price;
  final List<Color> boardGradient;
  final Color boardBorder;
  final Color grainColor;

  const BoardTheme({
    required this.name,
    required this.price,
    required this.boardGradient,
    required this.boardBorder,
    required this.grainColor,
  });
}

const List<BoardTheme> boardThemes = [
  BoardTheme(
    name: 'Classic Oak',
    price: 0,
    boardGradient: [Color(0xFFE7B678), Color(0xFFD69F5C), Color(0xFFE4AF6F)],
    boardBorder: Color(0xFF8C5327),
    grainColor: Color(0x288A5122),
  ),
  BoardTheme(
    name: 'Dark Walnut',
    price: 20,
    boardGradient: [Color(0xFF9E6B47), Color(0xFF7D5031), Color(0xFF8F5F3D)],
    boardBorder: Color(0xFF4A2C16),
    grainColor: Color(0x28361B0A),
  ),
  BoardTheme(
    name: 'Bamboo Mint',
    price: 35,
    boardGradient: [Color(0xFFD8E6B5), Color(0xFFBBD08E), Color(0xFFCDE0A3)],
    boardBorder: Color(0xFF6B8242),
    grainColor: Color(0x284D6129),
  ),
];

/// 1 stage (task) per level, with clean, minimal nut counts.
final List<StageSpec> gameLevels = [
  // LEVEL 1: Simple 1-plank tutorial (1 nut)
  const StageSpec(
    isTutorial: true,
    planks: [
      PlankSpec(
        x: 0.50,
        y: 0.76,
        length: 0.54,
        angle: -0.42,
        color: GameColors.woodBrown,
        localHoleXs: [0.0],
      ),
    ],
    extraHoles: [
      Offset(0.50, 0.36),
    ],
  ),

  // LEVEL 2: Clean 2x2 frame (4 corner nuts, 3 unlocked extra holes — easy & fun!)
  const StageSpec(
    planks: [
      PlankSpec(
        x: 0.50,
        y: 0.50,
        length: 0.60,
        angle: 0,
        color: GameColors.woodBrown,
        localHoleXs: [-0.21, 0.21],
      ),
      PlankSpec(
        x: 0.50,
        y: 0.86,
        length: 0.60,
        angle: 0,
        color: GameColors.woodBrown,
        localHoleXs: [-0.21, 0.21],
      ),
      PlankSpec(
        x: 0.29,
        y: 0.68,
        length: 0.50,
        angle: math.pi / 2,
        color: GameColors.blue,
        localHoleXs: [-0.18, 0.18],
      ),
      PlankSpec(
        x: 0.71,
        y: 0.68,
        length: 0.50,
        angle: math.pi / 2,
        color: GameColors.green,
        localHoleXs: [-0.18, 0.18],
      ),
    ],
    extraHoles: [
      Offset(0.28, 0.22),
      Offset(0.50, 0.22),
      Offset(0.72, 0.22),
    ],
  ),

  // LEVEL 3: Clean X-cross over horizontal bar (5 nuts)
  const StageSpec(
    planks: [
      PlankSpec(
        x: 0.50,
        y: 0.72,
        length: 0.64,
        angle: 0,
        color: GameColors.woodBrown,
        localHoleXs: [-0.22, 0.22],
      ),
      PlankSpec(
        x: 0.50,
        y: 0.72,
        length: 0.60,
        angle: 0.65,
        color: GameColors.blue,
        localHoleXs: [-0.21, 0.21],
      ),
      PlankSpec(
        x: 0.50,
        y: 0.72,
        length: 0.60,
        angle: -0.65,
        color: GameColors.green,
        localHoleXs: [-0.21, 0.21],
      ),
    ],
    extraHoles: [
      Offset(0.28, 0.24),
      Offset(0.50, 0.24),
      Offset(0.72, 0.24),
    ],
  ),

  // LEVEL 4: Clean Triangle A-frame (exact 3 shared corner nuts!)
  const StageSpec(
    planks: [
      PlankSpec(
        x: 0.50,
        y: 0.88,
        length: 0.56,
        angle: 0,
        color: GameColors.woodBrown,
        localHoleXs: [-0.22, 0.22],
      ),
      PlankSpec(
        x: 0.39,
        y: 0.68,
        length: 0.56,
        angle: -1.0680,
        color: GameColors.red,
        localHoleXs: [-0.22825, 0.22825],
      ),
      PlankSpec(
        x: 0.61,
        y: 0.68,
        length: 0.56,
        angle: 1.0680,
        color: GameColors.yellow,
        localHoleXs: [-0.22825, 0.22825],
      ),
    ],
    extraHoles: [
      Offset(0.32, 0.24),
      Offset(0.68, 0.24),
    ],
  ),

  // LEVEL 5: Clean 2x3 grid (6 shared nuts)
  const StageSpec(
    planks: [
      PlankSpec(
        x: 0.50,
        y: 0.54,
        length: 0.64,
        angle: 0,
        color: GameColors.woodBrown,
        localHoleXs: [-0.22, 0.0, 0.22],
      ),
      PlankSpec(
        x: 0.50,
        y: 0.86,
        length: 0.64,
        angle: 0,
        color: GameColors.woodBrown,
        localHoleXs: [-0.22, 0.0, 0.22],
      ),
      PlankSpec(
        x: 0.28,
        y: 0.70,
        length: 0.46,
        angle: math.pi / 2,
        color: GameColors.blue,
        localHoleXs: [-0.16, 0.16],
      ),
      PlankSpec(
        x: 0.50,
        y: 0.70,
        length: 0.46,
        angle: math.pi / 2,
        color: GameColors.green,
        localHoleXs: [-0.16, 0.16],
      ),
      PlankSpec(
        x: 0.72,
        y: 0.70,
        length: 0.46,
        angle: math.pi / 2,
        color: GameColors.purple,
        localHoleXs: [-0.16, 0.16],
      ),
    ],
    extraHoles: [
      Offset(0.26, 0.22),
      Offset(0.50, 0.22),
      Offset(0.74, 0.22),
    ],
    lockedExtraHoles: [
      Offset(0.50, 0.34),
    ],
  ),
];

const List<Color> _palette = [
  GameColors.woodBrown,
  GameColors.blue,
  GameColors.green,
  GameColors.red,
  GameColors.yellow,
  GameColors.purple,
];

/// Distinct background gradients so every level has a fresh visual atmosphere.
List<Color> levelBackdropGradient(int levelNumber) {
  const palettes = [
    [Color(0xFF199CE4), Color(0xFF47C5FB), Color(0xFF0E88D1)], // Ocean Blue
    [Color(0xFF1B9E8E), Color(0xFF4AD9B8), Color(0xFF0F7C73)], // Emerald Lagoon
    [Color(0xFF5C6BC0), Color(0xFF8E99F3), Color(0xFF3949AB)], // Twilight Indigo
    [Color(0xFFE56B55), Color(0xFFFF9A76), Color(0xFFC94A38)], // Sunset Coral
    [Color(0xFF8E44AD), Color(0xFFBB7CE0), Color(0xFF6C3483)], // Royal Plum
    [Color(0xFF00838F), Color(0xFF4FB3BF), Color(0xFF005662)], // Deep Teal
  ];
  return palettes[(levelNumber - 1) % palettes.length];
}

final Map<int, StageSpec> _levelCache = {};

/// Returns 1 unique stage (task) for any levelNumber >= 1, generated once and cached.
StageSpec getLevelStage(int levelNumber) {
  return _levelCache.putIfAbsent(levelNumber, () {
    if (levelNumber >= 1 && levelNumber <= gameLevels.length) {
      return gameLevels[levelNumber - 1].withLevelId(levelNumber);
    }
    return _generateStage(levelNumber).withLevelId(levelNumber);
  });
}

StageSpec _generateStage(int levelNumber) {
  final rng = math.Random(levelNumber * 7919 + 104729);
  final planks = <PlankSpec>[];
  final lockedHoles = <Offset>[];

  // Vary extra hole layouts across levels so board UI looks distinct
  final holeLayout = levelNumber % 5;
  final List<Offset> extraHoles;
  if (holeLayout == 0) {
    extraHoles = const [
      Offset(0.24, 0.20),
      Offset(0.50, 0.20),
      Offset(0.76, 0.20),
    ];
  } else if (holeLayout == 1) {
    extraHoles = const [
      Offset(0.22, 0.22),
      Offset(0.78, 0.22),
      Offset(0.50, 1.14),
    ];
  } else if (holeLayout == 2) {
    extraHoles = const [
      Offset(0.32, 0.20),
      Offset(0.68, 0.20),
      Offset(0.24, 1.14),
      Offset(0.76, 1.14),
    ];
  } else if (holeLayout == 3) {
    extraHoles = const [
      Offset(0.20, 0.24),
      Offset(0.50, 0.18),
      Offset(0.80, 0.24),
    ];
  } else {
    extraHoles = const [
      Offset(0.26, 0.19),
      Offset(0.74, 0.19),
      Offset(0.34, 1.14),
      Offset(0.66, 1.14),
    ];
  }

  final pattern = (levelNumber - 6) % 8;
  final cycle = (levelNumber - 6) ~/ 8;
  final flipX = cycle.isOdd ? -1.0 : 1.0;
  final shiftY = (rng.nextDouble() - 0.5) * 0.06;
  final shiftX = (rng.nextDouble() - 0.5) * 0.04;

  final c0 = _palette[levelNumber % _palette.length];
  final c1 = _palette[(levelNumber + 1) % _palette.length];
  final c2 = _palette[(levelNumber + 2) % _palette.length];
  final c3 = _palette[(levelNumber + 3) % _palette.length];
  final c4 = _palette[(levelNumber + 4) % _palette.length];

  switch (pattern) {
    case 0:
      // Diamond / Rhombus (varied size/height per cycle)
      final wHalf = 0.20 + (cycle % 3) * 0.025;
      final hHalf = 0.22 + ((cycle + 1) % 3) * 0.025;
      final angle = math.atan2(hHalf, wHalf);
      final halfEdge = math.sqrt(wHalf * wHalf + hHalf * hHalf) * 0.5;
      final cx = 0.50 + shiftX;
      final cy = 0.68 + shiftY;
      planks.addAll([
        PlankSpec(
          x: cx - wHalf * 0.5,
          y: cy - hHalf * 0.5,
          length: halfEdge * 2 + 0.10,
          angle: -angle,
          color: c0,
          localHoleXs: [-halfEdge, halfEdge],
        ),
        PlankSpec(
          x: cx + wHalf * 0.5,
          y: cy - hHalf * 0.5,
          length: halfEdge * 2 + 0.10,
          angle: angle,
          color: c1,
          localHoleXs: [-halfEdge, halfEdge],
        ),
        PlankSpec(
          x: cx - wHalf * 0.5,
          y: cy + hHalf * 0.5,
          length: halfEdge * 2 + 0.10,
          angle: angle,
          color: c2,
          localHoleXs: [-halfEdge, halfEdge],
        ),
        PlankSpec(
          x: cx + wHalf * 0.5,
          y: cy + hHalf * 0.5,
          length: halfEdge * 2 + 0.10,
          angle: -angle,
          color: c3,
          localHoleXs: [-halfEdge, halfEdge],
        ),
      ]);
      break;

    case 1:
      // 3 staggered tilted bars (varied angles & positions per level)
      for (int i = 0; i < 3; i++) {
        final y = 0.45 + i * 0.22 + shiftY * 0.5;
        final angle =
            flipX * (i.isEven ? 1 : -1) * (0.12 + rng.nextDouble() * 0.11);
        planks.add(
          PlankSpec(
            x: 0.50 + (rng.nextDouble() - 0.5) * 0.06,
            y: y,
            length: 0.56 + rng.nextDouble() * 0.08,
            angle: angle,
            color: _palette[(levelNumber + i) % _palette.length],
            localHoleXs: const [-0.20, 0.20],
          ),
        );
      }
      break;

    case 2:
      // Asymmetric T-Bridge / Cross-Bar (varies orientation & brace per cycle)
      final topY = 0.48 + shiftY * 0.5;
      final midY = 0.72 + shiftY * 0.5;
      if (cycle.isEven) {
        planks.addAll([
          PlankSpec(
            x: 0.50 + shiftX,
            y: topY,
            length: 0.64,
            angle: 0,
            color: c0,
            localHoleXs: const [-0.22, 0.22],
          ),
          PlankSpec(
            x: 0.50 + shiftX,
            y: midY,
            length: 0.52,
            angle: math.pi / 2,
            color: c1,
            localHoleXs: const [-0.20, 0.20],
          ),
          PlankSpec(
            x: 0.50 + shiftX + 0.06 * flipX,
            y: 0.84 + shiftY * 0.5,
            length: 0.58,
            angle: flipX * (0.18 + (cycle % 3) * 0.07),
            color: c2,
            localHoleXs: const [-0.20, 0.20],
          ),
        ]);
      } else {
        // Cycle 1+ (e.g. Level 16): Inverted T + 2 angled side wings
        planks.addAll([
          PlankSpec(
            x: 0.50 + shiftX,
            y: 0.88 + shiftY * 0.5,
            length: 0.64,
            angle: 0,
            color: c0,
            localHoleXs: const [-0.22, 0.22],
          ),
          PlankSpec(
            x: 0.34 + shiftX,
            y: 0.58 + shiftY * 0.5,
            length: 0.48,
            angle: 0.45,
            color: c1,
            localHoleXs: const [-0.16, 0.16],
          ),
          PlankSpec(
            x: 0.66 + shiftX,
            y: 0.58 + shiftY * 0.5,
            length: 0.48,
            angle: -0.45,
            color: c2,
            localHoleXs: const [-0.16, 0.16],
          ),
        ]);
      }
      break;

    case 3:
      // Inverted Triangle + Center Vertical Bar (varied width/height)
      final wHalf = 0.20 + (cycle % 2) * 0.04;
      final hHalf = 0.19 + ((cycle + 1) % 2) * 0.03;
      final vAngle = math.atan2(hHalf * 2, wHalf);
      final vHalf = math.sqrt(wHalf * wHalf + (hHalf * 2) * (hHalf * 2)) * 0.5;
      final cy = 0.68 + shiftY * 0.5;
      planks.addAll([
        PlankSpec(
          x: 0.50,
          y: cy - hHalf,
          length: wHalf * 2 + 0.14,
          angle: 0,
          color: c0,
          localHoleXs: [-wHalf, wHalf],
        ),
        PlankSpec(
          x: 0.50 - wHalf * 0.5,
          y: cy,
          length: vHalf * 2 + 0.10,
          angle: vAngle,
          color: c1,
          localHoleXs: [-vHalf, vHalf],
        ),
        PlankSpec(
          x: 0.50 + wHalf * 0.5,
          y: cy,
          length: vHalf * 2 + 0.10,
          angle: -vAngle,
          color: c2,
          localHoleXs: [-vHalf, vHalf],
        ),
        PlankSpec(
          x: 0.50,
          y: cy,
          length: hHalf * 2 + 0.14,
          angle: math.pi / 2,
          color: c3,
          localHoleXs: [-hHalf, hHalf],
        ),
      ]);
      break;

    case 4:
      // L-Frame + Crossing Diagonal (distinct from Level 2, min spacing >= 0.12)
      final baseX = 0.50 + shiftX;
      final baseY = 0.68 + shiftY * 0.5;
      planks.addAll([
        PlankSpec(
          x: baseX,
          y: baseY + 0.20,
          length: 0.60,
          angle: 0,
          color: c0,
          localHoleXs: const [-0.21, 0.21],
        ),
        PlankSpec(
          x: baseX - 0.21 * flipX,
          y: baseY,
          length: 0.54,
          angle: math.pi / 2,
          color: c1,
          localHoleXs: const [-0.20, 0.20],
        ),
        PlankSpec(
          x: baseX + 0.07 * flipX,
          y: baseY - 0.04,
          length: 0.48,
          angle: flipX * (0.35 + (cycle % 4) * 0.07),
          color: c2,
          localHoleXs: const [-0.13, 0.13],
        ),
      ]);
      lockedHoles.add(const Offset(0.50, 0.32));
      break;

    case 5:
      // Ladder: 3 Horizontal Bars + Left/Right Vertical Rails (6 shared nuts)
      final topY = 0.46 + shiftY * 0.4;
      final midY = 0.68 + shiftY * 0.4;
      final botY = 0.90 + shiftY * 0.4;
      final halfW = 0.20 + (cycle % 2) * 0.03;
      planks.addAll([
        PlankSpec(
          x: 0.50,
          y: topY,
          length: halfW * 2 + 0.18,
          angle: 0,
          color: c0,
          localHoleXs: [-halfW, halfW],
        ),
        PlankSpec(
          x: 0.50,
          y: midY,
          length: halfW * 2 + 0.18,
          angle: 0,
          color: c1,
          localHoleXs: [-halfW, halfW],
        ),
        PlankSpec(
          x: 0.50,
          y: botY,
          length: halfW * 2 + 0.18,
          angle: 0,
          color: c2,
          localHoleXs: [-halfW, halfW],
        ),
        PlankSpec(
          x: 0.50 - halfW,
          y: midY,
          length: 0.56,
          angle: math.pi / 2,
          color: c3,
          localHoleXs: const [-0.22, 0.0, 0.22],
        ),
        PlankSpec(
          x: 0.50 + halfW,
          y: midY,
          length: 0.56,
          angle: math.pi / 2,
          color: c4,
          localHoleXs: const [-0.22, 0.0, 0.22],
        ),
      ]);
      break;

    case 6:
      // Double-V / Hourglass (5 shared nuts, varied height & width per cycle)
      final hStep = 0.18 + (cycle % 4) * 0.025;
      final hWidth = 0.20 + (cycle % 3) * 0.02;
      final hAngle = math.atan2(hStep, hWidth);
      final hHalf = math.sqrt(hWidth * hWidth + hStep * hStep) * 0.5;
      final cy = 0.68 + shiftY * 0.4;
      final cx = 0.50 + shiftX * 0.5;
      planks.addAll([
        PlankSpec(
          x: cx,
          y: cy - hStep,
          length: hWidth * 2 + 0.12,
          angle: 0,
          color: c0,
          localHoleXs: [-hWidth, hWidth],
        ),
        PlankSpec(
          x: cx,
          y: cy + hStep,
          length: hWidth * 2 + 0.12,
          angle: 0,
          color: c1,
          localHoleXs: [-hWidth, hWidth],
        ),
        PlankSpec(
          x: cx - hWidth * 0.5,
          y: cy - hStep * 0.5,
          length: hHalf * 2 + 0.10,
          angle: hAngle,
          color: c2,
          localHoleXs: [-hHalf, hHalf],
        ),
        PlankSpec(
          x: cx + hWidth * 0.5,
          y: cy - hStep * 0.5,
          length: hHalf * 2 + 0.10,
          angle: -hAngle,
          color: c3,
          localHoleXs: [-hHalf, hHalf],
        ),
        PlankSpec(
          x: cx - hWidth * 0.5,
          y: cy + hStep * 0.5,
          length: hHalf * 2 + 0.10,
          angle: -hAngle,
          color: c4,
          localHoleXs: [-hHalf, hHalf],
        ),
      ]);
      break;

    default:
      // Asymmetric 2x3 Grid (for cycle >= 1) or Rotated 3-bar Starburst
      if (cycle == 0) {
        // 3 rotated planks (distinct from Level 3 by vertical + tilted combo)
        planks.addAll([
          PlankSpec(
            x: 0.50 + shiftX,
            y: 0.68 + shiftY * 0.5,
            length: 0.60,
            angle: math.pi / 2,
            color: c0,
            localHoleXs: const [-0.22, 0.22],
          ),
          PlankSpec(
            x: 0.50 + shiftX,
            y: 0.68 + shiftY * 0.5,
            length: 0.60,
            angle: 0.48,
            color: c1,
            localHoleXs: const [-0.22, 0.22],
          ),
          PlankSpec(
            x: 0.50 + shiftX,
            y: 0.68 + shiftY * 0.5,
            length: 0.60,
            angle: -0.48,
            color: c2,
            localHoleXs: const [-0.22, 0.22],
          ),
        ]);
      } else {
        // 2x3 Grid with varied spacing
        final colW = 0.20 + (cycle % 2) * 0.03;
        final rowH = 0.16 + ((cycle + 1) % 2) * 0.03;
        final cy = 0.69 + shiftY * 0.4;
        planks.addAll([
          PlankSpec(
            x: 0.50,
            y: cy - rowH,
            length: colW * 2 + 0.20,
            angle: 0,
            color: c0,
            localHoleXs: [-colW, 0.0, colW],
          ),
          PlankSpec(
            x: 0.50,
            y: cy + rowH,
            length: colW * 2 + 0.20,
            angle: 0,
            color: c1,
            localHoleXs: [-colW, 0.0, colW],
          ),
          PlankSpec(
            x: 0.50 - colW,
            y: cy,
            length: rowH * 2 + 0.14,
            angle: math.pi / 2,
            color: c2,
            localHoleXs: [-rowH, rowH],
          ),
          PlankSpec(
            x: 0.50,
            y: cy,
            length: rowH * 2 + 0.14,
            angle: math.pi / 2,
            color: c3,
            localHoleXs: [-rowH, rowH],
          ),
          PlankSpec(
            x: 0.50 + colW,
            y: cy,
            length: rowH * 2 + 0.14,
            angle: math.pi / 2,
            color: c4,
            localHoleXs: [-rowH, rowH],
          ),
        ]);
        lockedHoles.add(const Offset(0.50, 0.32));
      }
      break;
  }

  return StageSpec(
    planks: planks,
    extraHoles: extraHoles,
    lockedExtraHoles: lockedHoles,
  );
}
