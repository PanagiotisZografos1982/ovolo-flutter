import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/app/app_dependencies.dart';
import 'domain/habits_period.dart';
import 'domain/habits_policy.dart';
import 'habits_controller.dart';
import 'habits_screen.dart';

/// Embeddable body-level page wrapper owning one [HabitsController] per page
/// session.
///
/// Designed for direct integration inside `AppShell`'s destination body (no
/// nested `Scaffold`, `AppBar`, or navigation bar). Any standalone route or
/// preview host that needs a `Scaffold` should wrap [HabitsPage] externally.
///
/// Ownership contract:
/// - Creates one [HabitsController] once in [initState] via [createController].
/// - Triggers one explicit [HabitsController.load] in [initState] (never on
///   subsequent rebuilds; supply a new [Key] to start a fresh session).
/// - Disposes only its owned [HabitsController] in [dispose].
/// - Never closes caller-owned [AppDependencies], repositories, or databases.
class HabitsPage extends StatefulWidget {
  /// Creates an embeddable Habits page using an injected controller factory.
  const HabitsPage({super.key, required this.createController});

  /// Convenience constructor wiring to caller-owned [AppDependencies] without
  /// taking ownership of the database connection.
  HabitsPage.fromDependencies({
    super.key,
    required AppDependencies dependencies,
    HabitsReferenceDateClock? now,
    HabitsPeriodKind initialPeriodKind = HabitsPeriodKind.currentMonth,
    HabitsPolicy? policy,
  }) : createController = (() => HabitsController.fromDependencies(
         dependencies,
         now: now,
         initialPeriodKind: initialPeriodKind,
         policy: policy,
       ));

  /// Factory invoked once per page session to create the owned controller.
  final HabitsController Function() createController;

  @override
  State<HabitsPage> createState() => _HabitsPageState();
}

class _HabitsPageState extends State<HabitsPage> {
  late final HabitsController _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.createController();
    unawaited(_controller.load());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HabitsScreen(controller: _controller);
}
