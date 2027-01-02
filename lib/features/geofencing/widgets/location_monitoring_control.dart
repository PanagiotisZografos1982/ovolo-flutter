import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../../../core/widgets/ovolo_button.dart';
import '../location_monitoring_controller.dart';

class LocationMonitoringControl extends StatelessWidget {
  const LocationMonitoringControl({super.key, required this.controller});

  final LocationMonitoringController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final status = controller.greekStatus;
        final evidenceStatus = controller.greekEvidenceStatus;
        return Semantics(
          container: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  status,
                  style: OvoloTypography.body,
                  textAlign: TextAlign.center,
                ),
              ),
              if (evidenceStatus != null) ...[
                const SizedBox(height: 4),
                Text(
                  evidenceStatus,
                  style: OvoloTypography.caption.copyWith(
                    color: OvoloColors.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 12),
              if (controller.canStart)
                OvoloButton(
                  label: 'Ενεργοποίηση παρακολούθησης',
                  type: OvoloButtonType.primary,
                  onPressed: controller.start,
                ),
              if (controller.canStop) ...[
                if (controller.canStart) const SizedBox(height: 8),
                OvoloButton(
                  label: 'Διακοπή παρακολούθησης',
                  type: OvoloButtonType.secondary,
                  onPressed: controller.stop,
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Η παρακολούθηση λειτουργεί μόνο όταν το Ovolo είναι ενεργό. '
                'Δεν συνεχίζει στο παρασκήνιο και δεν αποθηκεύει ιστορικό θέσης. '
                'Απαιτείται ακριβής άδεια τοποθεσίας.',
                style: OvoloTypography.caption.copyWith(
                  color: OvoloColors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        );
      },
    );
  }
}
