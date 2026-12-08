# Wood Screw Puzzle (`screw_master_3d`) – Complete Codebase Audit

**Audit Date:** 2026-12-07  
**Workspace:** `c:\naresh\Android Puzzle Game\screw_master_3d`  
**Scope:** Full static and test-verified audit of Dart/Flutter source, Android native bridge, tests, and build configuration. No application code was modified during this audit.

---

## 1. Executive Summary

`screw_master_3d` is a single-player 2D physics-based **Wood Screw Puzzle** game built with Flutter (Material) and a native Android `MethodChannel` bridge for synthesized PCM audio playback and `SharedPreferences` persistence.

- **What Works Well:**
  - Core tap-to-select/place and drag-and-drop screw mechanics, 60fps `Ticker`-driven pendulum swinging and gravity falling physics (`_PuzzleHomeState._onTick`), undo with plank state restoration (`MoveRecord` + `PlankDetachSnapshot`), aligned plank-hole re-pinning (`_alignedPlankSlot`), and win detection.
  - Ocean-themed winding level map dashboard (`DashboardScreen`) with unlimited procedural level generation (`getLevelStage`) and Android `SharedPreferences` persistence (`MainActivity.kt`).
  - Static analysis (`flutter analyze`: 0 issues) and 4 automated tests (`flutter test`: 4/4 passing) are green.
- **Key Risks & Gaps:**
  - **No mathematical solvability solver (BFS/DFS):** Procedural levels (`levelNumber >= 6`) are generated with a seeded pattern (`_generateStage`) and checked only for initial screw spacing (`widget_test.dart`), not full solvability.
  - **Physics & Edge-Case Gaps:** `_collidesWithOtherScrews` uses a bounding-box-plus-radius check that does not prevent plank-to-plank overlap; deadlock detection (`_hasAnyValidMove`) runs synchronously before swinging planks finish settling; Undo does not revert coins earned when a plank falls; no confirmation/reward gate exists for `HOLE +1` or locked `+` holes.
  - **Monetization & Production Gaps:** Zero ad SDKs, zero IAP, placeholder `SHOP` button, hardcoded `com.example.screw_master_3d` applicationId, debug signing for release builds (`build.gradle`), and no device-level performance/audio runtime verification (`Not Verified`).

---

## 2. Existing Project Architecture

```text
lib/
├── main.dart           # ScrewGame root, PuzzleHome (state + physics + UI), WoodBoardPainter
├── dashboard.dart      # DashboardScreen (winding level map, splash, settings, daily bonus)
├── models.dart         # Plank, BoardHole, ScrewState, MoveRecord, Particle, gameLevels, getLevelStage
└── sound_manager.dart  # SoundManager singleton (in-memory 22050Hz PCM synthesis + MethodChannel)
android/
└── app/src/main/kotlin/com/example/screw_master_3d/MainActivity.kt
                        # MethodChannel('screw_game'): AudioTrack MODE_STATIC + SharedPreferences
test/
└── widget_test.dart    # 4 tests: dashboard load, Level 3, Level 4 triangle, Levels 1–100 spacing
```

- **Dependencies (`pubspec.yaml`):** Only `flutter` SDK and `cupertino_icons: ^1.0.8`. Zero third-party pub plugins (deliberately avoided to prevent Windows symlink/Developer Mode build issues).
- **State Management:** Local `StatefulWidget` (`setState` + `SingleTickerProviderStateMixin` `Ticker`).

---

## 3. Current Gameplay Implementation

1. **Launch (`lib/main.dart` -> `ScrewGame`):** Opens `DashboardScreen` (`lib/dashboard.dart`).
2. **Level Selection (`DashboardScreen._launchLevel`):** Displays a 480ms `"WOOD SCREW PUZZLE"` splash overlay and pushes `PuzzleHome(initialLevel, initialCoins)`.
3. **Stage Initialization (`_PuzzleHomeState._loadStage`):**
   - Loads `StageSpec` via `getLevelStage(levelNumber)` (`lib/models.dart:376`).
   - Instantiates `Plank` objects, creates/merges `BoardHole`s within `0.032` world units (`_findHoleNear`), creates `ScrewState`s, and populates `extraHoles` and `lockedExtraHoles`.
4. **Player Input:**
   - **Tap (`_handleTap`):** Unlocks `+` holes, selects unblocked screws, or moves a selected screw to an available empty hole.
   - **Drag & Drop (`_handlePanStart`, `_handlePanUpdate`, `_handlePanEnd`):** Picks up unblocked screws, highlights hovered available holes, and moves on release.
5. **Physics Loop (`_onTick`):**
   - `attachedCount >= 2`: Stationary.
   - `attachedCount == 1`: Pendulum torque `(p.x - pivot.dx) * 28.0` with damping `pow(0.28, dt)` and screw-pin collision (`_collidesWithOtherScrews`).
   - `attachedCount == 0`: Free-fall (`vy += 3.6 * dt`), marks `fallen = true` when `y > boardWorldHeight + 0.25`, awards `+1` coin.
