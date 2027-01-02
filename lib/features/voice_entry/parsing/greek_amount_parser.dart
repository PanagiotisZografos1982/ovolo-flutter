/// Finds explicit euro amounts in Greek expense transcripts.
library;

import 'greek_number_parser.dart';
import 'greek_text.dart';
import 'parsed_field.dart';

// All words are in the normalized form of GreekToken.normalized.

const _euroSymbol = '€';
const _euroWords = {'ευρω', 'euro', 'euros', 'eur'};

// λεπτά can also mean minutes. σεντ cannot.
const _minuteOrCentWords = {'λεπτο', 'λεπτα', 'λεπτων'};
const _centOnlyWords = {'σεντ', 'σεντσ', 'cent', 'cents'};

// Common other currencies. Any currency symbol except € is also recognized.
const _foreignWords = {
  'δολαριο',
  'δολαρια',
  'δολαριων',
  'λιρα',
  'λιρεσ',
  'λιρων',
  'στερλινα',
  'στερλινεσ',
  'φραγκο',
  'φραγκα',
  'φραγκων',
  'γιεν',
  'usd',
  'gbp',
  'chf',
};

// Shorten a larger number, as in "5k ευρώ".
const _multipliers = {'k', 'κ', 'χιλ', 'εκατ'};

const _and = 'και';
const _times = 'φορεσ';
const _halfWords = {'μισο', 'μιση'};

// Hyphen-minus, Unicode hyphens and dashes, and the minus sign.
const _minusSigns = {
  '-',
  '\u2010',
  '\u2011',
  '\u2012',
  '\u2013',
  '\u2014',
  '\u2015',
  '\u2212',
  'μειον',
  'πλην',
};

// Spoken decimal separators. κόμα is a common misspelling of κόμμα. The digits
// after them are unclear: δώδεκα κόμμα πέντε can mean 12,05 or 12,50.
const _spokenSeparators = {'κομμα', 'κομα', 'τελεια'};

// Between two numbers, these make a range, alternative or calculation. η is
// the normalized form of ή (or).
const _rangeConnectors = {
  ..._minusSigns,
  ..._spokenSeparators,
  '+',
  '/',
  '*',
  '×',
  'x',
  'χ',
  'επι',
  _times,
  'συν',
  'παρα',
  'εωσ',
  'ωσ',
  'μεχρι',
  'η',
};

// These link two numbers, as in "3 ευρώ με 5", unless the second one counts
// something, as in "5 ευρώ με 2 καφέδες".
const _looseConnectors = {'με', ','};

// Any of these links a number to the amount after it, as in "3 με 5 ευρώ".
const _connectorsBefore = {
  ..._rangeConnectors,
  ..._looseConnectors,
  _and,
  '.',
  ':',
};

// Can follow a complete amount. Any other word is treated as a counted noun,
// as in "5 ευρώ και μισό κιλό".
const _functionWords = {
  _and,
  'η',
  'για',
  'με',
  'σε',
  'απο',
  'στο',
  'στον',
  'στη',
  'στην',
  'στα',
  'στισ',
  'στουσ',
  'ο',
  'το',
  'τον',
  'τη',
  'την',
  'τα',
  'τισ',
  'τουσ',
  'σημερα',
  'χθεσ',
  'χτεσ',
  'εχθεσ',
  'προχθεσ',
  'προχτεσ',
  ..._fillers,
};

// Skipped when looking for the word that gives λεπτά its meaning.
const _fillers = {'μονο', 'περιπου', 'συνολικα'};

const _moneyCuesBefore = {
  'πληρωσα',
  'πληρωσεσ',
  'πληρωσε',
  'πληρωσαμε',
  'πληρωσατε',
  'πληρωσαν',
  'πληρωνω',
  'κοστισε',
  'κοστισαν',
  'κοστιζει',
  'κοστιζουν',
  'χρεωσε',
  'χρεωσαν',
  'χρεωθηκα',
};

