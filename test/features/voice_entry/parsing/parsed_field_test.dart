import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/voice_entry/parsing/parsed_field.dart';

void main() {
  const source = '👍 5€ ή 5€';
  final first = ParsedCandidate(500, SourceSpan(source, 3, 5));
  final second = ParsedCandidate(500, SourceSpan(source, 8, 10));

  test('spans keep the original text and UTF-16 offsets', () {
    final emoji = SourceSpan(source, 0, 2);
    expect((emoji.text, emoji.start, emoji.end), ('👍', 0, 2));
    expect(first.span.text, '5€');
  });

  test('spans reject ranges outside the source', () {
    for (final (start, end) in [(-1, 2), (3, 2), (0, 11)]) {
      expect(() => SourceSpan(source, start, end), throwsRangeError);
    }
  });

  test('every outcome can be told apart and works with any value type', () {
    String describe(ParsedField<String> field) => switch (field) {
      FoundField(:final candidate) => 'found ${candidate.value}',
      MissingField() => 'missing',
      AmbiguousField(:final candidates) => 'ambiguous ${candidates.length}',
      InvalidField(:final invalidSpans) => 'invalid ${invalidSpans.length}',
    };
    final span = SourceSpan(source, 0, 2);
    final candidate = ParsedCandidate('a', span);
    expect(describe(FoundField(candidate)), 'found a');
    expect(describe(const MissingField()), 'missing');
    expect(describe(AmbiguousField([candidate])), 'ambiguous 1');
    expect(describe(InvalidField([span])), 'invalid 1');
  });

  test('ambiguous fields keep equal values separately and in order', () {
    final field = AmbiguousField([first, second]);
    expect(field.candidates, [same(first), same(second)]);
  });

  test('invalid fields keep readable candidates and default to none', () {
    final field = InvalidField([second.span], candidates: [first]);
    expect(field.invalidSpans, [same(second.span)]);
    expect(field.candidates, [same(first)]);
    expect(InvalidField<int>([first.span]).candidates, isEmpty);
  });

  test('collections are copied and cannot be changed', () {
    final candidates = [first];
    final spans = [second.span];
    final ambiguous = AmbiguousField(candidates);
    final invalid = InvalidField(spans, candidates: candidates);
    candidates.clear();
    spans.clear();
    expect(ambiguous.candidates, hasLength(1));
    expect(invalid.candidates, hasLength(1));
    expect(invalid.invalidSpans, hasLength(1));
    expect(() => ambiguous.candidates.add(second), throwsUnsupportedError);
    expect(() => invalid.candidates.clear(), throwsUnsupportedError);
    expect(() => invalid.invalidSpans.clear(), throwsUnsupportedError);
  });

  test('empty ambiguous and invalid fields are rejected', () {
    expect(() => AmbiguousField<int>([]), throwsArgumentError);
    expect(() => InvalidField<int>([]), throwsArgumentError);
  });
}
