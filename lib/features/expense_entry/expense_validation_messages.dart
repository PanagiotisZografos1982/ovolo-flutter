import '../../../core/models/expense_draft.dart';

/// Greek message shown to the user for a failed [ExpenseValidationIssue].
String expenseValidationMessage(ExpenseValidationIssue issue) =>
    switch (issue) {
      ExpenseValidationIssue.missingAmount =>
        'Συμπληρώστε έγκυρο ποσό πάνω από 0, π.χ. 5,70.',
      ExpenseValidationIssue.invalidAmount =>
        'Το ποσό πρέπει να είναι μεγαλύτερο από 0.',
      ExpenseValidationIssue.missingMerchant ||
      ExpenseValidationIssue.invalidMerchant => 'Συμπληρώστε κατάστημα.',
      ExpenseValidationIssue.missingCategory ||
      ExpenseValidationIssue.invalidCategory => 'Επιλέξτε κατηγορία.',
      ExpenseValidationIssue.missingDate => 'Επιλέξτε ημερομηνία.',
      ExpenseValidationIssue.incompleteCoordinates ||
      ExpenseValidationIssue.invalidLatitude ||
      ExpenseValidationIssue.invalidLongitude =>
        'Η τοποθεσία δεν είναι έγκυρη.',
    };