// Show that a new statement about a payment starts here, so that a negation in
// an earlier one does not matter, as in "δεν είχε ουρά και πλήρωσα 5 ευρώ".
const _paymentVerbs = {
  ..._moneyCuesBefore,
  'εδωσα',
  'εδωσαμε',
  'ξοδεψα',
  'ξοδεψαμε',
  'αγορασα',
  'αγορασαμε',
  'πηρα',
  'πηραμε',
};

// One or two words that put an amount in doubt within the same clause.
const _negations = {'δεν', 'δε', 'μην', 'μη', 'οχι', 'χωρισ να'};
const _incomingCues = {
  'επεστρεψε',
  'επεστρεψαν',
  'επιστραφηκαν',
  'επιστροφη χρηματων',
  'μου εδωσε',
  'μου εδωσαν',
  'μασ εδωσε',
  'μασ εδωσαν',
  'ρεστα',
};
const _back = 'πισω';

// Always end a clause. A comma or και can also be inside one.
const _clauseEnds = {'.', ';', '\u037e', '!', '?', '…', 'αλλα', 'ομωσ'};

// After και, these mean that the amount is higher, as in "5 ευρώ και κάτι".
const _openEnds = {'κατι', 'ψιλα'};

// Price per unit, as in "5 ευρώ το κιλό", "5 ευρώ ο ένας" or "ανά κιλό".
const _articles = {'ο', 'η', 'το', 'τον', 'τη', 'την'};
const _perWords = {
  'ανα',
  'καθε',
  'κατ',
  'εκαστοσ',
  'εκαστη',
  'εκαστο',
  'εκαστον',
  'εκαστου',
};

// Directly before the price of one item, as in "καφέδες από 2 ευρώ".
const _unitCuesBefore = {
  'προσ',
  'απο',
  'επι',
  'x',
  'χ',
  '×',
  '*',
  'των',
  'στα',
};
const _pluralArticles = {'τα', 'οι', 'τισ', 'τουσ'};

const _unitNouns = {
  'κιλο',
  'λιτρο',
  'μετρο',
  'τεμαχιο',
  'κομματι',
  'ατομο',
  'ωρα',
  'μερα',
  'ημερα',
  'μηνα',
  'εβδομαδα',
  'βδομαδα',
  'χρονο',
};
const _eachPronouns = {'καθενασ', 'καθεναν', 'καθενα', 'καθεμια', 'καθεισ'};
const _unitPronouns = {'ενασ', 'εναν', 'ενα', 'μια', ..._eachPronouns};

// Price per unit only after an article, as in "5 ευρώ το πακέτο".
const _containerNouns = {
  'πακετο',
  'κουτι',
  'κουτακι',
  'μπουκαλι',
  'ποτηρι',
  'μεριδα',
  'ζευγαρι',
  'φορα',
};

// Can stand between an amount and "each", as in "5 ευρώ για τον καθένα".
const _eachPrepositions = {'για', 'σε', 'στον', 'στην', 'στο'};

// After an amount and an article, these name a time or the whole purchase, as
// in "5 ευρώ το πρωί" or "8 ευρώ το σύνολο", and not one of several items.
const _notItemNouns = {
  'πρωι',
  'μεσημερι',
  'απογευμα',
  'βραδυ',
  'νυχτα',
  'δευτερα',
  'τριτη',
  'τεταρτη',
  'πεμπτη',
  'παρασκευη',
  'σαββατο',
  'κυριακη',
  'περασμενη',
  'περασμενο',
  'προηγουμενη',
  'προηγουμενο',
  'συνολο',
  'λογαριασμοσ',
  'λογαριασμο',
  'παραγγελια',
};

// Counted by a number without being something that was bought.
const _durationNouns = {
  'ωρεσ',
  'μερεσ',
  'ημερεσ',
  'εβδομαδεσ',
  'βδομαδεσ',
  'μηνεσ',
  'χρονια',
  _times,
};

final _monthName = RegExp(
  '^(ιανουαρ|γεναρ|φεβρουαρ|φλεβαρ|μαρτ|απριλ|μα[ϊι]ο|ιουν|ιουλ|αυγουστ|'
  'σεπτεμβρ|οκτωβρ|νοεμβρ|δεκεμβρ)',
);

