/// A module's answer to one relayed event, as its translator program writes
/// it to the logbook, and the kinds of entry such a program writes.
library;

import 'package:checked_json/checked_json.dart';
import 'package:is_content_id/is_content_id.dart' show BuildId;
import 'package:is_logbook_format/is_logbook_format.dart' show Kind;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEventSource;

import 'refusal.dart';
import 'translated_event.dart';
import 'translated_event_wire.dart';

/// The kinds of entry a source's translator program writes, each named from
/// the source as `RelayedEventSource.kind` names its events, so the station
/// and every module derive them the same way.
extension TranslatorEntryKinds on RelayedEventSource {
  /// `<source>-translated`: one [TranslationAnswer] per relayed event, whose
  /// previous entry is that event.
  Kind get translatedKind => Kind.parse('$value-translated')!;

  /// `<source>-translator-started`: the marker a translator program writes
  /// before its first answer.
  Kind get translatorStartedKind => Kind.parse('$value-translator-started')!;

  /// `<source>-translator-deployed`: a deploy of a translator build.
  Kind get translatorDeployedKind => Kind.parse('$value-translator-deployed')!;
}

/// What a module answered for one relayed event, and the [build] that
/// answered it: the event translated ([AnswerTranslated]), nothing to admit
/// ([AnswerNothingToAdmit]), a body it can't read ([AnswerEventUnreadable]),
/// or an event from before the module started ([AnswerBeforeModuleStarted]).
/// The station decides by the case alone; [build] is the module's record of
/// which image answered.
sealed class TranslationAnswer {
  const TranslationAnswer(this.build);

  final BuildId build;
}

/// The event translated, as [event].
final class AnswerTranslated extends TranslationAnswer {
  const AnswerTranslated(super.build, this.event);

  final AddressedEvent event;
}

/// The module read the event and found nothing to admit.
final class AnswerNothingToAdmit extends TranslationAnswer {
  const AnswerNothingToAdmit(super.build);
}

/// The module could not read the event's body. Carries nothing of the body,
/// nor why.
final class AnswerEventUnreadable extends TranslationAnswer {
  const AnswerEventUnreadable(super.build);
}

/// The event came before the module's start marker, so the module never
/// translates it.
final class AnswerBeforeModuleStarted extends TranslationAnswer {
  const AnswerBeforeModuleStarted(super.build);
}

/// The `case` of an answer that carries no translated event.
enum _AnswerCase {
  nothingToAdmit('nothing-to-admit'),
  eventUnreadable('event-unreadable'),
  beforeModuleStarted('before-module-started');

  const _AnswerCase(this.wire);

  final String wire;

  static final _byWire = {for (final c in values) c.wire: c};

  static _AnswerCase? parse(String wire) => _byWire[wire];
}

/// [answer] as JSON:
///
///     {"build": "sha256:<hex>", "translated": <translated event>}
///     {"build": "sha256:<hex>", "case": <case>}
///
/// The translated event is as [encodeTranslatedEvent] writes it, and
/// `<case>` is `nothing-to-admit`, `event-unreadable` or
/// `before-module-started`.
JsonObject encodeTranslationAnswer(TranslationAnswer answer) => JsonObject.of({
  // BuildId's toString is its one written form; its `hex` is the bare digest.
  'build': '${answer.build}',
  ...switch (answer) {
    AnswerTranslated(:final event) => {
      'translated': encodeTranslatedEvent(event),
    },
    AnswerNothingToAdmit() => {'case': _AnswerCase.nothingToAdmit.wire},
    AnswerEventUnreadable() => {'case': _AnswerCase.eventUnreadable.wire},
    AnswerBeforeModuleStarted() => {
      'case': _AnswerCase.beforeModuleStarted.wire,
    },
  },
});

/// [json] read back as the answer [encodeTranslationAnswer] wrote. A
/// [RefusalHoldingNoSentText] for anything it doesn't write: a build in any
/// other form, both or neither of `translated` and `case`, an unknown case,
/// an extra field, or a translated event [decodeTranslatedEvent] refuses.
TranslationAnswer decodeTranslationAnswer(JsonObject json) {
  if (json.keys.length != 2) throw refused(RefusedPart.answerFields);
  final build = parsedOrRefused(json, RefusedPart.answerBuild, BuildId.parse);
  if (json.has('translated')) {
    final translated = replacingForeignRefusal(
      RefusedPart.answerTranslated,
      () => json.object('translated'),
    );
    return AnswerTranslated(build, decodeTranslatedEvent(translated));
  }
  if (!json.has('case')) throw refused(RefusedPart.answerFields);
  return switch (parsedOrRefused(
    json,
    RefusedPart.answerCase,
    _AnswerCase.parse,
  )) {
    _AnswerCase.nothingToAdmit => AnswerNothingToAdmit(build),
    _AnswerCase.eventUnreadable => AnswerEventUnreadable(build),
    _AnswerCase.beforeModuleStarted => AnswerBeforeModuleStarted(build),
  };
}
