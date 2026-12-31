import 'package:material_ui/material_ui.dart';

import '../../../core/models/expense_category.dart';
import '../../../core/models/place_rule.dart';
import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../../dashboard/dashboard_data.dart' show categoryLabel;
import '../../location/services/location_service.dart';

/// The validated values of a [PlaceRuleForm]. Nothing has been saved yet.
final class PlaceRuleFormInput {
  const PlaceRuleFormInput({
    required this.placeLabel,
    required this.radiusMeters,
    required this.categoryId,
    required this.isEnabled,
    required this.selectedFix,
  });

  final String placeLabel;
  final double radiusMeters;

  /// Null means no association, which differs from the uncategorized category.
  final String? categoryId;
  final bool isEnabled;

  /// The exact selected measurement, or null to keep the saved coordinates.
  final LocationFix? selectedFix;

  /// Whether the rule must be placed at [selectedFix].
  bool get useNewLocation => selectedFix != null;
}

/// Collects the details of a new place rule, or of an existing one.
///
/// [initialRule] is read once, when the form is first built. Give the form a
/// new key to start another session, such as for a different rule. Later
/// rebuilds never replace what the user has entered.
///
/// The parent scrolls the form, acquires and selects the location, and saves
/// the submitted input. A measurement can expire without a rebuild, so the
/// parent must check it again in [onSubmit].
///
/// A newly mounted session starts pristine (`false`) and does not invoke
/// [onDirtyChanged] until the metadata dirty state actually changes.
/// Whitespace-only textual changes are conservatively treated as local edits.
class PlaceRuleForm extends StatefulWidget {
  const PlaceRuleForm({
    super.key,
    this.initialRule,
    required this.locationSelection,
    this.usableSelectedFix,
    this.isRelocating = false,
    this.onRelocationChanged,
    this.canSubmit = true,
    this.isSubmitting = false,
    this.isReadOnly = false,
    this.submissionError,
    this.onDirtyChanged,
    this.onSubmit,
  });

  /// The rule to edit, or null to create one.
  final PlaceRule? initialRule;

  /// Displayed only when a new location is needed.
  final Widget locationSelection;

  /// The selected measurement, only while the parent considers it usable.
  final LocationFix? usableSelectedFix;

  /// Whether an existing rule gets a new location. Ignored during creation.
  final bool isRelocating;
  final ValueChanged<bool>? onRelocationChanged;
  final bool canSubmit;
  final bool isSubmitting;

  /// Locks metadata, relocation, and submission controls for inspection without
  /// displaying an active saving state (for example, after a terminal outcome).
  final bool isReadOnly;
  final String? submissionError;

  /// Called only when metadata dirty state transitions between pristine and
  /// locally edited. Not invoked during initialization or build.
  final ValueChanged<bool>? onDirtyChanged;

  /// Receives the validated input. The form does not assume that it was saved.
  final ValueChanged<PlaceRuleFormInput>? onSubmit;

  @override
  State<PlaceRuleForm> createState() => _PlaceRuleFormState();
}

class _PlaceRuleFormState extends State<PlaceRuleForm> {
  final _formKey = GlobalKey<FormState>();
  final _labelFocus = FocusNode();
  final _radiusFocus = FocusNode();

  late final PlaceRule? _initialRule;
  late final String _initialLabelText;
  late final String _initialRadiusText;
  late final String? _initialCategoryId;
  late final bool _initialIsEnabled;
  late final TextEditingController _label;
  late final TextEditingController _radius;
  late String? _categoryId;
  late bool _isEnabled;
  bool _reportedDirty = false;
  var _autovalidateMode = AutovalidateMode.disabled;

  bool get _needsNewLocation => _initialRule == null || widget.isRelocating;

  bool get _isAvailable =>
      widget.canSubmit && widget.onSubmit != null && !widget.isReadOnly;

  bool get _isLocationMissing =>
      _needsNewLocation && widget.usableSelectedFix == null;