// One or two words directly before the number.
const _timeCuesBefore = {
  'πριν',
  'πριν απο',
  'μετα απο',
  'υστερα απο',
  'σε',
  'εδω και',
  'καθε',
  'ωρα',
  'ωρα και',
  'ωρεσ',
  'ωρεσ και',
  'περιμενα',
  'περιμενε',
  'περιμεναμε',
  'περιμεναν',
  'περιμενω',
  'αργησα',
  'αργησε',
  'αργησαμε',
  'καθυστερησα',
  'καθυστερησε',
  'κρατησε',
  'διαρκεσε',
  'διαρκει',
  'περπατησα',
  'περπατησαμε',
  'οδηγησα',
  'οδηγησαμε',
};

// One to three words directly after λεπτά.
const _timeCuesAfter = {
  'πριν',
  'μετα',
  'αργοτερα',
  'νωριτερα',
  'καθυστερηση',
  'αναμονη',
  'περπατημα',
  'ποδαροδρομο',
  'δρομοσ',
  'δρομο',
  'διαδρομη',
  'οδηγηση',
  'με τα ποδια',
};

const _maxEuros = 999999;
const _maxCents = _maxEuros * 100 + 99;

final _decimal = RegExp(r'^([0-9]+)[.,]([0-9]{1,2})$');
final _innerHyphen = RegExp('[-\u2010\u2011]');
final _startsWithLetter = RegExp(r'^\p{L}', unicode: true);
final _currencySymbol = RegExp(r'^\p{Sc}', unicode: true);

/// Reads the euro amount in [source] as exact integer cents.
///
/// **Scanning.** Every currency word or symbol is examined from left to right,
/// with the number next to it. Numbers without a currency are never amounts.
/// The supported expressions are:
/// * `N ευρώ`, `N €` and `€ N`, where N is a number supported by
///   [parseGreekNumber] or has one or two decimals, such as `3,5` or `3.50`.
///   After a number, `euro` and `EUR` are the same as `ευρώ`
/// * `μισό ευρώ`, `N και μισό ευρώ` and `N ευρώ και μισό`
/// * `N ευρώ [και] C λεπτά`, where N is whole and C is from 0 to 99
/// * `C λεπτά`, where C is from 1 to 99
///
/// **Standalone λεπτά.** It is an amount directly after a payment word, such as
/// πλήρωσα. It is skipped next to a time word, such as πριν or περίμενα.
/// Otherwise, or with both, its candidate is reported as ambiguous. Minutes
/// after euros, as in "5 ευρώ και δέκα λεπτά με τα πόδια", are not added.
///
/// **Context.** A readable amount is only ambiguous if nearby words suggest a
/// negated payment, incoming money or a unit price, as in "δεν πλήρωσα",
/// "μου επέστρεψαν" and "το κιλό". An item after the amount, as in "2 ευρώ τον
/// καφέ", is a unit price after με or beside several items. This is a short word
/// list, not an understanding of the sentence, so other contexts are not
/// detected.
///
/// **Invalid expressions.** Zero, negative and out-of-range amounts, digit
/// grouping, suffixes such as `5k`, extra decimals, spoken decimal separators
/// such as `12 κόμμα 50`, ranges, calculations,
/// incompatible fractions and other currencies are invalid. So is an amount with
/// an unexplained number beside it, because reading only part of an expression
/// could give a wrong value.
///
/// **Result.** [InvalidField] if any expression is invalid, even when others
/// are readable. Otherwise [MissingField] for no amount, [FoundField] for one
/// clear amount and [AmbiguousField] for anything else. Amounts are never added
/// up, chosen between or merged, even when they are equal.
ParsedField<int> parseGreekAmount(String source) =>
    _AmountScanner(source).scan();

/// A number expression, with its value in cents if it counts euros.
final class _Number {
  const _Number(
    this.startToken,
    this.endToken, {
    this.cents,
    this.isWhole = false,
    this.isHalfWord = false,
  });

  final int startToken;
  final int endToken;

  /// Null if the expression is malformed or unsupported.
  final int? cents;

  /// Whether this is a valid number without a fraction.
  final bool isWhole;

  /// Whether this is μισό on its own.
  final bool isHalfWord;

