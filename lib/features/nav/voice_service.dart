import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Prononce les annonces de guidage.
///
/// Abstrait pour que `NavController` reste testable : la synthèse vocale
/// n'existe pas dans `flutter_test`, et une annonce ratée est un bug qu'on
/// veut pouvoir détecter sans haut-parleur.
abstract class VoiceService {
  Future<void> speak(String text);
  Future<void> stop();

  /// Bip d'approche d'un repère, pour le mode « bip seul » (silencieux mais
  /// signalant les repères). Sans-effet par défaut.
  Future<void> chime() async {}

  /// Voix françaises installées sur l'appareil, la meilleure en tête.
  ///
  /// La qualité ne dépend pas de l'app mais du moteur du système : Android
  /// livre les voix neuronales de Google, iOS celles de Siri, Windows des
  /// voix de synthèse d'avant 2015. Laisser choisir est tout ce qu'une app
  /// peut faire — elle ne fabrique pas de voix.
  Future<List<VoiceChoice>> availableVoices() async => const [];

  /// Impose une voix. `null` laisse le choix automatique.
  Future<void> useVoice(VoiceChoice? voice) async {}
}

/// Une voix proposée par le système.
class VoiceChoice {
  const VoiceChoice({
    required this.name,
    required this.locale,
    required this.natural,
  });

  final String name;
  final String locale;

  /// Vrai quand le nom porte la marque d'une voix neuronale. Approximatif
  /// par nécessité : aucun moteur n'expose la qualité autrement.
  final bool natural;

  @override
  bool operator ==(Object other) =>
      other is VoiceChoice && other.name == name && other.locale == locale;

  @override
  int get hashCode => Object.hash(name, locale);
}

/// Synthèse système via flutter_tts.
///
/// Toutes les méthodes avalent leurs erreurs : sur une plateforme sans voix
/// installée (Linux, certains Windows), `flutter_tts` lève. Une navigation
/// muette est acceptable ; une navigation qui plante ne l'est pas.
class SystemVoiceService implements VoiceService {
  SystemVoiceService({FlutterTts? tts}) : _tts = tts ?? FlutterTts() {
    unawaited(_configure());
  }

  final FlutterTts _tts;
  bool _ready = false;

  Future<void> _configure() async {
    try {
      await _tts.setLanguage('fr-FR');
      await _pickBestVoice();
      // 0,5 donnait un débit haché, syllabe par syllabe. 0,92 est proche du
      // parler normal : assez lent pour être compris au volant, assez fluide
      // pour ne pas sonner comme un robot d'ascenseur.
      await _tts.setSpeechRate(0.92);
      // Hauteur neutre. Au-dessus de 1, la voix devient nasillarde ; en
      // dessous, pâteuse.
      await _tts.setPitch(1);
      await _tts.setVolume(1);
      // Une annonce ne doit jamais être coupée par la suivante : en
      // conduite, une phrase tronquée est pire que pas d'annonce.
      await _tts.awaitSpeakCompletion(true);
      _ready = true;
    } catch (e) {
      developer.log('synthèse vocale indisponible : $e', name: 'gps');
    }
  }

