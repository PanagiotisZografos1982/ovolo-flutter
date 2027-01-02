import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/models/expense_draft.dart';
import '../expense_entry/expense_amount.dart';
import '../expense_entry/expense_validation_messages.dart';
import 'parsing/voice_expense_parser.dart';
import 'voice_entry_controller.dart';
import 'voice_entry_result.dart';
import 'voice_entry_screen.dart';
import 'widgets/voice_amount_review.dart';
import 'widgets/voice_transcript_dialog.dart';

/// Route content that turns speech into an expense draft for review.
///
/// It never stores an expense. [onConfirmed] runs after the user has confirmed
/// the amount and pressed the confirm button. Only one voice entry route should
/// be active per [controller].
///
/// Leaving the route discards a recording, its text and the loaded model.
/// Covering the route, or a short interruption such as the permission dialog,
/// keeps the attempt. Hiding the app ends the recording.
class VoiceEntryPage extends StatefulWidget {
  const VoiceEntryPage({
    super.key,
    required this.controller,
    required this.onConfirmed,
  });

  final VoiceEntryController controller;
  final ValueChanged<VoiceEntryResult> onConfirmed;

  @override
  State<VoiceEntryPage> createState() => _VoiceEntryPageState();
}

// The popped Future can outlive the widget. Its listener retains only this
// visit, and a later visit supersedes its authority to close the controller.
class _Visit {
  static final _latest = Expando<_Visit>();
  VoiceEntryController? _controller;

  void attach(VoiceEntryController controller) {
    detach();
    _controller = controller;
    _latest[controller] = this;
  }

  bool get current => _controller != null && _latest[_controller!] == this;

  void detach() {
    if (current) _latest[_controller!] = null;
    _controller = null;
  }

  void completed() {
    final controller = current ? _controller : null;
    detach();
    if (controller != null) unawaited(controller.close());
  }
}

class _VoiceEntryPageState extends State<VoiceEntryPage> {
  final _amount = TextEditingController();
  late final AppLifecycleListener _lifecycle;
  VoiceExpenseParseResult? _reviewed;
  ModalRoute<dynamic>? _route;
  _Visit? _visit;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => unawaited(widget.controller.onHidden()),
    );
    widget.controller.addListener(_onChanged);
    _reviewed = widget.controller.parsed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_visit != null && route == _route) return;
    _visit?.detach();
    _route = route;
    final visit = _Visit()..attach(widget.controller);
    _visit = visit;
    route?.popped.then((_) => visit.completed());
  }

  @override
  void didUpdateWidget(VoiceEntryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
      _visit?.attach(widget.controller);
      _onChanged();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.controller.removeListener(_onChanged);
    // Removing only this subtree from a live route is not a route exit.
    if (_route == null || _route!.isActive) _visit?.detach();
    _amount.dispose();
    super.dispose();
  }

  /// An amount belongs to one text only. Any new text needs a new confirmation.
  void _onChanged() {
    final parsed = widget.controller.parsed;
    if (identical(parsed, _reviewed)) return;
    _reviewed = parsed;
    _amount.clear();
  }

  bool get _canAct => mounted && _visit!.current && (_route?.isCurrent ?? true);

  void _microphone() {
    final controller = widget.controller;
    if (!_canAct || !controller.canUseMicrophone) return;
    if (controller.state == VoiceEntryState.listening) {
      controller.stop();
    } else {
      unawaited(controller.start());
    }
  }

  void _cancel() {
    if (_canAct) unawaited(widget.controller.cancel());
  }

  void _settings() {
    if (_canAct) unawaited(widget.controller.openSettings());
  }

  Future<void> _edit() async {
    final controller = widget.controller;
    if (!_canAct || !controller.canUseTranscriptActions) return;
    final text = await showDialog<String>(
      context: context,
      builder: (_) => VoiceTranscriptDialog(transcript: controller.transcript),
    );
    if (text != null && mounted) controller.editTranscript(text);
  }

  void _confirm() {
    final cents = parseExpenseAmount(_amount.text);
    if (!_canAct || cents == null) return;
    final result = widget.controller.confirm(cents);
    if (result != null) widget.onConfirmed(result);
  }

  static String _time(Duration value) =>
      '${value.inMinutes}:${'${value.inSeconds % 60}'.padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([controller, _amount]),
      builder: (context, _) {
        final listening = controller.state == VoiceEntryState.listening;
        final review = controller.canUseTranscriptActions;
        final amount = _amount.text;
        final validAmount = parseExpenseAmount(amount) != null;
        return VoiceEntryScreen(
          isListening: listening,
          transcript: controller.transcript,
          statusText: controller.statusText,
          errorMessage: controller.errorMessage,
          elapsedText: listening
              ? '${_time(controller.elapsed)} / ${_time(controller.limit)}'
              : null,
          amountReview: review
              ? VoiceAmountReview(
                  amountCents: controller.parsed!.amountCents,
                  controller: _amount,
                  errorText: amount.trim().isEmpty || validAmount
                      ? null
                      : expenseValidationMessage(
                          ExpenseValidationIssue.missingAmount,
                        ),
                )
              : null,
          onSettingsPressed: controller.needsSettings ? _settings : null,
          onMicrophonePressed: controller.canUseMicrophone ? _microphone : null,
          onCancelPressed: controller.canCancel ? _cancel : null,
          onEditPressed: review ? _edit : null,
          onConfirmPressed: review && validAmount ? _confirm : null,
        );
      },
    );
  }
}