  /// The plain value. Only meaningful if [isWhole].
  int get units => cents! ~/ 100;
}

final class _AmountScanner {
  _AmountScanner(this._source) : _tokens = tokenizeGreekText(_source) {
    var position = 0;
    while (position < _tokens.length) {
      final number = _readNumber(position);
      if (number == null) {
        position++;
        continue;
      }
      _numberFrom[number.startToken] = number;
      _numberTo[number.endToken] = number;
      position = number.endToken;
    }
  }

  final String _source;
  final List<GreekToken> _tokens;

  // Numbers by their first token, and by the token just after them.
  final _numberFrom = <int, _Number>{};
  final _numberTo = <int, _Number>{};

  final _candidates = <ParsedCandidate<int>>[];
  final _invalidSpans = <SourceSpan>[];
  bool _hasUnclearCandidate = false;

  /// The token just after the last expression. Earlier tokens are not reused.
  int _used = 0;

  ParsedField<int> scan() {
    for (var i = 0; i < _tokens.length; i++) {
      if (i < _used) continue;
      if (_isEuro(i)) {
        _readEuros(i);
      } else if (_isCent(i)) {
        _readStandaloneCents(i);
      } else if (_isForeign(i)) {
        _readForeignCurrency(i);
      } else if (_isHyphenatedAmount(i)) {
        _addInvalid(i, i + 1);
      }
    }
    if (_invalidSpans.isNotEmpty) {
      return InvalidField(_invalidSpans, candidates: _candidates);
    }
    if (_candidates.isEmpty) return const MissingField();
    if (_candidates.length == 1 && !_hasUnclearCandidate) {
      return FoundField(_candidates.single);
    }
    return AmbiguousField(_candidates);
  }

  // Reading numbers.

  _Number? _readNumber(int position) {
    if (_halfWords.contains(_word(position))) return _readHalf(position);
    if (_hyphenParts(position).any(_isNumberWord)) {
      // Such as πέντε-έξι, which can be a range or a list.
      return _Number(position, position + 1);
    }
    return switch (parseGreekNumber(_tokens, position)) {
      NoGreekNumber() => null,
      GreekNumber(
        :final startToken,
        :final endToken,
        :final whole,
        :final hasHalf,
      ) =>
        _Number(
          startToken,
          endToken,
          cents: whole * 100 + (hasHalf ? 50 : 0),
          isWhole: !hasHalf,
        ),
      UnsupportedGreekNumber(:final startToken, :final endToken) => _Number(
        startToken,
        endToken,
        cents: endToken - startToken == 1
            ? _decimalCents(_tokens[startToken].text)
            : null,
      ),
    };
  }

  /// Reads μισό, joined with a number before it as in πέντε και μισό.
  ///
  /// The joined number starts at the same token as the earlier one, so storing
  /// it also replaces the earlier entry in [_numberFrom].
  _Number _readHalf(int position) {
    final hasAnd = _word(position - 1) == _and;
    final before = _numberTo.remove(hasAnd ? position - 1 : position);
    if (before == null) {
      return _Number(position, position + 1, cents: 50, isHalfWord: true);
    }
    return _Number(
      before.startToken,
      position + 1,
      cents: hasAnd && before.isWhole ? before.cents! + 50 : null,
    );
  }

  static int? _decimalCents(String text) {
    final match = _decimal.firstMatch(text);
    if (match == null) return null;
    // Null when the digits do not fit in an int.
    final euros = int.tryParse(match[1]!);
    if (euros == null || euros > _maxEuros) return null;
    return euros * 100 + int.parse(match[2]!.padRight(2, '0'));
  }

  // Reading amounts.