6. **Completion (`_onLevelCleared`):** When `planks.every((p) => p.fallen)`, awards `+8` coins, saves `(levelNumber + 1, coins)` to Android `SharedPreferences`, and shows `"GREAT!"` overlay with `NEXT LEVEL` and `DASHBOARD`.

---

## 4. Core Mechanics Audit

### AUD-001: Screw Selection and Removal
- **Feature/module:** Core Gameplay / Screw Selection (`_handleTap`, `_handlePanStart`, `_findScrewAt`, `_isScrewBlocked`)
- **Status:** Complete
- **Severity:** Low
- **Existing behavior:** Tapping or panning within `0.085` world units of a screw selects/drags it if not blocked by a higher unattached plank; blocked screws trigger `playError()` and `"Screw is blocked by a plank!"`.
- **Expected behavior:** Only unblocked screws can be picked up; blocked screws give feedback.
- **Technical gap:** None for tap/drag selection; however, `_findScrewAt` does not check `holes[screws[i].holeId].active` (currently harmless since all holes stay `active = true`).
- **Evidence:** `lib/main.dart` — `_findScrewAt` (L419–L427), `_isScrewBlocked` (L298–L320), `_handleTap` (L453–L495), `_handlePanStart` (L497–L517).
- **Recommended solution:** Guard `_findScrewAt` with `if (!holes[screws[i].holeId].active) continue;` for future-proofing.
- **Dependencies or blockers:** None.

### AUD-002: Screw Movement, Re-pinning, and Destination-Hole Logic
- **Feature/module:** Core Gameplay / Screw Movement (`_moveScrew`, `_isEmptyHoleAvailable`, `_alignedPlankSlot`)
- **Status:** Complete
- **Severity:** Medium
- **Existing behavior:** Moves screw from `fromHoleId` to `targetHoleId`, detaches from all planks pinned by `screwId`, and re-attaches to any active plank whose cutout hole aligns within `0.028` world units (`_alignedPlankSlot`).
- **Expected behavior:** Screw moves cleanly to empty visible holes or aligned plank cutout holes.
- **Technical gap:** If a plank is *currently swinging* (`angularVelocity != 0`) and passes over an empty hole, `_isEmptyHoleAvailable` is evaluated instantaneously at drop time; dropping onto a moving cutout hole can snap-stop the plank.
- **Evidence:** `lib/main.dart` — `_alignedPlankSlot` (L322–L329), `_isEmptyHoleAvailable` (L331–L344), `_moveScrew` (L548–L625).
- **Recommended solution:** Restrict re-pinning to planks with `p.angularVelocity.abs() < 0.3` or keep current behavior as an intentional skill mechanic.
- **Dependencies or blockers:** None.

### AUD-003: Deadlock Detection Timing (`_hasAnyValidMove`)
- **Feature/module:** Core Gameplay / Lose Condition & Deadlock Detection (`_moveScrew`, `_hasAnyValidMove`)
- **Status:** Partial
- **Severity:** High
- **Existing behavior:** `_hasAnyValidMove()` is called synchronously inside `_moveScrew()` right after detaching a screw.
- **Expected behavior:** Deadlock (`"No space left!"`) should only trigger *after* swinging planks finish settling and uncovering any hidden holes underneath.
- **Technical gap:** When a screw is moved into the last empty hole and frees a plank to swing away (uncovering a previously covered hole), `_hasAnyValidMove()` checks immediately while the plank is still at its pre-swing angle, falsely triggering `"No space left!"` until the plank swings clear.
- **Evidence:** `lib/main.dart` — `_moveScrew` (L618–L623), `_hasAnyValidMove` (L346–L360).
- **Recommended solution:** Re-evaluate `_hasAnyValidMove()` in `_onTick` once all 1-screw planks have settled (`angularVelocity == 0`) or clear `noSpaceLeft` when a hole becomes uncovered.
- **Dependencies or blockers:** None.

### AUD-004: Plank-to-Plank Collision & Overlap
- **Feature/module:** Core Gameplay / Physics & Collision (`_onTick`, `_collidesWithOtherScrews`)
- **Status:** Partial
- **Severity:** Medium
- **Existing behavior:** Swinging planks collide only with other screws (`_collidesWithOtherScrews`), not with other planks.
- **Expected behavior:** Visual/physical 2D screw puzzle planks rest on screws; planks on different Z-layers pass over each other.
- **Technical gap:** Intentionally layered (2.5D) so planks pass over/under each other, which matches reference Wood Screw Puzzle behavior; however, `_collidesWithOtherScrews` uses an axis-aligned local-box check with `screwRadius = 0.032`, which can cause slight corner clipping or jitter at low angular speeds.
- **Evidence:** `lib/main.dart` — `_onTick` (L193–L222), `_collidesWithOtherScrews` (L272–L296).
- **Recommended solution:** Compute exact rounded-rectangle-to-circle distance in local plank coordinates for smoother resting contact.
- **Dependencies or blockers:** None.

