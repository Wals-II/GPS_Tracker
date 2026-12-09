import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../nav/voice_service.dart';

/// Choix de la voix de guidage parmi celles installées sur l'appareil.
///
/// **Une app ne fabrique pas de voix, elle utilise celles du système.** La
/// qualité dépend entièrement du moteur : Android livre les voix neuronales
/// de Google, iOS celles de Siri, Windows des voix de synthèse d'avant 2015.
/// C'est la raison, et la seule, pour laquelle le guidage sonne robotique
/// sur un PC et naturel sur un téléphone.
///
/// Cet écran ne peut donc pas améliorer une voix — il peut seulement laisser
/// entendre celles qui existent et garder la meilleure.
class VoicePickerScreen extends ConsumerStatefulWidget {
  const VoicePickerScreen({super.key});

  @override
  ConsumerState<VoicePickerScreen> createState() => _VoicePickerScreenState();
}

class _VoicePickerScreenState extends ConsumerState<VoicePickerScreen> {
  List<VoiceChoice>? _voices;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final voices = await ref.read(voiceServiceProvider).availableVoices();
    if (mounted) setState(() => _voices = voices);
  }

  @override
  Widget build(BuildContext context) {
    final voices = _voices;
    final current = ref.watch(preferredVoiceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Voix du guidage')),
      body: voices == null
          ? const Center(child: CircularProgressIndicator())
          : voices.isEmpty
              ? const _NoVoices()
              : RadioGroup<String?>(
                  groupValue: current,
                  onChanged: (name) => _choose(
                    name == null
                        ? null
                        : voices.firstWhere((v) => v.name == name),
                  ),
                  child: ListView(
                    children: [
                      const _Explanation(),
                      const RadioListTile<String?>(
                        value: null,
                        title: Text('Automatique'),
                        subtitle: Text(
                          'La plus naturelle parmi celles installées.',
                        ),
                      ),
                      const Divider(),
                      for (final voice in voices)
                        RadioListTile<String?>(
                          value: voice.name,
                          title: Text(voice.name),
                          subtitle: Text(
                            voice.natural
                                ? '${voice.locale} · voix neuronale'
                                : voice.locale,
                          ),
                          secondary: IconButton(
                            tooltip: 'Écouter',
                            icon: const Icon(Icons.volume_up),
                            onPressed: () => _preview(voice),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }

  Future<void> _choose(VoiceChoice? voice) async {
    ref.read(preferredVoiceProvider.notifier).state = voice?.name;
    await ref.read(voiceServiceProvider).useVoice(voice);
    if (voice != null) await _preview(voice);
  }

  /// Essayer avant de choisir : un nom de voix n'apprend rien sur son timbre.
  Future<void> _preview(VoiceChoice voice) async {
    final service = ref.read(voiceServiceProvider);
    await service.useVoice(voice);
    await service.speak('Dans 300 mètres, tournez à gauche.');
  }
}

class _Explanation extends StatelessWidget {
  const _Explanation();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(
          'Ces voix viennent du système, pas de l’app. Un téléphone récent '
          'en propose de neuronales, très proches d’une voix humaine ; un PC '
          'n’a souvent que des voix de synthèse anciennes.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
}

class _NoVoices extends StatelessWidget {
  const _NoVoices();

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Aucune voix française installée sur cet appareil.\n\n'
            'Sur Android : Paramètres, Synthèse vocale, moteur Google, '
            'installer le français.\n'
            'Sur Windows : Paramètres, Heure et langue, Voix.',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