  /// Compares current metadata verbatim against the session's initial baseline.
  ///
  /// Whitespace-only textual changes and unfinished invalid text count as local
  /// edits; focus and cursor movement alone do not change the text.
  bool get _isDirty =>
      _label.text != _initialLabelText ||
      _radius.text != _initialRadiusText ||
      _categoryId != _initialCategoryId ||
      _isEnabled != _initialIsEnabled;

  @override
  void initState() {
    super.initState();
    final rule = widget.initialRule;
    _initialRule = rule;
    _initialLabelText = rule?.placeLabel ?? '';
    _initialRadiusText = _formatRadius(rule?.radiusMeters ?? 100);
    _initialCategoryId = rule?.categoryId;
    _initialIsEnabled = rule?.isEnabled ?? true;
    _label = TextEditingController(text: _initialLabelText)
      ..addListener(_notifyDirtyIfChanged);
    _radius = TextEditingController(text: _initialRadiusText)
      ..addListener(_notifyDirtyIfChanged);
    _categoryId = _initialCategoryId;
    _isEnabled = _initialIsEnabled;
  }

  @override
  void dispose() {
    _label
      ..removeListener(_notifyDirtyIfChanged)
      ..dispose();
    _radius
      ..removeListener(_notifyDirtyIfChanged)
      ..dispose();
    _labelFocus.dispose();
    _radiusFocus.dispose();
    super.dispose();
  }

  void _notifyDirtyIfChanged() {
    if (!mounted) return;
    final dirty = _isDirty;
    if (dirty == _reportedDirty) return;
    _reportedDirty = dirty;
    widget.onDirtyChanged?.call(dirty);
  }

  String? _validateLabel(String? text) => text == null || text.trim().isEmpty
      ? 'Συμπλήρωσε ένα όνομα για την τοποθεσία.'
      : null;

  String? _validateRadius(String? text) => _readRadius(text ?? '').error;

  ({double? meters, String? error}) _readRadius(String text) {
    // An unchanged radius is valid, even if it is not displayed as a decimal.
    final saved = _initialRule?.radiusMeters;
    if (saved != null && text == _initialRadiusText) {
      return (meters: saved, error: null);
    }
    return _parseRadius(text);
  }

  void _submit() {
    final onSubmit = widget.onSubmit;
    if (!_isAvailable ||
        onSubmit == null ||
        widget.isSubmitting ||
        widget.isReadOnly ||
        _isLocationMissing) {
      return;
    }

    setState(() => _autovalidateMode = AutovalidateMode.onUserInteraction);
    final isValid = _formKey.currentState!.validate();
    final radiusMeters = _readRadius(_radius.text).meters;

    if (!isValid || radiusMeters == null) {
      _reveal(_validateLabel(_label.text) != null ? _labelFocus : _radiusFocus);
      return;
    }

    onSubmit(
      PlaceRuleFormInput(
        placeLabel: _label.text == _initialRule?.placeLabel
            ? _label.text
            : _label.text.trim(),
        radiusMeters: radiusMeters,
        categoryId: _categoryId,
        isEnabled: _isEnabled,
        selectedFix: _needsNewLocation ? widget.usableSelectedFix : null,
      ),
    );
  }

  /// Brings an invalid field into view, even if it already has the focus.
  void _reveal(FocusNode field) {
    field.requestFocus();
    Scrollable.ensureVisible(field.context!, alignment: 0.5);
  }

