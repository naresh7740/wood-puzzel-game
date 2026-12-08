import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'dashboard.dart';
import 'models.dart';
import 'sound_manager.dart';

void main() => runApp(const ScrewGame());

class ScrewGame extends StatelessWidget {
  const ScrewGame({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: DashboardScreen(),
    );
  }
}

class PuzzleHome extends StatefulWidget {
  final int initialLevel;
  final int initialCoins;
  final BoardTheme theme;

  const PuzzleHome({
    super.key,
    this.initialLevel = 1,
    this.initialCoins = 0,
    this.theme = const BoardTheme(
      name: 'Classic Oak',
      price: 0,
      boardGradient: [Color(0xFFE7B678), Color(0xFFD69F5C), Color(0xFFE4AF6F)],
      boardBorder: Color(0xFF8C5327),
      grainColor: Color(0x288A5122),
    ),
  });

  @override
  State<PuzzleHome> createState() => _PuzzleHomeState();
}

class _PuzzleHomeState extends State<PuzzleHome>
    with SingleTickerProviderStateMixin {
  final List<Plank> planks = [];
  final List<BoardHole> holes = [];
  final List<ScrewState> screws = [];
  final List<MoveRecord> history = [];
  final List<Particle> particles = [];
  final math.Random rng = math.Random();

  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  late int levelNumber; // 1-based, unlimited
  int? _loadedLevelNumber;
  late int coins;

  int? selectedScrewId;
  int? draggedScrewId;
  Offset? dragWorldPos;
  int? hoveredHoleId;

  bool levelCompleted = false;
  bool noSpaceLeft = false;
  bool pendingDeadlockCheck = false;
  bool paused = false;

  String? toastMessage;
  bool toastIsWarning = false;
  double toastTimer = 0;

  double tutorialPulse = 0;

  @override
  void initState() {
    super.initState();
    levelNumber = widget.initialLevel;
    coins = widget.initialCoins;
    SoundManager.instance.init();
    _ticker = createTicker(_onTick)..start();
    _loadStage();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  StageSpec get currentStage => getLevelStage(levelNumber);

  void _loadStage({bool force = false}) {
    if (!force && _loadedLevelNumber == levelNumber) return;
    _loadedLevelNumber = levelNumber;

    planks.clear();
    holes.clear();
    screws.clear();
    history.clear();
    particles.clear();

    selectedScrewId = null;
    draggedScrewId = null;
    dragWorldPos = null;
    hoveredHoleId = null;
    levelCompleted = false;
    noSpaceLeft = false;
    pendingDeadlockCheck = false;
    toastMessage = null;

    final spec = currentStage;

    // 1. Create planks and attach screws at shared or new board holes.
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
        int holeId = _findHoleNear(pos, 0.032);
        if (holeId == -1) {
          holeId = holes.length;
          holes.add(BoardHole(pos));
        }

        int? screwId = holes[holeId].screwId;
        if (screwId == null) {
          screwId = screws.length;
          screws.add(ScrewState(holeId));
          holes[holeId].screwId = screwId;
        }
        plank.attachedScrewIds[slot] = screwId;
      }

      planks.add(plank);
    }

    // 2. Add extra empty holes.
    for (final pos in spec.extraHoles) {
      if (_findHoleNear(pos, 0.018) == -1) {
        holes.add(BoardHole(pos));
      }
    }

    // 3. Add locked (+) extra holes.
    for (final pos in spec.lockedExtraHoles) {
      if (_findHoleNear(pos, 0.018) == -1) {
        holes.add(BoardHole(pos, isExtraLocked: true));
      }
    }

    setState(() {});
  }

  int _findHoleNear(Offset pos, double radius) {
    for (int i = 0; i < holes.length; i++) {
      if ((holes[i].position - pos).distance < radius) {
        return i;
      }
    }
    return -1;
  }

  void _onTick(Duration elapsed) {
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }
    final dt = ((elapsed - _lastTick).inMicroseconds / 1000000.0)
        .clamp(0.0, 0.033);
    _lastTick = elapsed;

    if (paused) return;

    bool needsRepaint = false;
    if (currentStage.isTutorial) {
      tutorialPulse += dt * 4.0;
      needsRepaint = true;
    }

    if (toastTimer > 0) {
      toastTimer -= dt;
      if (toastTimer <= 0) {
        toastMessage = null;
      }
      needsRepaint = true;
    }

    // Step 2D physics for planks
    for (int pIdx = 0; pIdx < planks.length; pIdx++) {
      final p = planks[pIdx];
      if (p.fallen) continue;

      final count = p.attachedCount;
      if (count >= 2) {
        p.vx = 0;
        p.vy = 0;
        p.angularVelocity = 0;
        continue;
      }

      if (count == 1) {
        // Pendulum rotation around the single remaining screw
        final slot = p.attachedScrewIds.indexWhere((id) => id != null);
        final pivotScrewId = p.attachedScrewIds[slot]!;
        final pivot = holes[screws[pivotScrewId].holeId].position;
        final lx = p.localHoleXs[slot];

        // Torque due to gravity pulling center of mass downward (+y)
        final torque = (p.x - pivot.dx) * 28.0;
        if (torque.abs() > 0.001 || p.angularVelocity.abs() > 0.001) {
          p.angularVelocity += torque * dt;
          p.angularVelocity *= math.pow(0.28, dt).toDouble();

          final nextAngle = p.angle + p.angularVelocity * dt;
          final nextX = pivot.dx - lx * math.cos(nextAngle);
          final nextY = pivot.dy - lx * math.sin(nextAngle);

          if (!_collidesWithOtherScrews(
              p, nextX, nextY, nextAngle, pivotScrewId)) {
            p.angle = nextAngle;
            p.x = nextX;
            p.y = nextY;
          } else {
            p.angularVelocity = -p.angularVelocity * 0.18;
            if (p.angularVelocity.abs() < 0.08) {
              p.angularVelocity = 0;
            }
          }
          needsRepaint = true;
        }
      } else {
        // 0 screws: free fall off the screen
        p.vy += 3.6 * dt;
        p.x += p.vx * dt;
        p.y += p.vy * dt;
        p.angle += p.angularVelocity * dt;
        needsRepaint = true;

        if (p.y > boardWorldHeight + 0.25) {
          p.fallen = true;
          if (!p.rewarded) {
            p.rewarded = true;
            coins += 1;
            SoundManager.instance.playPlankFall();
            SoundManager.instance.playCoin();
            _spawnBurst(
              Offset(p.x.clamp(0.15, 0.85), boardWorldHeight - 0.04),
              const Color(0xFFFFD54F),
              12,
            );
          }
        }
      }
    }

    // Update particles
    for (int i = particles.length - 1; i >= 0; i--) {
      final pt = particles[i];
      pt.life -= dt;
      if (pt.life <= 0) {
        particles.removeAt(i);
      } else {
        pt.velocity += Offset(0, 1.8 * dt);
        pt.position += pt.velocity * dt;
      }
      needsRepaint = true;
    }

    // Deferred deadlock evaluation after swinging planks settle (AUD-003)
    if (pendingDeadlockCheck && !levelCompleted) {
      final anySwinging = planks.any(
        (p) => !p.fallen && p.attachedCount == 1 && p.angularVelocity.abs() > 0.05,
      );
      final anyFalling = planks.any((p) => !p.fallen && p.attachedCount == 0);
      if (!anySwinging && !anyFalling) {
        pendingDeadlockCheck = false;
        if (!planks.every((p) => p.fallen) && !_hasAnyValidMove()) {
          noSpaceLeft = true;
          SoundManager.instance.playError();
          _showToast('No space left!', warning: true);
        } else {
          noSpaceLeft = false;
        }
        needsRepaint = true;
      }
    }

    // Check level completion
    if (!levelCompleted && planks.every((p) => p.fallen)) {
      _onLevelCleared();
      needsRepaint = true;
    }

    if (needsRepaint && mounted) {
      setState(() {});
    }
  }

  bool _collidesWithOtherScrews(
    Plank p,
    double cx,
    double cy,
    double angle,
    int ignoreScrewId,
  ) {
    final cosA = math.cos(angle);
    final sinA = math.sin(angle);
    final halfL = p.length * 0.5;
    final halfT = p.thickness * 0.5;
    const screwRadius = 0.032;

    for (int i = 0; i < screws.length; i++) {
      if (i == ignoreScrewId) continue;
      final sPos = holes[screws[i].holeId].position;
      final dx = sPos.dx - cx;
      final dy = sPos.dy - cy;
      final localX = dx * cosA + dy * sinA;
      final localY = -dx * sinA + dy * cosA;

      final clampedX = localX.clamp(-halfL, halfL);
      final clampedY = localY.clamp(-halfT, halfT);
      final distX = localX - clampedX;
      final distY = localY - clampedY;
      if (distX * distX + distY * distY < screwRadius * screwRadius) {
        return true;
      }
    }
    return false;
  }

  bool _isScrewBlocked(int screwId) {
    final pos = holes[screws[screwId].holeId].position;

    // A screw is blocked if any higher-layer plank covers it WITHOUT being
    // attached to it, OR if any plank covers it and isn't pinned by it.
    int highestAttachedPlank = -1;
    for (int i = planks.length - 1; i >= 0; i--) {
      if (planks[i].fallen) continue;
      if (planks[i].attachedScrewIds.contains(screwId)) {
        highestAttachedPlank = i;
        break;
      }
    }

    for (int i = planks.length - 1; i > highestAttachedPlank; i--) {
      final p = planks[i];
      if (p.fallen) continue;
      if (p.containsPoint(pos, padding: 0.01)) {
        return true;
      }
    }
    return false;
  }

  int? _alignedPlankSlot(Plank p, Offset pos) {
    for (int slot = 0; slot < p.localHoleXs.length; slot++) {
      if ((p.worldHolePosition(slot) - pos).distance < 0.028) {
        return slot;
      }
    }
    return null;
  }

  bool _isEmptyHoleAvailable(int holeId) {
    final h = holes[holeId];
    if (!h.active || h.isExtraLocked || h.screwId != null) return false;
    for (final p in planks) {
      if (p.fallen) continue;
      if (p.containsPoint(h.position, padding: 0.012)) {
        // Aligned plank cutout hole allows placing a screw through it.
        if (_alignedPlankSlot(p, h.position) == null) {
          return false;
        }
      }
    }
    return true;
  }

  bool _hasAnyValidMove() {
    bool anyEmpty = false;
    for (int i = 0; i < holes.length; i++) {
      if (_isEmptyHoleAvailable(i)) {
        anyEmpty = true;
        break;
      }
    }
    if (!anyEmpty) return false;

    for (int i = 0; i < screws.length; i++) {
      if (!_isScrewBlocked(i)) return true;
    }
    return false;
  }

  void _onLevelCleared() {
    if (levelCompleted) return;
    levelCompleted = true;
    coins += 8;
    SoundManager.instance.playLevelComplete();
    SoundManager.instance.saveProgress(level: levelNumber + 1, coins: coins);
    _spawnConfetti();
  }

  void _spawnBurst(Offset worldPos, Color color, int count) {
    for (int i = 0; i < count; i++) {
      final angle = rng.nextDouble() * math.pi * 2;
      final speed = 0.25 + rng.nextDouble() * 0.65;
      particles.add(
        Particle(
          position: worldPos,
          velocity: Offset(math.cos(angle) * speed, math.sin(angle) * speed - 0.3),
          color: color,
          size: 3.5 + rng.nextDouble() * 3.5,
          maxLife: 0.45 + rng.nextDouble() * 0.35,
          isStar: true,
        ),
      );
    }
  }

  void _spawnConfetti() {
    const colors = [
      Color(0xFFFF5252),
      Color(0xFFFFD740),
      Color(0xFF69F0AE),
      Color(0xFF40C4FF),
      Color(0xFFE040FB),
    ];
    for (int i = 0; i < 42; i++) {
      particles.add(
        Particle(
          position: Offset(0.2 + rng.nextDouble() * 0.6, 0.25 + rng.nextDouble() * 0.3),
          velocity: Offset(
            (rng.nextDouble() - 0.5) * 1.4,
            -0.8 - rng.nextDouble() * 0.9,
          ),
          color: colors[i % colors.length],
          size: 4 + rng.nextDouble() * 4,
          maxLife: 1.4 + rng.nextDouble() * 0.8,
        ),
      );
    }
  }

  void _showToast(String msg, {bool warning = false}) {
    setState(() {
      toastMessage = msg;
      toastIsWarning = warning;
      toastTimer = 2.0;
    });
  }

  Offset _toWorld(Offset local, double width) {
    return Offset(local.dx / width, local.dy / width);
  }

  int? _findScrewAt(Offset worldPos) {
    for (int i = screws.length - 1; i >= 0; i--) {
      final hole = holes[screws[i].holeId];
      if (!hole.active) continue;
      if ((worldPos - hole.position).distance < 0.085) {
        return i;
      }
    }
    return null;
  }

  int? _findAvailableHoleAt(Offset worldPos, {double radius = 0.095}) {
    int? bestId;
    double bestDist = radius;
    for (int i = 0; i < holes.length; i++) {
      if (!_isEmptyHoleAvailable(i)) continue;
      final d = (worldPos - holes[i].position).distance;
      if (d < bestDist) {
        bestDist = d;
        bestId = i;
      }
    }
    return bestId;
  }

  int? _findLockedHoleAt(Offset worldPos) {
    for (int i = 0; i < holes.length; i++) {
      if (!holes[i].isExtraLocked) continue;
      if ((worldPos - holes[i].position).distance < 0.085) {
        return i;
      }
    }
    return null;
  }

  void _handleTap(Offset local, double width) {
    if (levelCompleted || paused) return;
    final world = _toWorld(local, width);

    final lockedId = _findLockedHoleAt(world);
    if (lockedId != null) {
      SoundManager.instance.playCoin();
      setState(() {
        holes[lockedId].isExtraLocked = false;
        noSpaceLeft = false;
        _spawnBurst(holes[lockedId].position, const Color(0xFF69F0AE), 10);
      });
      return;
    }

    // 2. If a screw is already selected, try placing it into tapped empty hole
    if (selectedScrewId != null) {
      final targetHole = _findAvailableHoleAt(world);
      if (targetHole != null) {
        _moveScrew(selectedScrewId!, targetHole);
        return;
      }
    }

    // 3. Otherwise, tap a screw to select/deselect it
    final tappedScrew = _findScrewAt(world);
    if (tappedScrew != null) {
      if (_isScrewBlocked(tappedScrew)) {
        SoundManager.instance.playError();
        _showToast('Screw is blocked by a plank!', warning: true);
        return;
      }
      SoundManager.instance.playScrewPick();
      setState(() {
        if (selectedScrewId == tappedScrew) {
          selectedScrewId = null;
        } else {
          selectedScrewId = tappedScrew;
          _spawnBurst(
            holes[screws[tappedScrew].holeId].position,
            const Color(0xFFFFD54F),
            6,
          );
        }
      });
    } else if (selectedScrewId != null) {
      setState(() => selectedScrewId = null);
    }
  }

  void _handlePanStart(Offset local, double width) {
    if (levelCompleted || paused) return;
    final world = _toWorld(local, width);
    final screwId = _findScrewAt(world);
    if (screwId == null) return;

    if (_isScrewBlocked(screwId)) {
      SoundManager.instance.playError();
      _showToast('Screw is blocked by a plank!', warning: true);
      return;
    }

    SoundManager.instance.playScrewPick();
    setState(() {
      selectedScrewId = null;
      draggedScrewId = screwId;
      dragWorldPos = world;
      hoveredHoleId = _findAvailableHoleAt(world);
      _spawnBurst(holes[screws[screwId].holeId].position, const Color(0xFFFFD54F), 5);
    });
  }

  void _handlePanUpdate(Offset local, double width) {
    if (draggedScrewId == null) return;
    final world = Offset(
      (local.dx / width).clamp(0.05, 0.95),
      (local.dy / width).clamp(0.05, boardWorldHeight - 0.05),
    );
    setState(() {
      dragWorldPos = world;
      hoveredHoleId = _findAvailableHoleAt(world);
    });
  }

  void _handlePanEnd() {
    if (draggedScrewId == null) return;
    final screwId = draggedScrewId!;
    final target = hoveredHoleId;
    draggedScrewId = null;
    dragWorldPos = null;
    hoveredHoleId = null;

    if (target != null) {
      _moveScrew(screwId, target);
    } else {
      setState(() {});
    }
  }

  void _moveScrew(int screwId, int targetHoleId) {
    final screw = screws[screwId];
    final fromHoleId = screw.holeId;
    if (fromHoleId == targetHoleId) return;

    final detached = <PlankDetachSnapshot>[];
    for (int pIdx = 0; pIdx < planks.length; pIdx++) {
      final p = planks[pIdx];
      if (p.fallen) continue;
      for (int slot = 0; slot < p.attachedScrewIds.length; slot++) {
        if (p.attachedScrewIds[slot] == screwId) {
          detached.add(
            PlankDetachSnapshot(
              plankId: pIdx,
              slotIndex: slot,
              x: p.x,
              y: p.y,
              angle: p.angle,
            ),
          );
          p.attachedScrewIds[slot] = null;
          if (p.attachedCount == 0) {
            p.angularVelocity = (rng.nextDouble() - 0.5) * 2.5;
          }
        }
      }
    }

    holes[fromHoleId].screwId = null;
    holes[targetHoleId].screwId = screwId;
    screw.holeId = targetHoleId;

    // If the target hole aligns with any plank's cutout hole, pin that plank.
    final reattached = <({int plankId, int slotIndex})>[];
    final targetPos = holes[targetHoleId].position;
    for (int pIdx = 0; pIdx < planks.length; pIdx++) {
      final p = planks[pIdx];
      if (p.fallen) continue;
      final slot = _alignedPlankSlot(p, targetPos);
      if (slot != null && p.attachedScrewIds[slot] == null) {
        p.attachedScrewIds[slot] = screwId;
        p.vx = 0;
        p.vy = 0;
        p.angularVelocity = 0;
        reattached.add((plankId: pIdx, slotIndex: slot));
      }
    }

    history.add(
      MoveRecord(
        screwId: screwId,
        fromHoleId: fromHoleId,
        toHoleId: targetHoleId,
        detached: detached,
        reattached: reattached,
      ),
    );

    selectedScrewId = null;
    noSpaceLeft = false;

    SoundManager.instance.playScrewPlace();
    _spawnBurst(holes[targetHoleId].position, const Color(0xFFFFD54F), 8);

    // Defer deadlock check until any swinging/falling planks settle (AUD-003)
    pendingDeadlockCheck = true;

    setState(() {});
  }

  void _undoMove() {
    if (history.isEmpty || levelCompleted) {
      SoundManager.instance.playError();
      _showToast('No actions to undo!');
      return;
    }
    SoundManager.instance.playButton();

    final move = history.removeLast();
    final screw = screws[move.screwId];

    holes[move.toHoleId].screwId = null;
    holes[move.fromHoleId].screwId = move.screwId;
    screw.holeId = move.fromHoleId;

    for (final r in move.reattached) {
      planks[r.plankId].attachedScrewIds[r.slotIndex] = null;
    }

    for (final snap in move.detached) {
      final p = planks[snap.plankId];
      p.attachedScrewIds[snap.slotIndex] = move.screwId;
      p.x = snap.x;
      p.y = snap.y;
      p.angle = snap.angle;
      p.vx = 0;
      p.vy = 0;
      p.angularVelocity = 0;
      p.fallen = false;
    }

    selectedScrewId = null;
    noSpaceLeft = false;
    setState(() {});
  }

  void _addExtraHole() {
    final lockedIdx = holes.indexWhere((h) => h.isExtraLocked);
    if (lockedIdx != -1) {
      SoundManager.instance.playCoin();
      setState(() {
        holes[lockedIdx].isExtraLocked = false;
        noSpaceLeft = false;
        _spawnBurst(holes[lockedIdx].position, const Color(0xFF69F0AE), 10);
      });
      return;
    }

    // Add a new top hole if space allows
    const candidates = [
      Offset(0.18, 0.14),
      Offset(0.38, 0.14),
      Offset(0.62, 0.14),
      Offset(0.82, 0.14),
    ];
    for (final pos in candidates) {
      if (_findHoleNear(pos, 0.08) == -1) {
        SoundManager.instance.playCoin();
        setState(() {
          holes.add(BoardHole(pos));
          noSpaceLeft = false;
          _spawnBurst(pos, const Color(0xFF69F0AE), 10);
        });
        return;
      }
    }
    SoundManager.instance.playError();
    _showToast('Extra holes already added!');
  }

  void _removeOneScrew() {
    if (levelCompleted || paused) return;
    // Prefer removing an unblocked screw; if none, remove any screw
    int? targetId;
    for (int i = 0; i < screws.length; i++) {
      if (holes[screws[i].holeId].active && !_isScrewBlocked(i)) {
        targetId = i;
        break;
      }
    }
    if (targetId == null) {
      SoundManager.instance.playError();
      _showToast('No screw to remove!', warning: true);
      return;
    }

    final screwId = targetId;
    final fromHoleId = screws[screwId].holeId;
    final pos = holes[fromHoleId].position;

    for (final p in planks) {
      if (p.fallen) continue;
      for (int slot = 0; slot < p.attachedScrewIds.length; slot++) {
        if (p.attachedScrewIds[slot] == screwId) {
          p.attachedScrewIds[slot] = null;
          if (p.attachedCount == 0) {
            p.angularVelocity = (rng.nextDouble() - 0.5) * 2.5;
          }
        }
      }
    }

    holes[fromHoleId].screwId = null;
    holes[fromHoleId].active = false;
    selectedScrewId = null;
    noSpaceLeft = false;
    pendingDeadlockCheck = true;

    SoundManager.instance.playScrewPick();
    _spawnBurst(pos, const Color(0xFFFF5252), 10);
    setState(() {});
  }

  void _showHint() {
    if (!_hasAnyValidMove()) {
      SoundManager.instance.playError();
      _showToast('No available move!', warning: true);
      return;
    }
    for (int i = 0; i < screws.length; i++) {
      if (!_isScrewBlocked(i)) {
        SoundManager.instance.playScrewPick();
        setState(() {
          selectedScrewId = i;
          _spawnBurst(holes[screws[i].holeId].position, const Color(0xFF69F0AE), 8);
        });
        _showToast('Tap or drag the glowing screw to an empty hole!');
        return;
      }
    }
    SoundManager.instance.playError();
    _showToast('No available move!', warning: true);
  }

  void _nextLevel() {
    if (!levelCompleted) return;
    SoundManager.instance.playButton();
    setState(() {
      levelNumber++;
    });
    _loadStage();
  }

  void _returnToDashboard({bool completed = false}) {
    SoundManager.instance.playButton();
    Navigator.of(context).pop((
      nextLevel: completed ? levelNumber + 1 : levelNumber,
      coins: coins,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: levelBackdropGradient(levelNumber),
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  _buildTopBar(),
                  if (currentStage.isTutorial) _buildTutorialBanner(),
                  Expanded(
                    child: Center(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final width = math.min(
                            constraints.maxWidth - 28,
                            constraints.maxHeight * boardAspect,
                          );
                          final height = width / boardAspect;

                          return SizedBox(
                            width: width,
                            height: height,
                            child: GestureDetector(
                              onTapUp: (d) => _handleTap(d.localPosition, width),
                              onPanStart: (d) =>
                                  _handlePanStart(d.localPosition, width),
                              onPanUpdate: (d) =>
                                  _handlePanUpdate(d.localPosition, width),
                              onPanEnd: (_) => _handlePanEnd(),
                              onPanCancel: () => _handlePanEnd(),
                              child: CustomPaint(
                                painter: WoodBoardPainter(
                                  planks: planks,
                                  holes: holes,
                                  screws: screws,
                                  particles: particles,
                                  theme: widget.theme,
                                  selectedScrewId: selectedScrewId,
                                  draggedScrewId: draggedScrewId,
                                  dragWorldPos: dragWorldPos,
                                  hoveredHoleId: hoveredHoleId,
                                  isTutorial: currentStage.isTutorial,
                                  tutorialPulse: tutorialPulse,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  _buildBottomBar(),
                  const SizedBox(height: 12),
                ],
              ),

              // Toast / Warning Banner ("No space left!", "No actions to undo!")
              if (toastMessage != null)
                Positioned(
                  top: 120,
                  left: 24,
                  right: 24,
                  child: _buildToastBanner(toastMessage!, toastIsWarning),
                ),

              // "GREAT!" Level Complete Overlay
              if (levelCompleted) _buildLevelCompleteOverlay(),

              // Pause Overlay
              if (paused) _buildPauseOverlay(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Row(
        children: [
          GestureDetector(
            onTap: () {
              SoundManager.instance.playButton();
              setState(() => paused = !paused);
            },
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.22),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white54, width: 1.5),
              ),
              child: const Icon(Icons.pause_rounded, color: Colors.white, size: 28),
            ),
          ),
          Expanded(
            child: Center(
              child: Text(
                'LEVEL $levelNumber',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.6,
                  shadows: [
                    Shadow(color: Colors.black26, offset: Offset(0, 2), blurRadius: 4),
                  ],
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.22),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white38),
            ),
            child: Row(
              children: [
                const Icon(Icons.monetization_on, color: Color(0xFFFFD54F), size: 22),
                const SizedBox(width: 5),
                Text(
                  '$coins',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTutorialBanner() {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 4)),
        ],
      ),
      child: RichText(
        text: const TextSpan(
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          children: [
            TextSpan(text: 'Tap ', style: TextStyle(color: Color(0xFF1E88E5))),
            TextSpan(
              text: 'or drag to place screw.',
              style: TextStyle(color: Color(0xFF3E2723)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _boosterButton(
            icon: Icons.undo_rounded,
            label: 'UNDO',
            badge: history.isNotEmpty ? '${history.length}' : null,
            onTap: _undoMove,
          ),
          _boosterButton(
            icon: Icons.add_circle_outline_rounded,
            label: 'HOLE +1',
            onTap: _addExtraHole,
          ),
          _boosterButton(
            icon: Icons.build_rounded,
            label: 'REMOVE',
            onTap: _removeOneScrew,
          ),
          _boosterButton(
            icon: Icons.lightbulb_outline_rounded,
            label: 'HINT',
            onTap: _showHint,
          ),
          _boosterButton(
            icon: Icons.refresh_rounded,
            label: 'RESTART',
            onTap: () => _loadStage(force: true),
          ),
        ],
      ),
    );
  }

  Widget _boosterButton({
    required IconData icon,
    required String label,
    String? badge,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 60,
                height: 56,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFC168), Color(0xFFF39C3D)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: const Color(0xFF8D4E1E), width: 2.5),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black38,
                      blurRadius: 5,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(icon, color: const Color(0xFF5D3212), size: 30),
              ),
              if (badge != null)
                Positioned(
                  right: -5,
                  bottom: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE53935),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToastBanner(String text, bool warning) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: BoxDecoration(
          color: warning
              ? const Color(0xFFD32F2F).withOpacity(0.95)
              : Colors.black.withOpacity(0.82),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white70, width: 1.5),
          boxShadow: const [
            BoxShadow(color: Colors.black38, blurRadius: 10, offset: Offset(0, 4)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (warning) ...[
              const Icon(Icons.warning_amber_rounded, color: Colors.amber, size: 22),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLevelCompleteOverlay() {
    return Container(
      color: Colors.black.withOpacity(0.45),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Cute wooden screw-block mascot
            Container(
              width: 98,
              height: 102,
              decoration: BoxDecoration(
                color: const Color(0xFFE4AA65),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFF6D3E19), width: 3.5),
                boxShadow: const [
                  BoxShadow(color: Colors.black38, blurRadius: 12, offset: Offset(0, 6)),
                ],
              ),
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: EdgeInsets.all(6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('😄', style: TextStyle(fontSize: 38)),
                      Text(
                        '+8 COINS',
                        style: TextStyle(
                          color: Color(0xFF5D3212),
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 42, vertical: 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFC154), Color(0xFFEB8E27)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFF7D4313), width: 3),
                boxShadow: const [
                  BoxShadow(color: Colors.black45, blurRadius: 12, offset: Offset(0, 5)),
                ],
              ),
              child: const Text(
                'GREAT!',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                  shadows: [
                    Shadow(color: Color(0xFF7D4313), offset: Offset(0, 3)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),
            ElevatedButton(
              onPressed: _nextLevel,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4CD964),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 38, vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: const BorderSide(color: Colors.white, width: 2.5),
                ),
                elevation: 8,
              ),
              child: const Text(
                'NEXT LEVEL',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => _returnToDashboard(completed: true),
              child: const Text(
                'DASHBOARD',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPauseOverlay() {
    return Container(
      color: Colors.black54,
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(24),
          margin: const EdgeInsets.symmetric(horizontal: 36),
          decoration: BoxDecoration(
            color: const Color(0xFFE7B374),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFF7A451C), width: 3.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'PAUSED',
                style: TextStyle(
                  color: Color(0xFF5A2F10),
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 18),
              ElevatedButton(
                onPressed: () => setState(() => paused = false),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4CD964),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(180, 46),
                ),
                child: const Text('RESUME', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
              const SizedBox(height: 10),
              ElevatedButton(
                onPressed: () {
                  SoundManager.instance.playButton();
                  paused = false;
                  _loadStage(force: true);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF39C3D),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(180, 46),
                ),
                child: const Text('RESTART STAGE', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
              const SizedBox(height: 10),
              ElevatedButton(
                onPressed: () => _returnToDashboard(completed: false),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF199CE4),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(180, 46),
                ),
                child: const Text('DASHBOARD', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WoodBoardPainter extends CustomPainter {
  final List<Plank> planks;
  final List<BoardHole> holes;
  final List<ScrewState> screws;
  final List<Particle> particles;
  final BoardTheme theme;
  final int? selectedScrewId;
  final int? draggedScrewId;
  final Offset? dragWorldPos;
  final int? hoveredHoleId;
  final bool isTutorial;
  final double tutorialPulse;

  WoodBoardPainter({
    required this.planks,
    required this.holes,
    required this.screws,
    required this.particles,
    required this.theme,
    this.selectedScrewId,
    this.draggedScrewId,
    this.dragWorldPos,
    this.hoveredHoleId,
    required this.isTutorial,
    required this.tutorialPulse,
  });

  Offset _px(Offset world, double width) =>
      Offset(world.dx * width, world.dy * width);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final boardRect = Rect.fromLTWH(4, 4, size.width - 8, size.height - 8);
    final boardRRect = RRect.fromRectAndRadius(boardRect, const Radius.circular(18));

    // Board drop shadow
    canvas.drawRRect(
      boardRRect.shift(const Offset(0, 6)),
      Paint()
        ..color = Colors.black38
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    // Wooden board fill
    canvas.drawRRect(
      boardRRect,
      Paint()
        ..shader = LinearGradient(
          colors: theme.boardGradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(boardRect),
    );

    // Vertical wood grain
    final grainPaint = Paint()
      ..color = theme.grainColor
      ..strokeWidth = 1.4;
    for (int i = 1; i < 24; i++) {
      final gx = 10 + (size.width - 20) * i / 24;
      canvas.drawLine(
        Offset(gx, 10),
        Offset(gx + math.sin(i * 0.9) * 3, size.height - 10),
        grainPaint,
      );
    }

    // Board border
    canvas.drawRRect(
      boardRRect,
      Paint()
        ..color = theme.boardBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5,
    );

    // Draw board holes
    for (int i = 0; i < holes.length; i++) {
      final h = holes[i];
      if (!h.active) continue;
      final center = _px(h.position, w);
      final holeRadius = w * 0.036;

      final isHovered = i == hoveredHoleId;
      final isTargetHint = (selectedScrewId != null || draggedScrewId != null) &&
          !h.isExtraLocked &&
          h.screwId == null;

      if (isHovered) {
        canvas.drawCircle(
          center,
          holeRadius * 1.75,
          Paint()..color = const Color(0xFF4CD964).withOpacity(0.45),
        );
        canvas.drawCircle(
          center,
          holeRadius * 1.45,
          Paint()
            ..color = const Color(0xFF69F0AE)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      } else if (isTargetHint) {
        canvas.drawCircle(
          center,
          holeRadius * 1.35,
          Paint()
            ..color = Colors.white.withOpacity(0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8,
        );
      }

      // Recessed hole rim
      canvas.drawCircle(center, holeRadius, Paint()..color = const Color(0xFF6B4426));
      canvas.drawCircle(
        center.translate(0, 1.5),
        holeRadius * 0.78,
        Paint()..color = const Color(0xFFE7DFD3),
      );

      if (h.isExtraLocked) {
        // Green (+) badge for locked extra hole
        final badgeCenter = center.translate(holeRadius * 0.85, -holeRadius * 0.85);
        canvas.drawCircle(badgeCenter, 8, Paint()..color = const Color(0xFF2CB85C));
        final plusPaint = Paint()
          ..color = Colors.white
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(badgeCenter.translate(-3.5, 0), badgeCenter.translate(3.5, 0), plusPaint);
        canvas.drawLine(badgeCenter.translate(0, -3.5), badgeCenter.translate(0, 3.5), plusPaint);
      }
    }

    // Draw planks
    for (final p in planks) {
      if (p.fallen) continue;
      final center = _px(Offset(p.x, p.y), w);
      final pw = p.length * w;
      final ph = p.thickness * w;
      final rect = Rect.fromCenter(center: Offset.zero, width: pw, height: ph);
      final shape = RRect.fromRectAndRadius(rect, Radius.circular(ph * 0.25));

      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(p.angle);

      // Shadow
      canvas.drawRRect(
        shape.shift(const Offset(2, 5)),
        Paint()
          ..color = Colors.black38
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );

      // Plank body
      canvas.drawRRect(
        shape,
        Paint()
          ..shader = LinearGradient(
            colors: [
              Color.lerp(p.color, Colors.white, 0.14)!,
              p.color,
              Color.lerp(p.color, Colors.black, 0.16)!,
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ).createShader(rect),
      );

      // Plank wood grain lines
      final linePaint = Paint()
        ..color = Colors.white.withOpacity(0.18)
        ..strokeWidth = 1.1;
      canvas.drawLine(Offset(-pw * 0.42, -ph * 0.22), Offset(pw * 0.42, -ph * 0.22), linePaint);
      canvas.drawLine(Offset(-pw * 0.35, ph * 0.20), Offset(pw * 0.35, ph * 0.20), linePaint);

      // Plank holes (cutout circles)
      for (final lx in p.localHoleXs) {
        final hx = lx * w;
        canvas.drawCircle(
          Offset(hx, 0),
          w * 0.028,
          Paint()..color = Colors.black.withOpacity(0.35),
        );
        canvas.drawCircle(
          Offset(hx, 0),
          w * 0.021,
          Paint()..color = const Color(0xFFE7DFD3).withOpacity(0.8),
        );
      }

      // Plank outline
      canvas.drawRRect(
        shape,
        Paint()
          ..color = Colors.black.withOpacity(0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );

      canvas.restore();
    }

    // Draw screws
    for (int i = 0; i < screws.length; i++) {
      if (i == draggedScrewId) continue;
      final hole = holes[screws[i].holeId];
      final isSelected = i == selectedScrewId;
      final center = _px(hole.position, w).translate(0, isSelected ? -6 : 0);
      _drawScrew(canvas, center, w * (isSelected ? 0.048 : 0.042), selected: isSelected);
    }

    // Draw dragged screw on top
    if (draggedScrewId != null && dragWorldPos != null) {
      final center = _px(dragWorldPos!, w);
      _drawScrew(canvas, center, w * 0.050, selected: true);
    }

    // Tutorial animated hand pointer on Stage 1
    if (isTutorial && screws.isNotEmpty) {
      final target = selectedScrewId == null
          ? _px(holes[screws.first.holeId].position, w)
          : _px(holes.last.position, w);
      final bounce = math.sin(tutorialPulse) * 6;
      final handPos = target.translate(10 + bounce, 14 + bounce);
      canvas.drawCircle(
        target,
        w * (0.065 + 0.01 * math.sin(tutorialPulse)),
        Paint()
          ..color = const Color(0xFFFFD54F).withOpacity(0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      final tp = TextPainter(
        text: const TextSpan(text: '👆', style: TextStyle(fontSize: 32)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, handPos.translate(-14, -6));
    }

    // Draw particles
    for (final pt in particles) {
      final alpha = (pt.life / pt.maxLife).clamp(0.0, 1.0);
      final pos = _px(pt.position, w);
      final paint = Paint()..color = pt.color.withOpacity(alpha);
      if (pt.isStar) {
        final r = pt.size * 1.4 * alpha;
        final path = Path()
          ..moveTo(pos.dx, pos.dy - r)
          ..lineTo(pos.dx + r * 0.35, pos.dy - r * 0.35)
          ..lineTo(pos.dx + r, pos.dy)
          ..lineTo(pos.dx + r * 0.35, pos.dy + r * 0.35)
          ..lineTo(pos.dx, pos.dy + r)
          ..lineTo(pos.dx - r * 0.35, pos.dy + r * 0.35)
          ..lineTo(pos.dx - r, pos.dy)
          ..lineTo(pos.dx - r * 0.35, pos.dy - r * 0.35)
          ..close();
        canvas.drawPath(path, paint);
      } else {
        canvas.drawCircle(pos, pt.size * alpha, paint);
      }
    }
  }

  void _drawScrew(Canvas canvas, Offset center, double radius,
      {bool selected = false}) {
    if (selected) {
      canvas.drawCircle(
        center,
        radius * 1.38,
        Paint()..color = const Color(0xFFFFD54F).withOpacity(0.55),
      );
    }

    // Shadow
    canvas.drawCircle(
      center.translate(1.5, selected ? 6 : 2.5),
      radius,
      Paint()..color = Colors.black45,
    );

    // Metallic head
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0xFFFFF8E1),
            Color(0xFFD7C9AE),
            Color(0xFF7D6F5A),
          ],
          stops: [0.0, 0.58, 1.0],
        ).createShader(rect),
    );

    // Outer rim
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFF554B3D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Phillips cross slot
    final slotPaint = Paint()
      ..color = const Color(0xFF4E4335)
      ..strokeWidth = radius * 0.24
      ..strokeCap = StrokeCap.round;
    final s = radius * 0.45;
    canvas.drawLine(center.translate(-s, -s * 0.25), center.translate(s, s * 0.25), slotPaint);
    canvas.drawLine(center.translate(-s * 0.25, s), center.translate(s * 0.25, -s), slotPaint);

    // Specular highlight
    canvas.drawCircle(
      center.translate(-radius * 0.32, -radius * 0.35),
      radius * 0.16,
      Paint()..color = Colors.white.withOpacity(0.85),
    );
  }

  @override
  bool shouldRepaint(covariant WoodBoardPainter oldDelegate) => true;
}
