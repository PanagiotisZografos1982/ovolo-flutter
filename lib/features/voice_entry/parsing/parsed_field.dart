/// The possible outcomes of looking for one expense field in a transcript.
library;

/// A piece of the original transcript.
final class SourceSpan {
  /// Throws [RangeError] unless [start] and [end] are a valid range of [source].
  SourceSpan(String source, this.start, this.end)
    : text = source.substring(start, end);

  /// The exact original text.
  final String text;

  /// Offset of the first UTF-16 code unit.
  final int start;

  /// Offset just after the last UTF-16 code unit.
  final int end;
}

/// A possible value and the text it was read from.
final class ParsedCandidate<T> {
  const ParsedCandidate(this.value, this.span);

  final T value;
  final SourceSpan span;
}

/// What a transcript says about one field.
///
/// Only [FoundField] can be used without asking the user.
sealed class ParsedField<T> {
  const ParsedField();
}

/// The transcript gives exactly one clear value.
final class FoundField<T> extends ParsedField<T> {
  const FoundField(this.candidate);

  final ParsedCandidate<T> candidate;
}

/// The transcript does not mention the field.
final class MissingField<T> extends ParsedField<T> {
  const MissingField();
}

/// The transcript needs a decision from the user.
///
/// There are several candidates, or a single one whose meaning is unclear.
final class AmbiguousField<T> extends ParsedField<T> {
  /// Throws [ArgumentError] if [candidates] is empty.
  AmbiguousField(Iterable<ParsedCandidate<T>> candidates)
    : candidates = List.unmodifiable(candidates) {
    if (this.candidates.isEmpty) {
      throw ArgumentError.value(candidates, 'candidates', 'Must not be empty');
    }
  }

  /// Unmodifiable, in source order. Equal values are kept separately.
  final List<ParsedCandidate<T>> candidates;
}

/// The transcript mentions the field in a malformed or unsupported way.
final class InvalidField<T> extends ParsedField<T> {
  /// Throws [ArgumentError] if [invalidSpans] is empty.
  InvalidField(
    Iterable<SourceSpan> invalidSpans, {
    Iterable<ParsedCandidate<T>> candidates = const [],
  }) : invalidSpans = List.unmodifiable(invalidSpans),
       candidates = List.unmodifiable(candidates) {
    if (this.invalidSpans.isEmpty) {
      throw ArgumentError.value(
        invalidSpans,
        'invalidSpans',
        'Must not be empty',
      );
    }
  }

  /// Unmodifiable, in source order. The text that could not be interpreted.
  final List<SourceSpan> invalidSpans;

  /// Unmodifiable, in source order. Readable values elsewhere in the
  /// transcript, which must not be used without asking the user.
  final List<ParsedCandidate<T>> candidates;
}
