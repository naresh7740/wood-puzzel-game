import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'main.dart';
import 'models.dart';
import 'sound_manager.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with SingleTickerProviderStateMixin {
  int unlockedLevel = 1;
  int coins = 0;
  bool soundEnabled = true;
  bool bonusClaimed = false;
  int selectedThemeIdx = 0;
  final Set<int> ownedThemes = {0};
  bool showingSplash = false;
  int? launchingLevel;

  late final AnimationController _floatCtrl;
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    SoundManager.instance.init();
    _floatCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _loadSavedProgress();
  }

  String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  Future<void> _loadSavedProgress() async {
    final data = await SoundManager.instance.loadProgress();
    if (!mounted) return;
    setState(() {
      unlockedLevel = math.max(1, data.level);
      coins = data.coins;
      soundEnabled = data.sound;
      bonusClaimed = data.lastBonusDate == _todayKey();
      SoundManager.instance.enabled = soundEnabled;
    });
  }

  @override
  void dispose() {
    _floatCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _launchLevel(int level) async {
    if (showingSplash) return;
    SoundManager.instance.playButton();
    setState(() {
      showingSplash = true;
      launchingLevel = level;
    });

    await Future.delayed(const Duration(milliseconds: 480));
    if (!mounted) return;

    setState(() => showingSplash = false);

    final result = await Navigator.of(context).push<({int nextLevel, int coins})>(
      MaterialPageRoute(
        builder: (_) => PuzzleHome(
          initialLevel: level,
          initialCoins: coins,
          theme: boardThemes[selectedThemeIdx],
        ),
      ),
    );

    if (result != null && mounted) {
      setState(() {
        if (result.nextLevel > unlockedLevel) {
          unlockedLevel = result.nextLevel;
        }
        coins = result.coins;
      });
      await SoundManager.instance.saveProgress(
        level: unlockedLevel,
        coins: coins,
      );
    }
  }

  void _toggleSound() {
    setState(() {
      soundEnabled = !soundEnabled;
      SoundManager.instance.enabled = soundEnabled;
    });
    if (soundEnabled) SoundManager.instance.playButton();
    SoundManager.instance.saveProgress(sound: soundEnabled);
  }

  void _claimDailyBonus() {
    if (bonusClaimed) {
      SoundManager.instance.playError();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Daily bonus already claimed!'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    SoundManager.instance.playCoin();
    final today = _todayKey();
    setState(() {
      bonusClaimed = true;
      coins += 15;
    });
    SoundManager.instance.saveProgress(coins: coins, lastBonusDate: today);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('+15 Bonus Coins collected!'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _showSettingsDialog() {
    SoundManager.instance.playButton();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: const Color(0xFFE7B374),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFF7A451C), width: 3),
          ),
          title: const Text(
            'SETTINGS',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF5A2F10),
              fontWeight: FontWeight.w900,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                title: const Text(
                  'Sound Effects',
                  style: TextStyle(
                    color: Color(0xFF5A2F10),
                    fontWeight: FontWeight.w800,
                  ),
                ),
                value: soundEnabled,
                activeColor: const Color(0xFF4CD964),
                onChanged: (v) {
                  _toggleSound();
                  setDlgState(() {});
                },
              ),
              const SizedBox(height: 6),
              Text(
                'Unlimited Levels • Current: Level $unlockedLevel',
                style: const TextStyle(
                  color: Color(0xFF6D3E19),
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text(
                'CLOSE',
                style: TextStyle(
                  color: Color(0xFF5A2F10),
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleCount = unlockedLevel + 24;

    return Scaffold(
      body: Stack(
        children: [
          // Ocean underwater gradient background
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFF1592DC),
                  Color(0xFF39B8F5),
                  Color(0xFF1789CC),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),

          // Decorative underwater bubbles & coral silhouettes
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _OceanBackdropPainter()),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                _buildTopBar(),
                Expanded(
                  child: ListView.builder(
                    controller: _scrollCtrl,
                    reverse: true,
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    itemCount: visibleCount,
                    itemBuilder: (context, index) {
                      final lvl = index + 1;
                      return _buildLevelNode(lvl);
                    },
                  ),
                ),
                _buildBottomDock(),
              ],
            ),
          ),

          // WOOD SCREW PUZZLE Splash transition
          if (showingSplash)
            Container(
              color: const Color(0xFF8C5327),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'WOOD',
                      style: TextStyle(
                        color: Color(0xFFFFC971),
                        fontSize: 54,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 3,
                        shadows: [
                          Shadow(
                            color: Color(0xFF4A2508),
                            offset: Offset(0, 5),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 22, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8E9AA0),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: const Color(0xFF4A5357), width: 2.5),
                      ),
                      child: const Text(
                        'SCREW PUZZLE',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                    if (launchingLevel != null) ...[
                      const SizedBox(height: 18),
                      Text(
                        'LEVEL $launchingLevel',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          // Bonus gift button
          GestureDetector(
            onTap: _claimDailyBonus,
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.24),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white60, width: 1.8),
              ),
              child: Center(
                child: Text(
                  bonusClaimed ? '✅' : '🎁',
                  style: const TextStyle(fontSize: 24),
                ),
              ),
            ),
          ),
          const Spacer(),
          // Coin Pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.26),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white54, width: 1.5),
            ),
            child: Row(
              children: [
                const Icon(Icons.monetization_on,
                    color: Color(0xFFFFD54F), size: 22),
                const SizedBox(width: 6),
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
          const SizedBox(width: 10),
          // Sound Toggle
          GestureDetector(
            onTap: _toggleSound,
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.24),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white60, width: 1.8),
              ),
              child: Icon(
                soundEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                color: Colors.white,
                size: 24,
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Settings Gear
          GestureDetector(
            onTap: _showSettingsDialog,
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.24),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white60, width: 1.8),
              ),
              child: const Icon(Icons.settings, color: Colors.white, size: 24),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLevelNode(int lvl) {
    final isCurrent = lvl == unlockedLevel;
    final isCompleted = lvl < unlockedLevel;
    final isUnlocked = lvl <= unlockedLevel;
    final isGift = lvl % 5 == 0;

    // Winding horizontal path
    final wave = math.sin((lvl - 1) * 0.72) * 84.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Transform.translate(
        offset: Offset(wave, 0),
        child: Center(
          child: GestureDetector(
            onTap: isUnlocked
                ? () => _launchLevel(lvl)
                : () {
                    SoundManager.instance.playError();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Complete Level $unlockedLevel first!'),
                        duration: const Duration(seconds: 1),
                      ),
                    );
                  },
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // 3D wooden / green stepping-stone tile
                Container(
                  width: isCurrent ? 86 : 72,
                  height: isCurrent ? 74 : 62,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isCurrent
                          ? const [Color(0xFF69F0AE), Color(0xFF2CB85C)]
                          : isCompleted
                              ? const [Color(0xFFE7B678), Color(0xFFB8763C)]
                              : [
                                  const Color(0xFFD69F5C).withOpacity(0.65),
                                  const Color(0xFF9E6633).withOpacity(0.65),
                                ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isCurrent
                          ? Colors.white
                          : const Color(0xFF6B3E19),
                      width: isCurrent ? 3 : 2.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isCurrent
                            ? const Color(0xFF4CD964).withOpacity(0.6)
                            : Colors.black38,
                        blurRadius: isCurrent ? 16 : 6,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Center(
                    child: isGift && !isCurrent
                        ? const Text('🎁', style: TextStyle(fontSize: 28))
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '$lvl',
                                style: TextStyle(
                                  color: isUnlocked
                                      ? Colors.white
                                      : Colors.white70,
                                  fontSize: isCurrent ? 22 : 20,
                                  fontWeight: FontWeight.w900,
                                  shadows: const [
                                    Shadow(
                                      color: Colors.black45,
                                      offset: Offset(0, 2),
                                    ),
                                  ],
                                ),
                              ),
                              if (isCompleted)
                                const Icon(
                                  Icons.check_circle,
                                  color: Color(0xFF69F0AE),
                                  size: 14,
                                ),
                            ],
                          ),
                  ),
                ),

                // Cute floating mascot standing on current level!
                if (isCurrent)
                  AnimatedBuilder(
                    animation: _floatCtrl,
                    builder: (_, child) {
                      return Transform.translate(
                        offset: Offset(0, -44 + _floatCtrl.value * 6),
                        child: child,
                      );
                    },
                    child: Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE4AA65),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: const Color(0xFF5D3212), width: 2.5),
                        boxShadow: const [
                          BoxShadow(
                              color: Colors.black38,
                              blurRadius: 6,
                              offset: Offset(0, 4)),
                        ],
                      ),
                      child: const Center(
                        child: Text('😄', style: TextStyle(fontSize: 26)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomDock() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.transparent,
            const Color(0xFF0A66A3).withOpacity(0.85),
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: () => _launchLevel(unlockedLevel),
            child: Container(
              width: 240,
              height: 60,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF5EE878), Color(0xFF28B54A)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black38,
                    blurRadius: 10,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  'LEVEL $unlockedLevel',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                    shadows: [
                      Shadow(
                        color: Color(0xFF146627),
                        offset: Offset(0, 2.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _dockIcon(Icons.shopping_cart_rounded, 'SHOP', _showThemeShop),
              _dockIcon(Icons.emoji_events_rounded, 'UNLIMITED', () {
                SoundManager.instance.playButton();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Endless mode active! Currently at Level $unlockedLevel.',
                    ),
                    duration: const Duration(seconds: 2),
                  ),
                );
              }),
              _dockIcon(
                soundEnabled
                    ? Icons.music_note_rounded
                    : Icons.music_off_rounded,
                soundEnabled ? 'SOUND ON' : 'SOUND OFF',
                _toggleSound,
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showThemeShop() {
    SoundManager.instance.playButton();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: const Color(0xFFE7B374),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFF7A451C), width: 3),
          ),
          title: const Text(
            'BOARD THEMES',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF5A2F10),
              fontWeight: FontWeight.w900,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(boardThemes.length, (idx) {
              final theme = boardThemes[idx];
              final owned = ownedThemes.contains(idx);
              final selected = selectedThemeIdx == idx;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.55),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selected
                        ? const Color(0xFF2CB85C)
                        : const Color(0xFF8C5327),
                    width: selected ? 2.5 : 1.5,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: theme.boardGradient),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: theme.boardBorder, width: 2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        theme.name,
                        style: const TextStyle(
                          color: Color(0xFF5A2F10),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    ElevatedButton(
                      onPressed: () {
                        if (owned) {
                          SoundManager.instance.playButton();
                          setState(() => selectedThemeIdx = idx);
                          setDlgState(() {});
                        } else if (coins >= theme.price) {
                          SoundManager.instance.playCoin();
                          setState(() {
                            coins -= theme.price;
                            ownedThemes.add(idx);
                            selectedThemeIdx = idx;
                          });
                          SoundManager.instance.saveProgress(coins: coins);
                          setDlgState(() {});
                        } else {
                          SoundManager.instance.playError();
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: selected
                            ? const Color(0xFF2CB85C)
                            : const Color(0xFFF39C3D),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: Text(
                        selected
                            ? 'EQUIPPED'
                            : (owned ? 'USE' : '${theme.price} 💰'),
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text(
                'CLOSE',
                style: TextStyle(
                  color: Color(0xFF5A2F10),
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dockIcon(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFFFB74D),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFF7A451C), width: 2),
        ),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF5A2F10), size: 20),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: Color(0xFF5A2F10),
                fontSize: 11,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OceanBackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final bubblePaint = Paint()..color = Colors.white.withOpacity(0.12);
    for (int i = 0; i < 14; i++) {
      final x = (size.width * ((i * 73) % 100) / 100.0);
      final y = (size.height * ((i * 41) % 100) / 100.0);
      canvas.drawCircle(Offset(x, y), 6.0 + (i % 4) * 4, bubblePaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