  /// Choisit la voix française la plus naturelle parmi celles installées.
  ///
  /// La voix par défaut d'une locale est souvent la plus ancienne et la plus
  /// synthétique. Les moteurs récents livrent à côté des voix neuronales,
  /// reconnaissables à leur nom — « Neural », « Natural », « Enhanced »,
  /// « Premium », ou le préfixe `fr-fr-x-` chez Google.
  ///
  /// Silencieux en cas d'échec : sur une plateforme qui n'expose pas la
  /// liste, la voix par défaut reste un repli acceptable.
  Future<void> _pickBestVoice() async {
    try {
      final voices = await _tts.getVoices as List<dynamic>?;
      if (voices == null) return;

      Map<String, String>? best;
      var bestScore = -1;

      for (final raw in voices) {
        if (raw is! Map) continue;
        final voice = raw.map((k, v) => MapEntry('$k', '$v'));
        final locale = (voice['locale'] ?? '').toLowerCase();
        if (!locale.startsWith('fr')) continue;

        final name = (voice['name'] ?? '').toLowerCase();
        var score = 0;
        if (locale.startsWith('fr-fr') || locale == 'fr_fr') score += 2;
        for (final marker in _naturalMarkers) {
          if (name.contains(marker)) score += 5;
        }
        // Les voix « compact » ou « eloquence » sont les anciennes, à éviter
        // quand mieux existe.
        if (name.contains('compact') || name.contains('eloquence')) score -= 4;

        if (score > bestScore) {
          bestScore = score;
          best = voice;
        }
      }

      final name = best?['name'];
      final locale = best?['locale'];
      if (name == null || locale == null) return;
      await _tts.setVoice({'name': name, 'locale': locale});
      developer.log('voix retenue : $name ($locale)', name: 'gps');
    } catch (e) {
      developer.log('choix de voix impossible : $e', name: 'gps');
    }
  }

  static const _naturalMarkers = [
    'neural',
    'natural',
    'enhanced',
    'premium',
    'siri',
    'fr-fr-x-',
  ];

  @override
  Future<void> speak(String text) async {
    if (!_ready) return;
    try {
      await _tts.speak(text);
    } catch (e) {
      developer.log('annonce impossible : $e', name: 'gps');
    }
  }

  @override
  Future<void> stop() async {
    if (!_ready) return;
    try {
      await _tts.stop();
    } catch (_) {
      // Rien à faire d'utile si même l'arrêt échoue.
    }
  }

  @override
  Future<void> chime() async {
    // Son système plutôt qu'un asset audio : pas de dépendance ni de fichier à
    // charger, et c'est un bip court, adapté à une alerte de proximité.
    try {
      await SystemSound.play(SystemSoundType.alert);
    } catch (_) {
      // Plateforme sans son système : on reste muet, sans planter.
    }
  }

  @override
  Future<List<VoiceChoice>> availableVoices() async {
    try {
      final raw = await _tts.getVoices as List<dynamic>?;
      if (raw == null) return const [];

      final out = <VoiceChoice>[];
      for (final entry in raw) {
        if (entry is! Map) continue;
        final voice = entry.map((k, v) => MapEntry('$k', '$v'));
        final locale = voice['locale'] ?? '';
        if (!locale.toLowerCase().startsWith('fr')) continue;
        final name = voice['name'];
        if (name == null || name.isEmpty) continue;

        final lower = name.toLowerCase();
        out.add(VoiceChoice(
          name: name,
          locale: locale,
          natural: _naturalMarkers.any(lower.contains),
        ));
      }

      // Les neuronales d'abord : c'est l'ordre dans lequel on veut les
      // essayer, et celui dans lequel la liste se lit.
      out.sort((a, b) => a.natural == b.natural
          ? a.name.compareTo(b.name)
          : (a.natural ? -1 : 1));
      return out;
    } catch (e) {
      developer.log('liste des voix indisponible : $e', name: 'gps');
      return const [];
    }
  }

  @override
  Future<void> useVoice(VoiceChoice? voice) async {
    try {
      if (voice == null) {
        await _pickBestVoice();
        return;
      }
      await _tts.setVoice({'name': voice.name, 'locale': voice.locale});
    } catch (e) {
      developer.log('voix refusée : $e', name: 'gps');
    }
  }
}

/// Enregistre ce qui aurait été dit. Utilisé par les tests et le mode démo.
class RecordingVoiceService implements VoiceService {
  final List<String> spoken = [];
  int stops = 0;
  int chimes = 0;

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> chime() async => chimes++;

  /// Voix proposées, injectables pour éprouver l'écran de choix.
  List<VoiceChoice> voices = const [];
  VoiceChoice? chosen;

  @override
  Future<List<VoiceChoice>> availableVoices() async => voices;

  @override
  Future<void> useVoice(VoiceChoice? voice) async => chosen = voice;
}