  void _readEuros(int currency) {
    final before = _numberTo[currency];
    if (before != null && before.startToken >= _used) {
      _addEuros(before, before.startToken, currency + 1);
      return;
    }

    final after = _numberFrom[currency + 1];
    final isSymbol = _tokens[currency].text == _euroSymbol;

    // Such as 5k ευρώ or 5 χιλ. ευρώ. In "3D €5" the symbol belongs to the 5.
    final suffix = _word(currency - 1) == '.' ? currency - 2 : currency - 1;
    final shortened = _numberTo[suffix];
    if (shortened != null &&
        shortened.startToken >= _used &&
        (_multipliers.contains(_word(suffix)) ||
            (_isSuffix(suffix) && !(isSymbol && after != null)))) {
      _addInvalid(
        _conflictBefore(shortened.startToken) ?? shortened.startToken,
        currency + 1,
      );
      return;
    }

    if (isSymbol) {
      if (after == null) {
        _addInvalid(_conflictBefore(currency) ?? currency, currency + 1);
      } else {
        _addEuros(after, currency, after.endToken);
      }
      return;
    }

    // The word on its own, as in "σε ευρώ", is not an amount.
    if (after != null && !_isCurrency(after.endToken)) {
      _addInvalid(currency, after.endToken);
    } else if (_conflictBefore(currency) case final start?) {
      _addInvalid(start, currency + 1);
    } else if (_followsExpression(currency)) {
      _addInvalid(currency, currency + 1);
    }
  }

  void _addEuros(_Number number, int start, int end) {
    // Such as €1e3 or €5k.
    final hasSuffix = end == number.endToken && _isSuffix(end);
    final conflict = _conflictBefore(start);
    final (cents, extendedEnd, hasMinutes) = _readRest(
      hasSuffix || conflict != null ? null : number.cents,
      hasSuffix ? end + 1 : end,
      isEuro: true,
      canAddFraction: number.isWhole,
    );
    _add(cents, conflict ?? start, extendedEnd, isClear: !hasMinutes);
  }

  void _readForeignCurrency(int currency) {
    final before = _numberTo[currency];
    final after = _numberFrom[currency + 1];
    if (before != null && before.startToken >= _used) {
      final start = before.startToken;
      _addInvalid(_conflictBefore(start) ?? start, currency + 1);
    } else if (after != null && !_isWord(currency)) {
      _addInvalid(_conflictBefore(currency) ?? currency, after.endToken);
    } else if (_followsExpression(currency)) {
      // A second currency, as in "€5 δολάρια".
      _addInvalid(currency, currency + 1);
    }
  }

  void _readStandaloneCents(int currency) {
    final number = _numberTo[currency];
    if (number == null || number.startToken < _used) {
      // A second currency, as in "€5 λεπτά".
      if (_followsExpression(currency)) _addInvalid(currency, currency + 1);
      return;
    }

    final conflict = _conflictBefore(number.startToken);
    final start = conflict ?? number.startToken;
    final cue = _skipFillersBefore(start);
    final hasMoneyCue =
        _centOnlyWords.contains(_word(currency)) ||
        _moneyCuesBefore.contains(_word(cue));
    final hasTimeCue =
        _timeCuesBefore.contains(_word(cue)) ||
        _timeCuesBefore.contains('${_word(cue - 1)} ${_word(cue)}') ||
        _hasTimeCueAfter(currency + 1);
    if (hasTimeCue && !hasMoneyCue) {
      _used = currency + 1;
      return;
    }

    final isValid = conflict == null && number.isWhole && number.units <= 99;
    final (cents, end, _) = _readRest(
      isValid ? number.units : null,
      currency + 1,
      isEuro: false,
      canAddFraction: false,
    );
    _add(cents, start, end, isClear: hasMoneyCue && !hasTimeCue);
  }

