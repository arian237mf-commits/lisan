import 'journal.dart';
import 'mastery.dart';

enum RecallKind {
  forward(['prompt', 'answer', 'sourceLanguage', 'targetLanguage']),
  reverse([
    'prompt',
    'answer',
    'targetLanguage',
    'sourceLanguage',
    'reverseOf',
  ]),
  contextual(['sentence', 'gap', 'answer']),
  morphology(['lemma', 'pattern', 'form']),
  root(['word', 'root', 'source']),
  syntax(['sentence', 'role', 'case']),
  audio(['clip', 'transcript', 'answer'], media: true),
  pronunciation(['reference', 'phoneme', 'rubric'], media: true),
  historical(['attestation', 'period', 'sense', 'source']),
  dialogue(['situation', 'register', 'intent', 'rubric']);

  const RecallKind(this.requiredFields, {this.media = false});
  final List<String> requiredFields;
  final bool media;
}

class RecallCard {
  final RecallKind kind;
  final Map<String, String> fields;
  RecallCard(this.kind, Map<String, String> data)
    : fields = Map.unmodifiable(data) {
    if (kind.requiredFields.any(
      (key) => fields[key]?.trim().isNotEmpty != true,
    )) {
      throw const FormatException('retrieval contract');
    }
  }
  bool canAssess({required bool mediaPresent}) => !kind.media || mediaPresent;
}

typedef Due = ({
  DateTime due,
  int step,
  int turns,
  String algorithm,
  String lastId,
});

/// Temporary interval ladder. UTC controls eligibility; logical order breaks ties.
abstract final class Review {
  static const version = 'temporary-days-1';
  static const days = [1, 3, 7, 14];
  static Map<Profile, Due> replay(
    Iterable<StudyEvent> journal,
    Iterable<SessionPlan> plans, {
    Map<String, EvidenceFlag> flags = const {},
    Map<String, String> sounds = const {},
    Map<String, RecallCard> cards = const {},
    Set<String> mediaAvailable = const {},
  }) {
    final unavailable = {
      for (final c in cards.entries)
        if (!c.value.canAssess(mediaPresent: mediaAvailable.contains(c.key)))
          c.key: EvidenceFlag.unavailable,
    };
    final views = Mastery.replay(
      journal,
      plans,
      flags: {...flags, ...unavailable},
      sounds: sounds,
    );
    final schedule = <Profile, Due>{};
    for (final view in views.entries) {
      for (final e in view.value.accepted) {
        final old = schedule[view.key];
        if (old != null && e.utc.isBefore(old.due)) continue;
        final step = old == null || e.result == Outcome.fail
            ? 0
            : (old.step + 1).clamp(0, days.length - 1);
        schedule[view.key] = (
          due: e.utc.add(Duration(days: days[step])),
          step: step,
          turns: (old?.turns ?? 0) + 1,
          algorithm: version,
          lastId: e.id,
        );
      }
    }
    return schedule;
  }
}
