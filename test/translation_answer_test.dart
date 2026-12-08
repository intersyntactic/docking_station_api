import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show BuildId;
import 'package:is_docking_station_api/is_docking_station_api.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEventSource;
import 'package:test/test.dart';

import 'decision_wire_test.dart' show closeAsked, translatedEvents;

final _hex = 'e' * 64;
final _build = BuildId.parse('sha256:$_hex')!;

final _answers = <TranslationAnswer>[
  for (final event in [...translatedEvents, closeAsked])
    AnswerTranslated(_build, event),
  AnswerNothingToAdmit(_build),
  AnswerEventUnreadable(_build),
  AnswerBeforeModuleStarted(_build),
];

/// [answer] through its JSON text and back.
TranslationAnswer _roundTrip(TranslationAnswer answer) =>
    decodeTranslationAnswer(
      JsonObject.decode(jsonEncode(encodeTranslationAnswer(answer))),
    );

TranslationAnswer _decode(Map<String, Object?> json) =>
    decodeTranslationAnswer(JsonObject.of(json));

void main() {
  test('every answer reads back as the case and build it was written as', () {
    for (final answer in _answers) {
      final back = _roundTrip(answer);
      expect(back.runtimeType, answer.runtimeType);
      expect(back.build, answer.build);
      if ((answer, back) case (
        AnswerTranslated(:final event),
        AnswerTranslated(event: final eventBack),
      )) {
        expect(encodeTranslatedEvent(eventBack), encodeTranslatedEvent(event));
      }
    }
  });

  test('the build is written in its prefixed form, which BuildId reads', () {
    final written = encodeTranslationAnswer(AnswerNothingToAdmit(_build));
    expect(written.string('build'), 'sha256:$_hex');
    expect(BuildId.parse(written.string('build')), _build);
  });

  test('the words on the wire are the ones the runtime-module doc names', () {
    String? caseOf(TranslationAnswer answer) {
      final json = encodeTranslationAnswer(answer);
      return json.has('case') ? json.string('case') : null;
    }

    expect(
      [
        AnswerNothingToAdmit(_build),
        AnswerEventUnreadable(_build),
        AnswerBeforeModuleStarted(_build),
      ].map(caseOf),
      ['nothing-to-admit', 'event-unreadable', 'before-module-started'],
    );
    expect(encodeTranslationAnswer(AnswerTranslated(_build, closeAsked)).keys, {
      'build',
      'translated',
    });
  });

  group('an answer is refused when', () {
    final translated = encodeTranslatedEvent(closeAsked);
    final cases = <String, Map<String, Object?>>{
      'the build is bare hex': {'build': _hex, 'case': 'nothing-to-admit'},
      'the build is upper case': {
        'build': 'sha256:${'E' * 64}',
        'case': 'nothing-to-admit',
      },
      'the build is missing': {'case': 'nothing-to-admit'},
      'the build is not a string': {'build': 1, 'case': 'nothing-to-admit'},
      'it has neither translated nor case': {'build': '$_build', 'x': 1},
      'it has both translated and case': {
        'build': '$_build',
        'translated': translated,
        'case': 'nothing-to-admit',
      },
      'the case is unknown': {'build': '$_build', 'case': 'translated'},
      'translated is not an object': {
        'build': '$_build',
        'translated': 'message-said',
      },
      'the translated event is refused': {
        'build': '$_build',
        'translated': translated.withFields({'key': ''}),
      },
      'it has only a build': {'build': '$_build'},
    };
    for (final MapEntry(key: why, value: json) in cases.entries) {
      test(why, () {
        expect(() => _decode(json), throwsA(isA<RefusalHoldingNoSentText>()));
      });
    }
  });

  test('a source names its translator entry kinds from its own name', () {
    final source = RelayedEventSource.parse('whatsapp-linked')!;
    expect(source.translatedKind.name, 'whatsapp-linked-translated');
    expect(
      source.translatorStartedKind.name,
      'whatsapp-linked-translator-started',
    );
    expect(
      source.translatorDeployedKind.name,
      'whatsapp-linked-translator-deployed',
    );
    expect(RelayedEventSource.ofKind(source.translatedKind), isNull);
  });

  test('a translator is behind only an event newer than it reads', () {
    expect(
      TranslatorBehindRelay.of<int>(readsVersion: 2, eventVersion: 3),
      isA<TranslatorBehindRelay<int>>()
          .having((b) => b.readsVersion, 'readsVersion', 2)
          .having((b) => b.eventVersion, 'eventVersion', 3),
    );
    expect(
      TranslatorBehindRelay.of<int>(readsVersion: 2, eventVersion: 2),
      isNull,
    );
    expect(
      TranslatorBehindRelay.of<int>(readsVersion: 2, eventVersion: 1),
      isNull,
    );
  });
}