  /// Reads the numbers that belong to the amount ending at token [end].
  ///
  /// Returns the total, the new end and whether minutes follow. The total is
  /// null if the numbers do not form one valid amount.
  (int?, int, bool) _readRest(
    int? cents,
    int end, {
    required bool isEuro,
    required bool canAddFraction,
  }) {
    var total = cents;
    var position = end;
    var hasMinutes = false;
    void include(int? fraction, int newEnd) {
      final current = total;
      total = current == null || fraction == null || !canAddFraction
          ? null
          : current + fraction;
      position = newEnd;
      canAddFraction = false;
    }

    while (true) {
      final hasAnd = _word(position) == _and;
      final next = _numberFrom[hasAnd ? position + 1 : position];
      // A number with its own currency is a separate amount.
      if (next == null || _isEuro(next.endToken) || _isForeign(next.endToken)) {
        break;
      }

      final after = next.endToken;
      if (_isCent(after)) {
        if (!isEuro) break;
        // As in "5 ευρώ και δέκα λεπτά αργότερα".
        if (!_centOnlyWords.contains(_word(after)) &&
            _hasTimeCueAfter(after + 1)) {
          hasMinutes = true;
          break;
        }
        final isValid = next.isWhole && next.units <= 99;
        include(isValid ? next.units : null, after + 1);
        continue;
      }

      final countsNoun = _isNoun(after);
      if (next.isHalfWord) {
        if (countsNoun && !hasAnd) break;
        include(hasAnd && !countsNoun ? 50 : null, after);
        continue;
      }

      // "5 ευρώ δύο καφέδες" is a quantity, but "5 ευρώ πενήντα" can mean 5,50.
      final isQuantity =
          countsNoun &&
          next.isWhole &&
          next.units < 10 &&
          (hasAnd || !_isAttached(position));
      if (isQuantity) break;
      include(null, after);
    }

    // As in "3 ευρώ έως 5".
    var connectorEnd = position;
    var isLoose = true;
    while (true) {
      final word = _word(connectorEnd);
      if (_rangeConnectors.contains(word) || _isGlue(connectorEnd)) {
        isLoose = false;
      } else if (!_looseConnectors.contains(word) &&
          (connectorEnd == position || word != _and)) {
        break;
      }
      connectorEnd++;
    }
    final linked = _numberFrom[connectorEnd];
    if (connectorEnd > position &&
        linked != null &&
        !_isCurrency(linked.endToken) &&
        !(isLoose && _isNoun(linked.endToken))) {
      return (null, linked.endToken, hasMinutes);
    }
    return (total, position, hasMinutes);
  }

  /// The first token of a sign, number or word that changes the meaning of the
  /// expression starting at token [start], or null if there is none.
  int? _conflictBefore(int start) {
    var first = start;
    int? sign;
    while (first > _used &&
        (_connectorsBefore.contains(_word(first - 1)) || _isGlue(first - 1))) {
      first--;
      if (_minusSigns.contains(_word(first)) || _word(first) == '+') {
        sign = first;
      }
    }
    final number = _numberTo[first];
    if (number != null && number.startToken >= _used) {
      return _conflictBefore(number.startToken) ?? number.startToken;
    }
    if (sign != null) return sign;

    // Such as 1e3, where only the 3 is next to the currency.
    if (start > _used && _isAttached(start) && _isWord(start - 1)) {
      var attached = start - 1;
      while (attached > _used && _isAttached(attached)) {
        attached--;
      }
      return attached;
    }
    return null;
  }

  /// Whether the words around an amount suggest that it was not simply paid.
  bool _isDoubtful(int start, int end) =>
      _isUnitPrice(start, end) ||
      _isItemPrice(start, end) ||
      _isPartial(end) ||
      _isIncomingOrNegated(start, end) ||
      _word(_skipFillersBefore(start)) == _back ||
      _word(end) == _back;

  bool _isUnitPrice(int start, int end) {
    final next = _word(end);
    final afterNext = _word(end + 1);
    final beforeStart = _word(start - 1);
    return _perWords.contains(next) ||
        _unitNouns.contains(next) ||
        next == '/' ||
        (_articles.contains(next) &&
            (_unitNouns.contains(afterNext) ||
                _containerNouns.contains(afterNext) ||
                _unitPronouns.contains(afterNext) ||
                _perWords.contains(afterNext))) ||
        _isForEach(end) ||
        // As in "2 ευρώ τα 100 γραμμάρια".
        (_pluralArticles.contains(next) && _numberFrom.containsKey(end + 1)) ||
        _unitCuesBefore.contains(_word(_skipFillersBefore(start))) ||
        // As in "δέκα από τα 50 ευρώ".
        (beforeStart == 'τα' && _word(start - 2) == 'απο') ||
        _perWords.contains(_word(start - 2)) ||
        // As in "κάθε καφές κάνει 2 ευρώ", but not "κάθε πρωί πλήρωσα 2 ευρώ".
        (_perWords.contains(_word(start - 3)) &&
            !_notItemNouns.contains(_word(start - 2))) ||
        (_articles.contains(_word(start - 2)) &&
            _unitNouns.contains(beforeStart));
  }