### AUD-005: Undo Coin Desync & Restart Behavior
- **Feature/module:** Core Gameplay / Undo & Restart (`_undoMove`, `_onTick`, `_loadStage`)
- **Status:** Partial
- **Severity:** Medium
- **Existing behavior:** `_undoMove()` restores screw position, detached planks' `(x, y, angle)`, and removes reattached pins. However, if a plank fell off-screen (`p.rewarded == true`, `coins += 1`) and the player undoes that move, `p.fallen` is reset to `false` while `p.rewarded` remains `true` and `coins` is not decremented.
- **Expected behavior:** Undo should not allow infinite coin farming or inconsistent `rewarded` flags.
- **Technical gap:** `Plank.rewarded` is never reset or reconciled, and `coins` is incremented immediately on plank fall without rollback or one-time tracking.
- **Evidence:** `lib/main.dart` — `_onTick` (L231–L244), `_undoMove` (L633–L665).
- **Recommended solution:** Either keep `p.rewarded = true` permanently per stage (already prevents double-coin on same plank!—verify: yes, `if (!p.rewarded)` prevents re-awarding) OR award coins only on level completion. Note: `p.rewarded` stays `true` on undo, so coin farming is actually prevented, though restarting the stage (`_loadStage`) resets `Plank` instances and allows re-earning `+1` per plank on replay.
- **Dependencies or blockers:** None.

### AUD-006: Game State Persistence & Pause/Resume
- **Feature/module:** Core Gameplay / Persistence & Pause (`MainActivity.kt`, `SoundManager`, `_buildPauseOverlay`)
- **Status:** Partial
- **Severity:** Medium
- **Existing behavior:** `MainActivity.kt` persists `level`, `coins`, and `sound` via Android `SharedPreferences`. Pause stops `_onTick` physics and blocks board gestures.
- **Expected behavior:** Mid-level board state (screws/planks) and non-Android platform persistence also work if targeted.
- **Technical gap:** Mid-level state is lost on app kill; `MethodChannel('screw_game')` is only implemented on Android (`MainActivity.kt`), so Web/Windows/iOS builds silently fall back to non-persistent defaults (`Not Verified` on physical Android device).
- **Evidence:** `android/app/src/main/kotlin/com/example/screw_master_3d/MainActivity.kt` (L17–L50), `lib/sound_manager.dart` (L88–L112), `lib/main.dart` (L167, L1193–L1222).
- **Recommended solution:** Document Android-only target or add `shared_preferences` once Windows Developer Mode symlinks are enabled.
- **Dependencies or blockers:** Windows Developer Mode required if using Flutter pub plugins.

---

## 5. Obstacles Audit

| Obstacle | Status | Actual Behavior & Gap | Evidence |
|---|---|---|---|
| **Blocked screws** | **Complete** | `_isScrewBlocked` checks if any higher-layer non-fallen plank covers the screw without being pinned by it. | `lib/main.dart:298-320` |
| **Limited empty slots** | **Complete** | Each stage defines fixed `extraHoles`; `_isEmptyHoleAvailable` enforces empty, unlocked, uncovered holes. | `lib/models.dart:145-157`, `lib/main.dart:331-344` |
| **Overlapping wooden boards** | **Complete** | Ordered `planks` list renders bottom-to-top; higher planks block lower screws/holes. | `lib/main.dart:1359-1426` |
| **Multi-layer structures** | **Complete** | Multiple planks share intersection screws and block lower layers until detached/fallen. | `lib/main.dart:102-130` |
| **Special holes (`+` locked)** | **Partial** | `isExtraLocked` renders a green `+` badge and unlocks on tap or `HOLE +1` button, **without** coin cost or ad gate. | `lib/main.dart:458-466, 667-676, 1345-1355` |
| **Locked screws** | **Missing** | No key/lock mechanic on screws. | N/A |
| **Frozen screws** | **Missing** | No ice/frozen state requiring multiple taps or adjacent clears. | N/A |
| **Chains and ropes** | **Missing** | No linked/chained screws or rope constraints. | N/A |
| **Moving obstacles** | **Missing** | No oscillating/moving gates or saws. | N/A |
| **Color-based restrictions** | **Missing** | Planks have colors for visual distinction only; no color-matched holes/boxes. | `lib/models.dart:159-167` |

