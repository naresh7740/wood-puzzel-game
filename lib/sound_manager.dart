import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/services.dart';

class SoundManager {
  SoundManager._();
  static final SoundManager instance = SoundManager._();

  static const MethodChannel _channel = MethodChannel('screw_game');

  bool enabled = true;
  bool _initialized = false;

  late final Uint8List _pickPcm;
  late final Uint8List _placePcm;
  late final Uint8List _fallPcm;
  late final Uint8List _coinPcm;
  late final Uint8List _stagePcm;
  late final Uint8List _winPcm;
  late final Uint8List _errorPcm;
  late final Uint8List _btnPcm;

  void init() {
    if (_initialized) return;
    _initialized = true;

    _pickPcm = _buildTone(
      durationSec: 0.075,
      freqStart: 540,
      freqEnd: 940,
      volume: 0.42,
    );
    _placePcm = _buildTone(
      durationSec: 0.09,
      freqStart: 420,
      freqEnd: 210,
      volume: 0.48,
    );
    _fallPcm = _buildTone(
      durationSec: 0.16,
      freqStart: 280,
      freqEnd: 110,
      volume: 0.44,
    );
    _coinPcm = _buildSequence([
      (freq: 987.77, dur: 0.075),
      (freq: 1318.51, dur: 0.14),
    ], volume: 0.42);
    _stagePcm = _buildSequence([
      (freq: 523.25, dur: 0.085),
      (freq: 659.25, dur: 0.085),
      (freq: 783.99, dur: 0.16),
    ], volume: 0.42);
    _winPcm = _buildSequence([
      (freq: 523.25, dur: 0.09),
      (freq: 659.25, dur: 0.09),
      (freq: 783.99, dur: 0.09),
      (freq: 1046.50, dur: 0.25),
    ], volume: 0.45);
    _errorPcm = _buildSequence([
      (freq: 190, dur: 0.08),
      (freq: 145, dur: 0.12),
    ], volume: 0.40);
    _btnPcm = _buildTone(
      durationSec: 0.045,
      freqStart: 720,
      freqEnd: 600,
      volume: 0.34,
    );
  }

  void playScrewPick() => _play(_pickPcm);
  void playScrewPlace() => _play(_placePcm);
  void playPlankFall() => _play(_fallPcm);
  void playCoin() => _play(_coinPcm);
  void playStageClear() => _play(_stagePcm);
  void playLevelComplete() => _play(_winPcm);
  void playError() => _play(_errorPcm);
  void playButton() => _play(_btnPcm);

  void _play(Uint8List pcm) {
    if (!enabled) return;
    if (!_initialized) init();
    _channel.invokeMethod('playPcm', {'bytes': pcm}).catchError((_) {});
  }

  Future<({int level, int coins, bool sound, String lastBonusDate})> loadProgress() async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('loadProgress');
      if (res != null) {
        final sound = (res['sound'] as bool?) ?? true;
        enabled = sound;
        return (
          level: (res['level'] as int?) ?? 1,
          coins: (res['coins'] as int?) ?? 0,
          sound: sound,
          lastBonusDate: (res['lastBonusDate'] as String?) ?? '',
        );
      }
    } catch (_) {}
    return (level: 1, coins: 0, sound: true, lastBonusDate: '');
  }

  Future<void> saveProgress({
    int? level,
    int? coins,
    bool? sound,
    String? lastBonusDate,
  }) async {
    try {
      await _channel.invokeMethod('saveProgress', {
        if (level != null) 'level': level,
        if (coins != null) 'coins': coins,
        if (sound != null) 'sound': sound,
        if (lastBonusDate != null) 'lastBonusDate': lastBonusDate,
      });
    } catch (_) {}
  }

  static Uint8List _buildTone({
    required double durationSec,
    required double freqStart,
    required double freqEnd,
    double volume = 0.4,
  }) {
    const sampleRate = 22050;
    final sampleCount = (sampleRate * durationSec).round();
    final bytes = ByteData(sampleCount * 2);

    double phase = 0;
    for (int i = 0; i < sampleCount; i++) {
      final t = i / sampleCount;
      final freq = freqStart + (freqEnd - freqStart) * t;
      phase += 2 * math.pi * freq / sampleRate;
      final env = math.sin(math.pi * math.min(1.0, t * 8)) * (1.0 - t);
      final sample = (math.sin(phase) * env * volume * 32767)
          .round()
          .clamp(-32767, 32767);
      bytes.setInt16(i * 2, sample, Endian.little);
    }
    return bytes.buffer.asUint8List();
  }

  static Uint8List _buildSequence(
    List<({double freq, double dur})> notes, {
    double volume = 0.4,
  }) {
    const sampleRate = 22050;
    final totalSamples =
        notes.fold<int>(0, (sum, n) => sum + (sampleRate * n.dur).round());
    final bytes = ByteData(totalSamples * 2);

    int offset = 0;
    for (final note in notes) {
      final count = (sampleRate * note.dur).round();
      for (int i = 0; i < count; i++) {
        final t = i / count;
        final phase = 2 * math.pi * note.freq * (i / sampleRate);
        final env = math.min(1.0, t * 12) * (1.0 - t * 0.85);
        final val = (math.sin(phase) + 0.25 * math.sin(phase * 2)) *
            0.8 *
            env *
            volume *
            32767;
        bytes.setInt16((offset + i) * 2, val.round().clamp(-32767, 32767), Endian.little);
      }
      offset += count;
    }
    return bytes.buffer.asUint8List();
  }
}