  /// Whether "each" follows, as in "5 ευρώ καθένας" or "5 ευρώ για τον καθένα".
  bool _isForEach(int end) {
    var index = end;
    if (_eachPrepositions.contains(_word(index))) index++;
    if (_perWords.contains(_word(index))) return true;
    if (_articles.contains(_word(index))) index++;
    return _eachPronouns.contains(_word(index));
  }

  /// Whether the amount may be the price of one of several items.
  ///
  /// As in "καφέδες με 2 ευρώ τον καφέ". An item alone is not enough, because
  /// "πλήρωσα 5 ευρώ το ταξί" is a complete payment.
  bool _isItemPrice(int start, int end) {
    final item = _word(end + 1);
    if (!_articles.contains(_word(end)) ||
        !_isNoun(end + 1) ||
        _notItemNouns.contains(item) ||
        _monthName.hasMatch(item!)) {
      return false;
    }
    return _word(_skipFillersBefore(start)) == 'με' ||
        _hasCountBefore(start) ||
        _hasCountAfter(end + 2) ||
        _hasPluralOf(item, start, end);
  }

  /// Whether the same sentence counts at least two of something before [start].
  bool _hasCountBefore(int start) {
    for (var i = start - 1; i >= 0; i--) {
      if (_clauseEnds.contains(_word(i))) return false;
      final number = _numberFrom[i];
      if (number == null || !number.isWhole || number.units < 2) continue;
      final counted = number.endToken;
      if (_isNoun(counted) &&
          !_isCurrency(counted) &&
          !_paymentVerbs.contains(_word(counted)) &&
          !_durationNouns.contains(_word(counted)) &&
          !_monthName.hasMatch(_word(counted)!)) {
        return true;
      }
    }
    return false;
  }

  /// Whether a verb is followed by a count on its own after token [index], as
  /// in "2 ευρώ ο καφές και πήραμε τέσσερις".
  bool _hasCountAfter(int index) {
    for (var i = index; i < _tokens.length; i++) {
      if (_clauseEnds.contains(_word(i))) return false;
      final number = _numberFrom[i];
      if (number != null &&
          number.isWhole &&
          number.units >= 2 &&
          _isNoun(i - 1) &&
          !_isWord(number.endToken)) {
        return true;
      }
    }
    return false;
  }

  /// Whether the transcript also has the plural of [item], as in καφέδες for
  /// καφέ. Exact forms only, so that καφετέρια is not taken for a plural.
  bool _hasPluralOf(String item, int start, int end) {
    if (item.length < 4) return false;
    final base = _withoutSigma(item);
    final stem = base.substring(0, base.length - 1);
    final plurals = {
      for (final ending in ['εσ', 'α', 'οι', 'ουσ']) '$stem$ending',
      for (final ending in ['α', 'δεσ', 'τα']) '$base$ending',
    };
    for (var i = 0; i < _tokens.length; i++) {
      if (i >= start && i <= end + 1) continue;
      final word = _word(i)!;
      // καφές is καφέ in another case, not a plural.
      if (plurals.contains(word) && _withoutSigma(word) != base) return true;
    }
    return false;
  }

  static String _withoutSigma(String word) =>
      word.endsWith('σ') ? word.substring(0, word.length - 1) : word;

  /// Whether the words after the amount say that the total is higher, as in
  /// "5 ευρώ και κάτι" or "5 ευρώ δύο φορές".
  bool _isPartial(int end) {
    final next = _numberFrom[end];
    return (_word(end) == _and && _openEnds.contains(_word(end + 1))) ||
        (next != null && _word(next.endToken) == _times);
  }