### AUD-007: Missing Obstacle Mechanics
- **Feature/module:** Obstacles (Locked/Frozen Screws, Chains/Ropes, Moving Obstacles, Color Restrictions)
- **Status:** Missing
- **Severity:** Medium
- **Existing behavior:** Only overlapping multi-layer planks, limited empty holes, and free-unlock `+` extra holes exist.
- **Expected behavior:** Higher levels in commercial Wood Screw Puzzle games introduce locked screws, ice, chains, or color-coded boxes to sustain variety.
- **Technical gap:** `ScrewState` (`lib/models.dart:68-72`) only stores `int holeId` with no obstacle/lock/color properties.
- **Evidence:** `lib/models.dart` (`ScrewState` L68–L72, `Plank` L10–L52).
- **Recommended solution:** Extend `ScrewState` with optional obstacle enums (`none`, `ice`, `locked`) in Phase 2/3 when expanding gameplay depth.
- **Dependencies or blockers:** Requires UI rendering in `WoodBoardPainter` and level spec updates.

---

## 6. Level System Audit

- **Configuration & Data:** `StageSpec` + `PlankSpec` (`lib/models.dart:124-157`). Levels 1–5 are handcrafted in `gameLevels` (`L170-364`); Level 6+ are generated by `_generateStage(levelNumber)` (`L383-507`).
- **Single-Stage Flow:** 1 task per level (`getLevelStage(levelNumber)`).
- **Tutorial Level:** Level 1 (`isTutorial: true`) displays `"Tap or drag to place screw."` and an animated hand pointer (`WoodBoardPainter`, `L1443-1463`).

### AUD-008: Procedural Level Solvability Not Verified
- **Feature/module:** Level System / Unlimited Generator (`_generateStage`)
- **Status:** Partial
- **Severity:** High
- **Existing behavior:** `_generateStage(levelNumber)` cycles through 3 seeded patterns (2×2 frame + diagonal, 3 angled planks, 2×3 grid) with 3 `extraHoles` (+1 `lockedExtraHoles`). `widget_test.dart` verifies screw spacing (`>= 0.10`) for Levels 1–100.
- **Expected behavior:** Every generated level must be mathematically verified as solvable without requiring `HOLE +1`.
- **Technical gap:** No BFS/DFS solver validates generated levels. Pattern A/B/C are simple enough that 3 extra holes likely suffice, but **solvability is not formally verified** (`Not Verified` for all 100+ procedural variants).
- **Evidence:** `lib/models.dart` — `_generateStage` (L383–L507); `test/widget_test.dart` (L56–L86).
- **Recommended solution:** Add a lightweight offline/unit-test reachability validator over the static dependency graph for Levels 1–100.
- **Dependencies or blockers:** None.

### AUD-009: Missing Challenge Modes & Level Replay Selection
- **Feature/module:** Level System (Timed, Daily, Expert, Sequence, Color-Sorting, Hidden-Object)
- **Status:** Missing
- **Severity:** Low
- **Existing behavior:** Only sequential normal levels (`1..∞`) exist; `DashboardScreen` lets users tap any unlocked level `<= unlockedLevel`.
- **Expected behavior:** Timed/daily/expert modes if scoped for retention.
- **Technical gap:** No timer state, daily seed calendar, or mode selector exists.
- **Evidence:** `lib/dashboard.dart` (`_buildLevelNode` L354–L476), `lib/models.dart` (`getLevelStage` L376–L381).
- **Recommended solution:** Add Daily Challenge as a date-seeded `_generateStage` mode in Phase 4 if desired.
- **Dependencies or blockers:** None.

---

## 7. Booster System Audit

| Booster | UI Location | Status | Actual Behavior & Gap | Evidence |
|---|---|---|---|---|
| **Undo** | Bottom bar (`UNDO`) | **Complete** | Pops `MoveRecord`, restores screw, detaches re-pins, restores plank `(x,y,angle)` and `fallen=false`. Shows badge count. | `lib/main.dart:633-665, 955-961` |
| **Hole +1** | Bottom bar (`HOLE +1`) | **Partial** | Unlocks `isExtraLocked` hole or adds up to 4 top holes (`y=0.14`) **for free** with no coin/ad cost or usage limit. | `lib/main.dart:667-696` |
| **Hint** | Bottom bar (`HINT`) | **Partial** | Highlights the *first* unblocked screw (`_isScrewBlocked(i) == false`), not the optimal winning move; unlimited & free. | `lib/main.dart:698-710` |
| **Restart** | Bottom bar (`RESTART`) | **Complete** | Reloads current stage cleanly via `_loadStage`. | `lib/main.dart:971-975` |
| **Remove Screw / Hammer / Drill / Time Freeze / Remove Boards** | Not present | **Missing** | Not implemented in UI or logic. | N/A |

