enum Relation { verb, subject, object, deputy }

enum Rhetoric {
  meaning,
  expression,
  ornament,
  figurative,
  ellipsis,
  fronting,
  brevity,
  expansion,
  metaphor,
}

class Contrast {
  final Rhetoric technique;
  final String before, after, explanation, reference;
  Contrast(
    this.technique,
    this.before,
    this.after,
    this.explanation,
    this.reference,
  ) {
    if (before == after ||
        [before, after, explanation, reference].any((s) => s.trim().isEmpty)) {
      throw const FormatException('contrast requires evidence');
    }
  }
}

class Noun {
  final String nominative, accusative, agreement, gloss;
  const Noun(this.nominative, this.accusative, this.agreement, this.gloss);
}

/// Allomorphs are supplied by a sourced table, never guessed from a root.
class VerbTable {
  final String pattern, reference;
  final Map<String, String> active, passive;
  final List<String> derivatives;
  VerbTable(
    this.pattern,
    Map<String, String> active,
    Map<String, String> passive,
    List<String> derived,
    this.reference,
  ) : active = Map.unmodifiable(active),
      passive = Map.unmodifiable(passive),
      derivatives = List.unmodifiable(derived) {
    if (active.isEmpty ||
        [
          pattern,
          reference,
          ...active.values,
          ...passive.values,
          ...derived,
        ].any((s) => s.trim().isEmpty)) {
      throw const FormatException('incomplete paradigm');
    }
  }
}

typedef Dependency = ({Relation role, int? parent, String reason});

/// Restricted verb-first transitive construction. Other constructions require
/// separate analyses. A transformed sentence cannot inherit its translation.
class Clause {
  final VerbTable verb;
  final Noun subject, object;
  final String source;
  final String? translation;
  final bool isPassive;
  Clause(
    this.verb,
    this.subject,
    this.object,
    this.source, {
    this.translation,
    this.isPassive = false,
  }) {
    if (source.trim().isEmpty) throw const FormatException('source required');
  }
  Clause changeSubject(Noun noun) => Clause(verb, noun, object, source);
  Clause passive() => Clause(verb, subject, object, source, isPassive: true);
  List<String> get words {
    final table = isPassive ? verb.passive : verb.active;
    final value = table[(isPassive ? object : subject).agreement];
    if (value == null) throw StateError('missing agreement form');
    return [
      value,
      if (isPassive)
        object.nominative
      else ...[
        subject.nominative,
        object.accusative,
      ],
    ];
  }

  List<Dependency> get tree => [
    (role: Relation.verb, parent: null, reason: verb.reference),
    if (isPassive)
      (
        role: Relation.deputy,
        parent: 0,
        reason:
            'در این الگو با حذف فاعل، مفعول در جایگاه نایب فاعل صورت مرفوع می‌گیرد. $source',
      )
    else ...[
      (
        role: Relation.subject,
        parent: 0,
        reason: 'فاعل این فعل، مرفوع است. $source',
      ),
      (
        role: Relation.object,
        parent: 0,
        reason: 'مفعول مستقیم فعل، منصوب است. $source',
      ),
    ],
  ];
}

class Workshop {
  final List<Clause> alternatives;
  Workshop(Iterable<Clause> clauses)
    : alternatives = List.unmodifiable(clauses) {
    if (alternatives.isEmpty) throw const FormatException();
  }
  Set<String> translate(String text) => {
    for (final c in alternatives)
      if (c.translation != null) ...[
        if (text == c.words.join(' ')) c.translation!,
        if (text == c.translation) c.words.join(' '),
      ],
  };
  ({bool valid, List<String> corrections, Set<String> sources}) check(
    String input,
  ) {
    final valid = alternatives.any((a) => a.words.join(' ') == input);
    return (
      valid: valid,
      corrections: valid
          ? []
          : [for (final a in alternatives) a.words.join(' ')],
      sources: alternatives.map((a) => a.source).toSet(),
    );
  }
}