  bool _isIncomingOrNegated(int start, int end) {
    bool hasCue(Set<String> cues, int index) =>
        cues.contains(_word(index)) ||
        cues.contains('${_word(index)} ${_word(index + 1)}');

    var hasPayment = false;
    for (var i = start - 1; i >= 0; i--) {
      if (_clauseEnds.contains(_word(i))) break;
      if (hasPayment && (_word(i) == _and || _word(i) == ',')) break;
      if (hasCue(_negations, i) || hasCue(_incomingCues, i)) return true;
      if (_paymentVerbs.contains(_word(i))) hasPayment = true;
    }
    // After the amount, a negation counts only if it is about paying.
    for (var i = end; i < _tokens.length; i++) {
      final word = _word(i);
      if (_clauseEnds.contains(word) || word == _and || word == ',') break;
      if (hasCue(_incomingCues, i)) return true;
      if (_negations.contains(word) && _paymentVerbs.contains(_word(i + 1))) {
        return true;
      }
    }
    return false;
  }

  void _add(int? cents, int start, int end, {bool isClear = true}) {
    if (cents == null || cents <= 0 || cents > _maxCents) {
      _addInvalid(start, end);
      return;
    }
    _candidates.add(ParsedCandidate(cents, _span(start, end)));
    if (!isClear || _isDoubtful(start, end)) _hasUnclearCandidate = true;
    _used = end;
  }

  void _addInvalid(int start, int end) {
    _invalidSpans.add(_span(start, end));
    _used = end;
  }

  // Inspecting tokens. Every index is allowed, including outside the list.

  SourceSpan _span(int startToken, int endToken) =>
      SourceSpan(_source, _tokens[startToken].start, _tokens[endToken - 1].end);

  String? _word(int index) =>
      index < 0 || index >= _tokens.length ? null : _tokens[index].normalized;

  bool _isEuro(int index) =>
      _word(index) == _euroSymbol || _euroWords.contains(_word(index));

  bool _isCent(int index) =>
      _minuteOrCentWords.contains(_word(index)) ||
      _centOnlyWords.contains(_word(index));

  bool _isForeign(int index) =>
      _foreignWords.contains(_word(index)) ||
      (_word(index) != _euroSymbol &&
          _currencySymbol.hasMatch(_word(index) ?? ''));

  bool _isCurrency(int index) =>
      _isEuro(index) || _isCent(index) || _isForeign(index);

  /// Whether letters after a number change its value, as in 5k or 5 χιλ.
  bool _isSuffix(int index) =>
      _isWord(index) &&
      (_isAttached(index) || _multipliers.contains(_word(index)));

  bool _hasTimeCueAfter(int index) =>
      _timeCuesAfter.contains(_word(index)) ||
      _timeCuesAfter.contains(
        '${_word(index)} ${_word(index + 1)} ${_word(index + 2)}',
      );

  /// The last token before [start] that is not a filler such as μόνο.
  int _skipFillersBefore(int start) {
    var index = start - 1;
    while (_fillers.contains(_word(index))) {
      index--;
    }
    return index;
  }

  bool _isWord(int index) => _startsWithLetter.hasMatch(_word(index) ?? '');

  /// Whether the token can be a noun counted by the number before it.
  bool _isNoun(int index) =>
      _isWord(index) && !_functionWords.contains(_word(index));

  /// Whether nothing separates the token from the one before it.
  bool _isAttached(int index) =>
      index > 0 &&
      index < _tokens.length &&
      _tokens[index - 1].end == _tokens[index].start;

  /// Whether a symbol joins its neighbors without spaces, as in 1'000 or 5:30.
  bool _isGlue(int index) =>
      _isAttached(index) &&
      _isAttached(index + 1) &&
      !_isWord(index) &&
      !_isCurrency(index) &&
      !_numberFrom.containsKey(index) &&
      !_numberTo.containsKey(index + 1);

  bool _followsExpression(int index) => index > 0 && index == _used;

  /// The parts of a hyphenated word, or nothing for any other token.
  List<String> _hyphenParts(int index) {
    final word = _word(index)!;
    return _isWord(index) && word.contains(_innerHyphen)
        ? word.split(_innerHyphen)
        : const [];
  }

  bool _isHyphenatedAmount(int index) {
    final parts = _hyphenParts(index);
    return parts.any(_euroWords.contains) && parts.any(_isNumberWord);
  }

  static bool _isNumberWord(String word) =>
      parseGreekNumber(tokenizeGreekText(word), 0) is GreekNumberSpan;
}