### AUD-010: Unmonetized / Unlimited Boosters (`HOLE +1`, `HINT`, `UNDO`)
- **Feature/module:** Booster System (`_undoMove`, `_addExtraHole`, `_showHint`)
- **Status:** Partial
- **Severity:** Medium
- **Existing behavior:** All 3 boosters (`UNDO`, `HOLE +1`, `HINT`) can be used infinitely for 0 coins and 0 ads.
- **Expected behavior:** Boosters should have limited charges, coin costs, or rewarded-ad gates, and `HINT` should recommend a valid/non-deadlocking move.
- **Technical gap:** No inventory/cost check in `_undoMove`, `_addExtraHole`, or `_showHint`; `_showHint` does not check if an empty hole is available (`_hasAnyValidMove`) before highlighting a screw.
- **Evidence:** `lib/main.dart` — `_undoMove` (L633–L665), `_addExtraHole` (L667–L696), `_showHint` (L698–L710).
- **Recommended solution:** Deduct coins (e.g., 10–25 coins) or charges per booster use and validate `_isEmptyHoleAvailable` in `_showHint`.
- **Dependencies or blockers:** None.

---

## 8. Puzzle Engine and Algorithms Audit

- **Board State Representation:** `List<Plank>`, `List<BoardHole>`, `List<ScrewState>`, `List<MoveRecord>`.
- **Time/Space Complexity per Action:**
  - `_loadStage()`: $O(P \cdot K \cdot H)$ where $P$ = planks ($\le 5$), $K$ = holes per plank ($\le 3$), $H$ = total holes ($\le 12$). Negligible ($< 200$ ops).
  - `_isScrewBlocked(id)`: $O(P)$ rotated-rect containment checks.
  - `_onTick(dt)`: $O(P \cdot S + \text{particles})$ per frame ($\le 5 \times 6 = 30$ checks/frame).
  - `_hasAnyValidMove()`: $O(H \cdot P + S \cdot P)$ per move.
  - **DFS/BFS/Backtracking:** None implemented.
  - **Duplicate Screw Prevention:** `_findHoleNear(pos, 0.032)` merges aligned holes at load time; `widget_test.dart` asserts `dist >= 0.10` across Levels 1–100.

### AUD-011: Missing Solver / Smart Hint Engine
- **Feature/module:** Puzzle Engine (`_showHint`, `_generateStage`)
- **Status:** Missing
- **Severity:** Medium
- **Existing behavior:** No state-space search exists; `_showHint` picks the lowest-index unblocked screw.
- **Expected behavior:** Solver validates procedural levels and powers accurate hints.
- **Technical gap:** Without a BFS/DFS over `(screwHoleIds, attachedMasks)`, neither solvability nor optimal hints are guaranteed.
- **Evidence:** `lib/main.dart` — `_showHint` (L698–L710); `lib/models.dart` — `_generateStage` (L383–L507).
- **Recommended solution:** Implement a bounded BFS solver (max ~5,000 states) in a test/utility module for level verification.
- **Dependencies or blockers:** None.

---

## 9. UI/UX Audit

- **Main Menu (`DashboardScreen`):** Winding S-curve stepping-stone map, glowing green active tile, floating mascot, daily bonus (`+15` coins), sound toggle, settings dialog, `WOOD SCREW PUZZLE` splash transition.
- **Gameplay Screen (`PuzzleHome`):** Responsive `LayoutBuilder` scaling board to `boardAspect = 0.72`, top bar (`Pause`, `LEVEL X`, `Coins`), wooden board with grain, recessed holes, 3D-shaded Phillips screws, toast banners, `"GREAT!"` completion overlay.
- **Audio:** Synthesized 22050Hz 16-bit PCM via `AudioTrack` (`MainActivity.kt`) on Android; `Not Verified` on physical speaker hardware.

### AUD-012: Placeholder Shop Button & Non-Interactive Bottom Dock Items
- **Feature/module:** UI/UX / Dashboard Bottom Dock (`_buildBottomDock`)
- **Status:** Partial
- **Severity:** Low
- **Existing behavior:** `SHOP` shows a SnackBar `"Themes & Skins coming soon!"`; `UNLIMITED` shows a SnackBar with current level.
- **Expected behavior:** Either hide unimplemented shop UI or implement skin/theme selection.
- **Technical gap:** `SHOP` button is a stub placeholder.
- **Evidence:** `lib/dashboard.dart` — `_buildBottomDock` (L478–L559).
- **Recommended solution:** Replace `SHOP` with a working board/plank theme selector purchasable with coins, or remove the stub until ready.
- **Dependencies or blockers:** None.

### AUD-013: Accessibility & Web/Desktop Audio Silence
- **Feature/module:** UI/UX / Accessibility & Cross-Platform Audio
- **Status:** Partial
- **Severity:** Low
- **Existing behavior:** Custom-painted board (`WoodBoardPainter`) has no `Semantics` labels for screen readers. Audio (`SoundManager`) uses an Android-only `MethodChannel`, so Web/Windows builds are silent.
- **Expected behavior:** Accessible labels for controls and cross-platform audio if targeting Web/Desktop.
- **Technical gap:** `CustomPaint` lacks semantic wrappers; `MainActivity.kt` is Android-only.
- **Evidence:** `lib/main.dart` (L750–L766), `lib/sound_manager.dart` (L69–L74).
- **Recommended solution:** Add `Semantics` labels to icon-only buttons; document Android as primary audio target.
- **Dependencies or blockers:** None.

