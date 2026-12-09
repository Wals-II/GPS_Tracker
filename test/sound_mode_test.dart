import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/sound_mode.dart';

void main() {
  test('le bouton défile voix → bip → muet → voix', () {
    expect(SoundMode.voice.next, SoundMode.chime);
    expect(SoundMode.chime.next, SoundMode.silent);
    expect(SoundMode.silent.next, SoundMode.voice);
  });

  test('seule la voix parle ; seul le bip bipe', () {
    expect(SoundMode.voice.speaks, isTrue);
    expect(SoundMode.chime.speaks, isFalse);
    expect(SoundMode.silent.speaks, isFalse);

    expect(SoundMode.chime.chimesOnly, isTrue);
    expect(SoundMode.voice.chimesOnly, isFalse);
    expect(SoundMode.silent.chimesOnly, isFalse);
  });
}