  @override
  Widget build(BuildContext context) {
    assert(
      widget.initialRule?.id == _initialRule?.id,
      'Give PlaceRuleForm a new key to start another session.',
    );
    final isEditable = !widget.isSubmitting && !widget.isReadOnly;
    final submissionError = widget.submissionError?.trim() ?? '';
    final hint = widget.isSubmitting
        ? 'Γίνεται αποθήκευση…'
        : widget.isReadOnly
        ? null
        : !_isAvailable
        ? 'Η αποθήκευση δεν είναι διαθέσιμη αυτή τη στιγμή.'
        : _isLocationMissing
        ? 'Για να αποθηκεύσεις, επίλεξε πρώτα μια κατάλληλη τοποθεσία.'
        : null;

    return Form(
      key: _formKey,
      autovalidateMode: _autovalidateMode,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TextInput(
            label: 'Όνομα τοποθεσίας',
            controller: _label,
            focusNode: _labelFocus,
            isEnabled: isEditable,
            textInputAction: TextInputAction.next,
            validator: _validateLabel,
          ),
          const SizedBox(height: 16),
          _TextInput(
            label: 'Ακτίνα περιοχής (μέτρα)',
            description:
                'Πόσο μακριά σε μέτρα φτάνει η περιοχή. Γράψε θετικό αριθμό '
                'χωρίς διαχωριστικά χιλιάδων, π.χ. 100, 100,5 ή 1000 '
                '(όχι 1.000).',
            controller: _radius,
            focusNode: _radiusFocus,
            isEnabled: isEditable,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            validator: _validateRadius,
          ),
          const SizedBox(height: 24),
          const _SectionTitle('Κατηγορία εξόδων'),
          const SizedBox(height: 8),
          _Panel(
            child: RadioGroup<String?>(
              groupValue: _categoryId,
              onChanged: (id) {
                if (!isEditable) return;
                setState(() => _categoryId = id);
                _notifyDirtyIfChanged();
              },
              child: Column(
                children: [
                  _Option<String?>(
                    value: null,
                    title: 'Χωρίς συσχέτιση κατηγορίας',
                    subtitle:
                        'Η τοποθεσία δεν συνδέεται με καμία κατηγορία εξόδων.',
                    isEnabled: isEditable,
                  ),
                  for (final category in ExpenseCategoryCatalog.all)
                    _Option<String?>(
                      value: category.id,
                      title: categoryLabel(category.id),
                      isEnabled: isEditable,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          _Panel(
            child: SwitchListTile(
              value: _isEnabled,
              onChanged: isEditable
                  ? (value) {
                      setState(() => _isEnabled = value);
                      _notifyDirtyIfChanged();
                    }
                  : null,
              title: const Text('Ενεργός κανόνας', style: OvoloTypography.body),
              subtitle: Text(
                'Αποθηκεύεται ως προτίμηση. Δεν δίνει άδεια τοποθεσίας και '
                'δεν σημαίνει ότι η περιοχή παρακολουθείται.',
                style: _secondaryStyle,
              ),
            ),
          ),
          const SizedBox(height: 24),
          if (_initialRule != null) ...[
            const _SectionTitle('Γεωγραφική θέση'),
            const SizedBox(height: 8),
            _Panel(
              child: RadioGroup<bool>(
                groupValue: widget.isRelocating,
                onChanged: (value) {
                  if (!isEditable || value == null) return;
                  widget.onRelocationChanged?.call(value);
                },
                child: Column(
                  children: [
                    for (final (value, title, subtitle) in const [
                      (
                        false,
                        'Διατήρηση υπάρχουσας θέσης',
                        'Δεν χρειάζεται νέα μέτρηση GPS.',
                      ),
                      (
                        true,
                        'Αλλαγή γεωγραφικής θέσης',
                        'Χρειάζεται νέα μέτρηση GPS.',
                      ),
                    ])
                      _Option<bool>(
                        value: value,
                        title: title,
                        subtitle: subtitle,
                        isEnabled:
                            isEditable && widget.onRelocationChanged != null,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
          if (_needsNewLocation) ...[
            // The selection must not change while it is being submitted.
            ExcludeFocus(
              excluding: !isEditable,
              child: IgnorePointer(
                ignoring: !isEditable,
                child: widget.locationSelection,
              ),
            ),
            const SizedBox(height: 24),
          ],
          if (submissionError.isNotEmpty) ...[
            _SubmissionError(submissionError),
            const SizedBox(height: 16),
          ],
          if (hint != null) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                hint,
                style: OvoloTypography.body.copyWith(
                  color: OvoloColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          // The shared OvoloButton has a fixed height, which clips large text.
          TextButton(
            onPressed: hint == null && !widget.isReadOnly ? _submit : null,
            style: TextButton.styleFrom(
              textStyle: OvoloTypography.body,
              foregroundColor: OvoloColors.onPrimary,
              backgroundColor: OvoloColors.primary,
              disabledForegroundColor: OvoloColors.disabledText,
              disabledBackgroundColor: OvoloColors.disabledBackground,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              minimumSize: const Size.fromHeight(48),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
            child: const Text('Αποθήκευση', textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}

final _secondaryStyle = OvoloTypography.caption.copyWith(
  color: OvoloColors.textSecondary,
);

/// Shows the exact stored value, which can use scientific notation.
String _formatRadius(double meters) =>
    meters.toString().replaceFirst(RegExp(r'\.0$'), '').replaceFirst('.', ',');

final _decimal = RegExp(r'^\d+([.,]\d+)?$');

/// Matches text such as 1.000, which can mean either one or one thousand.
final _ambiguousThousands = RegExp(r'^[1-9]\d{0,2}[.,]\d{3}$');

({double? meters, String? error}) _parseRadius(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    return (meters: null, error: 'Συμπλήρωσε την ακτίνα σε μέτρα.');
  }
  if (_ambiguousThousands.hasMatch(trimmed)) {
    return (
      meters: null,
      error:
          'Η τιμή αυτή είναι αμφίσημη: μπορεί να δηλώνει χιλιάδες ή δεκαδικά. '
          'Γράψε π.χ. 1000 για χίλια μέτρα ή 100,5 για εκατό και μισό μέτρο, '
          'χωρίς διαχωριστικά χιλιάδων.',
    );
  }
  final meters = _decimal.hasMatch(trimmed)
      ? double.parse(trimmed.replaceFirst(',', '.'))
      : null;
  if (meters == null || !meters.isFinite || meters <= 0) {
    return (
      meters: null,
      error:
          'Γράψε θετικό αριθμό σε μέτρα χωρίς διαχωριστικά χιλιάδων '
          '(με κόμμα ή τελεία για δεκαδικά), π.χ. 100, 100,5 ή 1000.',
    );
  }
  return (meters: meters, error: null);
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text, style: OvoloTypography.heading),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: OvoloColors.surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: OvoloColors.border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );
}

class _Option<T> extends StatelessWidget {
  const _Option({
    required this.value,
    required this.title,
    required this.isEnabled,
    this.subtitle,
  });

  final T value;
  final String title;
  final String? subtitle;
  final bool isEnabled;

  @override
  Widget build(BuildContext context) => RadioListTile<T>(
    value: value,
    enabled: isEnabled,
    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
    title: Text(title, style: OvoloTypography.body),
    subtitle: subtitle == null ? null : Text(subtitle!, style: _secondaryStyle),
  );
}

class _TextInput extends StatelessWidget {
  const _TextInput({
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.isEnabled,
    required this.textInputAction,
    required this.validator,
    this.description,
    this.keyboardType,
  });

  final String label;
  final String? description;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isEnabled;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final FormFieldValidator<String> validator;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: color),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The field itself carries the label for assistive technology.
        ExcludeSemantics(child: Text(label, style: OvoloTypography.caption)),
        if (description != null) Text(description!, style: _secondaryStyle),
        const SizedBox(height: 4),
        Semantics(
          label: label,
          child: TextFormField(
            controller: controller,
            focusNode: focusNode,
            enabled: isEnabled,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            style: OvoloTypography.body,
            decoration: InputDecoration(
              filled: true,
              fillColor: isEnabled
                  ? OvoloColors.surface
                  : OvoloColors.disabledBackground,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              border: border(OvoloColors.border),
              enabledBorder: border(OvoloColors.border),
              disabledBorder: border(OvoloColors.border),
              focusedBorder: border(OvoloColors.primary),
              errorStyle: OvoloTypography.caption.copyWith(
                color: OvoloColors.dangerText,
              ),
              // Enough for the longest message on a narrow screen at 3x.
              errorMaxLines: 20,
            ),
            validator: validator,
          ),
        ),
      ],
    );
  }
}

class _SubmissionError extends StatelessWidget {
  const _SubmissionError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: OvoloColors.dangerBackground,
        border: Border.all(color: OvoloColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline,
            size: 24,
            color: OvoloColors.dangerText,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: OvoloTypography.body.copyWith(
                color: OvoloColors.dangerText,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
