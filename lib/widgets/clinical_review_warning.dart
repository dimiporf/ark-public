import 'package:flutter/material.dart';

/// Persistent notice shown with unreviewed First Aid demo information.
class ClinicalReviewWarning extends StatelessWidget {
  const ClinicalReviewWarning({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.tertiary.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.medical_information_outlined,
            color: colors.onTertiaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'DEMO · NOT CLINICALLY REVIEWED',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onTertiaryContainer,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'This general educational information may be incomplete or incorrect. It is not a diagnosis or a substitute for professional care. In an emergency, contact local emergency services and follow a qualified healthcare professional’s instructions. Do not delay care to use ARK.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onTertiaryContainer,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