---

## 10. Performance Audit

- **Measured / Observed:**
  - `flutter analyze` completed in `5.8s` with 0 issues.
  - `flutter test` ran 4 tests in ~2s.
  - Release APK (`app-release.apk`) built at `18.7 MB` (MaterialIcons tree-shaken 99.8%).
  - **Runtime FPS, p95/p99 frame time, and physical device memory:** `Not Verified` (not profiled on physical Android device via DevTools).

### AUD-014: Continuous 60fps Redraws & `shouldRepaint => true`
- **Feature/module:** Performance / Rendering (`_onTick`, `WoodBoardPainter`)
- **Status:** Partial
- **Severity:** Low
- **Existing behavior:** `_onTick` increments `tutorialPulse` unconditionally on every tick (`needsRepaint` is only set for toast/physics/particles, **except** when `isTutorial == true` `tutorialPulse` animates without triggering `setState` unless something else is active, or `WoodBoardPainter.shouldRepaint` always returns `true`).
- **Expected behavior:** `shouldRepaint` should avoid unnecessary repaints when the board is idle; `tutorialPulse` should only animate when `currentStage.isTutorial` is true.
- **Technical gap:** `WoodBoardPainter.shouldRepaint` returns `true` unconditionally (`L1538`), and `_onTick` allocates `LinearGradient` shaders and `MaskFilter.blur` inside `paint()` on every repaint. Also `MainActivity.kt` spawns a new `AudioTrack` per sound via `Executors.newCachedThreadPool()` without capping concurrent tracks.
- **Evidence:** `lib/main.dart` — `_onTick` (L158–L270), `WoodBoardPainter.paint` (L1254–L1475), `shouldRepaint` (L1538); `MainActivity.kt` (L53–L81).
- **Recommended solution:** Gate `tutorialPulse` updates on `currentStage.isTutorial`, and cap/reuse `AudioTrack` instances or use a fixed thread pool (`Executors.newFixedThreadPool(4)`).
- **Dependencies or blockers:** None.

---

## 11. Architecture and Code Quality Audit

- **Strengths:** Clean separation of `models.dart` (data + level generation), `dashboard.dart` (navigation/map), `sound_manager.dart` (audio + persistence), and `main.dart` (game loop + painter). Zero circular dependencies.
- **Issues Found:**

### AUD-015: Hardcoded `com.example.screw_master_3d` & Debug Signing in Release Build
- **Feature/module:** Architecture & Release Config (`android/app/build.gradle`, `AndroidManifest.xml`)
- **Status:** Partial
- **Severity:** Critical (for Play Store release)
- **Existing behavior:** `applicationId = "com.example.screw_master_3d"`, `android:label="screw_master_3d"`, and `buildTypes.release` uses `signingConfig = signingConfigs.debug`.
- **Expected behavior:** Unique reverse-domain `applicationId`, proper app display name (`Wood Screw Puzzle`), and a release keystore signing config.
- **Technical gap:** Play Store rejects `com.example.*` package names and debug-signed APKs/AABs.
- **Evidence:** `android/app/build.gradle` (L9, L24, L34–L38), `android/app/src/main/AndroidManifest.xml` (L3).
- **Recommended solution:** Update `applicationId`, `namespace`, `android:label`, and configure `key.properties` release signing before store submission.
- **Dependencies or blockers:** Release keystore generation.

### AUD-016: Minor Dead / Unused Fields & Lint Hygiene
- **Feature/module:** Code Quality (`lib/models.dart`, `lib/main.dart`)
- **Status:** Partial
- **Severity:** Low
- **Existing behavior:** `GameColors.woodLight` (`lib/models.dart:161`) and `Particle.isStar` (`lib/models.dart:114`, never branched in `WoodBoardPainter`) are unused. `BoardHole.active` is always `true` (never set to `false`).
- **Expected behavior:** Remove dead fields or implement star-shaped particle rendering.
- **Technical gap:** Minor unused properties left over from earlier iterations.
- **Evidence:** `lib/models.dart` (L114, L161), `lib/main.dart` (L1466–L1474).
- **Recommended solution:** Clean up `woodLight` and either render stars for `isStar` or remove the field.
- **Dependencies or blockers:** None.

---

## 12. Testing and Reliability Audit

