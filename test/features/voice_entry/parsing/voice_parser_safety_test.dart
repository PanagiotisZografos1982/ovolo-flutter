import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/voice_entry/parsing/expense_category_matcher.dart';
import 'package:ovolo/features/voice_entry/parsing/greek_amount_parser.dart';
import 'package:ovolo/features/voice_entry/parsing/merchant_description_parser.dart';
import 'package:ovolo/features/voice_entry/parsing/parsed_field.dart';
import 'package:ovolo/features/voice_entry/parsing/voice_expense_draft_mapper.dart';
import 'package:ovolo/features/voice_entry/parsing/voice_expense_parser.dart';

/// Regression tests for phrases whose amount was accepted although it was only
/// part of the total, and for stores and purchases that were not recognized.
void main() {
  int? draftAmount(String source) => toVoiceExpenseDraft(
    parseVoiceExpense(source, referenceDate: DateTime(2027, 1, 2)),
  ).amountCents;

  T? found<T>(ParsedField<T> field) =>
      field is FoundField<T> ? field.candidate.value : null;

  void expectClear(Map<String, int> cases) {
    for (final MapEntry(key: source, value: cents) in cases.entries) {
      expect(found(parseGreekAmount(source)), cents, reason: source);
      expect(draftAmount(source), cents, reason: source);
    }
  }

  void expectReview(Map<String, List<int>> cases) {
    for (final MapEntry(key: source, value: cents) in cases.entries) {
      final field = parseGreekAmount(source);
      expect(field, isA<AmbiguousField<int>>(), reason: source);
      expect(
        [for (final c in (field as AmbiguousField<int>).candidates) c.value],
        cents,
        reason: source,
      );
      expect(draftAmount(source), isNull, reason: source);
    }
  }

  void expectInvalid(Map<String, String> cases) {
    for (final MapEntry(key: source, value: text) in cases.entries) {
      final field = parseGreekAmount(source);
      expect(field, isA<InvalidField<int>>(), reason: source);
      final invalid = field as InvalidField<int>;
      expect(invalid.invalidSpans.single.text, text, reason: source);
      expect(invalid.candidates, isEmpty, reason: source);
      expect(draftAmount(source), isNull, reason: source);
    }
  }

  group('spoken decimal separators', () {
    test('never leave only the part after the separator', () {
      expectInvalid({
        'Πλήρωσα 12 κόμμα 50 ευρώ': '12 κόμμα 50 ευρώ',
        'Έδωσα τρία κόμμα ογδόντα ευρώ στον φούρνο': 'τρία κόμμα ογδόντα ευρώ',
        'Το γάλα έκανε 1 κόμμα 35 €': '1 κόμμα 35 €',
        'Πλήρωσα επτά κόμμα πέντε ευρώ': 'επτά κόμμα πέντε ευρώ',
        'Πλήρωσα 7 κόμμα μηδέν πέντε ευρώ': '7 κόμμα μηδέν πέντε ευρώ',
        'Πλήρωσα 12 κόμα 50 ευρώ': '12 κόμα 50 ευρώ',
        'Πλήρωσα 12 τελεία 50 ευρώ': '12 τελεία 50 ευρώ',
        'Πλήρωσα 64 κόμμα 90 λεπτά': '64 κόμμα 90 λεπτά',
      });
    });

    test('never leave only the part before the separator', () {
      expectInvalid({
        'Πλήρωσα 12 ευρώ κόμμα 50': '12 ευρώ κόμμα 50',
        'Πλήρωσα €12 κόμμα 50': '€12 κόμμα 50',
      });
    });

    test('do not affect written decimals or other meanings of the words', () {
      expectClear({
        'Πλήρωσα 12,50 ευρώ': 1250,
        'Πλήρωσα 12.50 ευρώ': 1250,
        'Έδωσα 20 ευρώ στο κόμμα': 2000,
        'Έδωσα στο κόμμα 20 ευρώ': 2000,
        'Η πίτσα ήταν τέλεια, 9 ευρώ': 900,
      });
    });
  });

  group('unit prices', () {
    test('ask when an item follows με and the amount', () {
      expectReview({
        'Πήρα τέσσερις καφέδες με 2 ευρώ τον καφέ': [200],
        'Αγόρασα εισιτήρια με 8 ευρώ το εισιτήριο': [800],
        'Πήρα μπύρες με τρία ευρώ και πενήντα λεπτά τη μπύρα': [350],
        'Αγόρασα τετράδια με μόνο 1 ευρώ το τετράδιο': [100],
      });
    });

    test('ask when several items are counted earlier', () {
      expectReview({
        'Πήρα τέσσερις καφέδες, 2 ευρώ ο καφές': [200],
        'Παραγγείλαμε 3 πίτσες και πλήρωσα 9 ευρώ την πίτσα': [900],
        'Έξι μπουκάλια κρασί 7,20 ευρώ η φιάλη': [720],
      });
    });

    test('ask when the plural of the item is mentioned', () {
      expectReview({
        'Πήρα καφέδες, 2 ευρώ τον καφέ': [200],
        'Πήρα πίτσες, 9 ευρώ η πίτσα': [900],
        'Πήρα χυμούς, 2 ευρώ ο χυμός': [200],
        'Αγόρασα βιβλία, 12 ευρώ το βιβλίο': [1200],
        'Φάγαμε γλυκίσματα, 4 ευρώ το γλύκισμα': [400],
        '3 ευρώ το σουβλάκι, πήρα σουβλάκια για όλους': [300],
      });
    });

    test('ask about each, containers and periods', () {
      expectReview({
        'Πήρα τέσσερις καφέδες, 2 ευρώ έκαστος': [200],
        'Δύο μπλούζες 15 ευρώ εκάστη': [1500],
        'Πήραμε παγωτά, 2 ευρώ καθένας': [200],
        'Το ταξί ήταν 4 ευρώ για τον καθένα': [400],
        'Έδωσα 5 ευρώ σε κάθε παιδί': [500],
        'Η είσοδος ήταν 6 ευρώ κατ\' άτομο': [600],
        'Αγόρασα τσιγάρα 5 ευρώ το πακέτο': [500],
        'Το πάρκινγκ κοστίζει 30 ευρώ την εβδομάδα': [3000],
      });
    });

    test('ask about multiplied prices and other ways to say each', () {
      expectReview({
        'Πήρα 4 καφέδες επί 2 ευρώ': [200],
        '4 καφέδες x 2 ευρώ': [200],
        'Πήρα τρία κουλούρια των 80 λεπτών': [80],
        'Τέσσερις καφέδες στα 2 ευρώ': [200],
        'Κάθε καφές κάνει 2 ευρώ': [200],
        'Φάγαμε, 10 ευρώ ο καθείς': [1000],
        'Αγόρασα φέτα 2 ευρώ τα 100 γραμμάρια': [200],
        'Αγόρασα κάλτσες 5 ευρώ τα τρία ζευγάρια': [500],
      });
    });

    test('ask when the items are counted after the price', () {
      expectReview({
        '2 ευρώ η μπύρα, ήπιαμε τρεις': [200],
        'Είναι 2 ευρώ ο καφές και πήραμε 4': [200],
      });
    });

    test('ask when από introduces the price', () {
      expectReview({
        'Έδωσα δέκα από τα 50 ευρώ': [5000],
        'Πήρα τέσσερις καφέδες από 2 ευρώ': [200],
        'Αγόρασα τρία μολύβια από ένα ευρώ': [100],
        'Πλήρωσα πάνω από 30 ευρώ': [3000],
      });
    });

    test('keep the total and the unit price as separate candidates', () {
      expectReview({
        'Πήρα τέσσερις καφέδες με 2 ευρώ τον καφέ, σύνολο 8 ευρώ': [200, 800],
        'Πέντε εισιτήρια από 4 ευρώ, συνολικά 20 ευρώ': [400, 2000],
      });
    });

    test('do not block complete payments', () {
      expectClear({
        // One item, without a count or με.
        'Πλήρωσα 5 ευρώ το ταξί': 500,
        'Πήρα καφέ, 3 ευρώ ο καφές': 300,
        'Χθες έδωσα 12 ευρώ το φαγητό': 1200,
        // The place where the item is sold is not its plural.
        'Στην καφετέρια πλήρωσα 3 ευρώ τον καφέ': 300,
        'Στην πιτσαρία έδωσα 8 ευρώ την πίτσα': 800,
        'Πλήρωσα 5 ευρώ το ταξί στις 8': 500,
        'Πλήρωσα 5 ευρώ το ταξί και 3 ώρες μετά γύρισα': 500,
        'Όπως κάθε πρωί πλήρωσα 2 ευρώ για καφέ': 200,
        'Έδωσα 8 ευρώ και για τα δύο': 800,
        'Μου κόστισε 20 ευρώ στα Starbucks': 2000,
        // The number is a date, a time or a duration.
        'Στις 15 Μαρτίου πλήρωσα 5 ευρώ το ταξί': 500,
        '3 Μαΐου έδωσα 5 ευρώ το ταξί': 500,
        'Στις 8 πλήρωσα 5 ευρώ το ταξί': 500,
        'Περίμενα 2 ώρες και πλήρωσα 5 ευρώ το ταξί': 500,
        'Ήρθαν τρεις φίλοι. Πλήρωσα 5 ευρώ το ταξί': 500,
        // A time or the whole purchase follows, not an item.
        'Πήρα δύο καφέδες με 5 ευρώ το πρωί': 500,
        'Αγόρασα ακουστικά με 50 ευρώ το Σάββατο': 5000,
        'Αγόρασα ακουστικά με 50 ευρώ τον Ιανουάριο': 5000,
        'Πήρα τέσσερις καφέδες, 8 ευρώ το σύνολο': 800,
        'Φάγαμε τρεις πίτσες, 27 ευρώ ο λογαριασμός': 2700,
        // Totals for a quantity.
        'Πήρα δύο καφέδες για 5 ευρώ': 500,
        'Αγόρασα τρία βιβλία με 30 ευρώ': 3000,
        'Αγόρασα ακουστικά με 50 ευρώ στο Public': 5000,
        // από and για introduce a store or a purpose, not a price.
        'Πήρα καφέ από Starbucks 3 ευρώ': 300,
        'Έδωσα 3 ευρώ για τον καφέ': 300,
        'Έδωσα 20 ευρώ στον Γιώργο': 2000,
      });
    });
  });

  group('partial amounts', () {
    test('are not accepted when they are repeated or reduced', () {
      expectInvalid({
        'Πλήρωσα δύο φορές πέντε ευρώ': 'δύο φορές πέντε ευρώ',
        'Πλήρωσα 5 παρά 20 ευρώ': '5 παρά 20 ευρώ',
      });
      expectReview({
        'Πλήρωσα 5 ευρώ δύο φορές': [500],
      });
    });

    test('are not accepted when the total is said to be higher', () {
      expectReview({
        'Πλήρωσα 5 ευρώ και κάτι': [500],
        'Έδωσα είκοσι ευρώ και ψιλά': [2000],
      });
    });

    test('repeated visits do not hide a clear payment', () {
      expectClear({
        'Πήγα δύο φορές και πλήρωσα 5 ευρώ': 500,
        'Πλήρωσα 5 ευρώ και πήρα απόδειξη': 500,
      });
    });
  });

  group('Βασιλόπουλος without ΑΒ', () {
    test('is a supermarket when introduced like a place', () {
      for (final (source, name) in [
        ('Έκανα ψώνια στον Βασιλόπουλο', 'Βασιλόπουλο'),
        ('Πήρα γάλα από τον Βασιλόπουλο', 'Βασιλόπουλο'),
        ('Βασιλόπουλος, 34 ευρώ', 'Βασιλόπουλος'),
        ('Στο σούπερ μάρκετ Βασιλόπουλος', 'Βασιλόπουλος'),
      ]) {
        expect(found(parseMerchant(source)), name, reason: source);
        expect(
          found(parseExpenseCategory(source)),
          'supermarket',
          reason: source,
        );
      }
      expect(
        found(parseMerchant('ΑΒ Βασιλόπουλος, στον Βασιλόπουλο')),
        'ΑΒ Βασιλόπουλος',
      );
    });

    test('is not a store after a title or a first name', () {
      for (final source in [
        'Έδωσα 20 ευρώ στον κύριο Βασιλόπουλο',
        'Έδωσα 20 ευρώ στον Γιώργο Βασιλόπουλο',
        'Ο Νίκος Βασιλόπουλος πλήρωσε 20 ευρώ',
        'Πήγα στη Βασιλοπούλου',
      ]) {
        expect(
          parseMerchant(source),
          isA<MissingField<String>>(),
          reason: source,
        );
        expect(
          parseExpenseCategory(source),
          isA<MissingField<String>>(),
          reason: source,
        );
      }
    });
  });

  test('accepts the phonetic spelling of Κωτσόβολος', () {
    expect(found(parseMerchant('Πήγα στον κοτσόβολο')), 'κοτσόβολο');
    expect(found(parseMerchant('Ο Κοτσόβολος είχε εκπτώσεις')), 'Κοτσόβολος');
    // Both spellings are the same store.
    expect(found(parseMerchant('Κωτσόβολος και Κοτσόβολο')), 'Κωτσόβολος');
    expect(parseMerchant('Αγόρασα κότσο'), isA<MissingField<String>>());
  });

  group('έβαλα and έκανα', () {
    test('introduce fuel and shopping', () {
      for (final (source, description) in [
        ('Έβαλα βενζίνη σαράντα ευρώ στην ΕΚΟ', 'βενζίνη'),
        ('Χθες έβαλα πετρέλαιο 60 ευρώ', 'πετρέλαιο'),
        ('Έκανα ψώνια στο Lidl', 'ψώνια'),
      ]) {
        expect(
          found(parseExpenseDescription(source)),
          description,
          reason: source,
        );
      }
    });

    test('do not turn other actions into purchases', () {
      for (final source in [
        'Έκανα λάθος και πλήρωσα 5 ευρώ',
        'Έβαλα 40 ευρώ',
        'Έβαλα το παλτό μου',
      ]) {
        expect(
          parseExpenseDescription(source),
          isA<MissingField<String>>(),
          reason: source,
        );
      }
      expect(
        found(
          parseExpenseDescription('Έκανα βόλτα και πλήρωσα 3 ευρώ για καφέ'),
        ),
        'καφέ',
      );
    });
  });
}