- **Existing Tests (`test/widget_test.dart`):**
  1. `Wood Screw Puzzle dashboard loads` — verifies `LEVEL 1` on `ScrewGame`.
  2. `Level 3 loads with exact planks and no duplicate screws` — verifies 3 planks, 2 holes each.
  3. `Level 4 triangle has exact 3 shared corner screws and no duplicates` — verifies exact 3 merged corner screws.
  4. `All levels 1 to 100 have zero overlapping or duplicate screws` — verifies `dist >= 0.10` across Levels 1–100.

### AUD-017: Missing Gameplay Flow, Undo, Physics & Booster Tests
- **Feature/module:** Testing & Reliability (`test/widget_test.dart`)
- **Status:** Partial
- **Severity:** High
- **Existing behavior:** Only static level geometry and initial widget pump are tested.
- **Expected behavior:** Automated tests covering screw tap/drag movement, plank detachment & falling, `_undoMove` state restoration, `_isScrewBlocked`, `_alignedPlankSlot`, and level completion.
- **Technical gap:** Zero interaction/gameplay tests exist; Android `MainActivity.kt` `AudioTrack` and `SharedPreferences` are `Not Verified` in automated tests.
- **Evidence:** `test/widget_test.dart` (L1–L87).
- **Recommended solution:** Add widget/unit tests simulating taps/drags on Level 1 & Level 4, verifying plank fall, undo, and `NEXT LEVEL` progression.
- **Dependencies or blockers:** None.

---

## 13. Monetization and Progression Audit

| Feature | Status | Details & Evidence |
|---|---|---|
| **Player progression** | **Complete (Android)** | `unlockedLevel` persisted via `SharedPreferences` (`MainActivity.kt:31-48`). |
| **Coins & rewards** | **Partial** | `+1` per fallen plank, `+8` on level clear, `+15` daily bonus (`dashboard.dart:102-126`). Coins have no sink/shop yet. |
| **Daily rewards** | **Partial** | Session-only `bonusClaimed` boolean (`dashboard.dart:18`) — resets on app restart instead of checking calendar date. |
| **Ads (Rewarded / Interstitial)** | **Missing** | No AdMob/Unity/AppLovin SDK or ad hooks. |
| **In-app purchases** | **Missing** | No IAP/billing integration. |
| **Leaderboards & Achievements** | **Missing** | No Play Games Services or local achievement tracking. |

### AUD-018: Daily Bonus Resets Every App Launch
- **Feature/module:** Monetization & Progression (`_claimDailyBonus`)
- **Status:** Partial
- **Severity:** Low
- **Existing behavior:** `bool bonusClaimed = false;` is in-memory only (`lib/dashboard.dart:18`).
- **Expected behavior:** Daily bonus should be claimable once per calendar day (persisted timestamp).
- **Technical gap:** Closing and reopening the app resets `bonusClaimed` to `false`, allowing unlimited `+15` coin claims.
- **Evidence:** `lib/dashboard.dart` — `bonusClaimed` (L18), `_claimDailyBonus` (L102–L126).
- **Recommended solution:** Persist `lastBonusDate` (`YYYY-MM-DD`) in `MainActivity.kt` `SharedPreferences`.
- **Dependencies or blockers:** None.

---

## 14. Critical Bugs and Risks

1. **Release Store Blocker (`AUD-015`):** `com.example.screw_master_3d` + debug signing key in `android/app/build.gradle`.
2. **Premature Deadlock Warning (`AUD-003`):** `_hasAnyValidMove()` runs before swinging planks settle, potentially flashing `"No space left!"` prematurely.
3. **Unverified Solvability of Procedural Levels (`AUD-008`):** Levels 6+ lack a BFS/DFS reachability check.
4. **Device Audio & Persistence (`AUD-006`, `AUD-014`):** `AudioTrack` and `SharedPreferences` native bridge is `Not Verified` on physical hardware.

---

## 15. Missing Features

- **Obstacles:** Locked screws, frozen screws, chains/ropes, moving obstacles, color-sorted holes/screws.
- **Boosters:** Remove screw, hammer, drill, remove plank; coin/ad gating for `HOLE +1` and `HINT`.
- **Progression & Monetization:** Persisted daily reward date, skin/theme shop, rewarded/interstitial ads, IAP, Play Games leaderboards.
- **Modes:** Timed, Daily Challenge, Expert levels.

---

## 16. Technical Debt

- `GameColors.woodLight` and `Particle.isStar` unused (`lib/models.dart`).
- `WoodBoardPainter.shouldRepaint` always returns `true` (`lib/main.dart:1538`).
- `Executors.newCachedThreadPool()` in `MainActivity.kt` unbounded for rapid audio triggers.
- `SHOP` button in `DashboardScreen` is a SnackBar stub (`lib/dashboard.dart:523-532`).

---

## 17. Production Readiness Assessment

| Area | Readiness | Notes |
|---|---|---|
| Core Gameplay & Physics | **Beta Ready** | Solid 60fps physics, tap+drag, undo; fix premature deadlock check (`AUD-003`). |
| Content (Unlimited Levels) | **Beta Ready** | Levels 1–100 pass spacing checks; needs BFS solvability check (`AUD-008`). |
| Audio & Persistence | **Needs Device QA** | Implemented natively (`Not Verified` on physical device). |
| Release & Store Compliance | **Not Ready** | Must change `applicationId`, app label, and configure release signing (`AUD-015`). |
| Monetization & Retention | **Not Ready** | Ads, IAP, and coin sinks are not implemented. |

**Overall Verdict:** **Functional MVP / Beta** — playable and buildable as a release-mode APK (`18.7 MB`), **not yet Play Store production-ready**.

---

## 18. Prioritized Recommendations

- **P0:** Replace `com.example.screw_master_3d`, set app name, and configure release keystore (`AUD-015`). Verify native audio & persistence on a physical Android device.
- **P1:** Defer `_hasAnyValidMove()` deadlock check until swinging planks settle (`AUD-003`); add BFS solvability test for Levels 1–100 (`AUD-008`); validate empty hole availability in `_showHint` (`AUD-010`).
- **P2:** Persist daily bonus date (`AUD-018`); add coin costs/charges to boosters (`AUD-010`); replace `SHOP` stub with plank/board themes (`AUD-012`); expand gameplay widget tests (`AUD-017`).
- **P3:** Optimize `shouldRepaint` & `AudioTrack` thread pool (`AUD-014`); clean up unused fields (`AUD-016`); add `Semantics` labels (`AUD-013`).
- **P4:** Add new obstacles (locked/frozen screws, color-sorting) (`AUD-007`), new boosters, and ad/IAP monetization.

---

## 19. Phase-wise Implementation Roadmap

### Phase 1: Release Hygiene & Core Fixes (P0 / P1)
- **Objective:** Eliminate store blockers, premature deadlock false-positives, and verify solvability.
- **Tasks:** Update `applicationId`/`label`/signing (`AUD-015`); defer deadlock check until plank settle (`AUD-003`); add BFS solvability test for Levels 1–100 (`AUD-008`); run physical Android device QA for audio & persistence.
- **Dependencies:** Release keystore.
- **Expected Outcome:** Crash-free, store-compliant, mathematically verified core game.
- **Acceptance Criteria:** `flutter test` includes gameplay + BFS solvability tests; physical device QA confirms audio & save/resume; signed release AAB builds cleanly.

### Phase 2: Economy, Shop & Gameplay Tests (P2)
- **Objective:** Give coins real utility and prevent booster/bonus exploits.
- **Tasks:** Persist `lastBonusDate` (`AUD-018`); add coin prices to `HOLE +1` / `HINT` / `UNDO` (`AUD-010`); build Board/Plank Theme Shop (`AUD-012`); add widget tests for tap/drag/undo/win (`AUD-017`).
- **Dependencies:** Phase 1.
- **Expected Outcome:** Meaningful coin loop and regression-tested gameplay.
- **Acceptance Criteria:** Daily bonus cannot be re-claimed on restart; themes apply and persist; gameplay tests pass.

### Phase 3: Performance & Polish (P3)
- **Objective:** Improve frame efficiency, code cleanliness, and accessibility.
- **Tasks:** Optimize `WoodBoardPainter.shouldRepaint` and `MainActivity.kt` thread pool (`AUD-014`); remove dead fields or render star particles (`AUD-016`); add `Semantics` (`AUD-013`).
- **Dependencies:** Phase 2.
- **Expected Outcome:** Lower idle GPU/CPU usage and cleaner codebase.
- **Acceptance Criteria:** `flutter analyze` 0 issues; DevTools frame profiling shows steady 60fps on target device.

### Phase 4: Content Expansion & Monetization (P4)
- **Objective:** Add long-term retention mechanics and revenue streams.
- **Tasks:** Add locked/frozen screw obstacles (`AUD-007`), Daily Challenge mode (`AUD-009`), and AdMob/IAP integration.
- **Dependencies:** Phase 1–3, Windows Developer Mode (if using pub plugins).
- **Expected Outcome:** Commercial-grade puzzle game ready for user acquisition.
- **Acceptance Criteria:** New obstacles & ads tested end-to-end on Android device.

---

## 20. Final Audit Checklist

- [x] Entire codebase inspected (`main.dart`, `models.dart`, `dashboard.dart`, `sound_manager.dart`, `MainActivity.kt`, `widget_test.dart`, Gradle/Manifest configs).
- [x] Zero application source code modified during audit.
- [x] Every finding backed by exact file paths, symbols, and observed behavior.
- [x] Unverified runtime/hardware behaviors explicitly marked `Not Verified`.
- [x] Single deliverable `audit.md` created with all 20 required sections and P0–P4 roadmap.
