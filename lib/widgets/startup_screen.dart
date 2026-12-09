import 'package:flutter/material.dart';

const arkMarkAsset = 'assets/branding/ark_mark.png';

enum ArkStartupStage { conversations, library, model }

class ArkStartupScreen extends StatelessWidget {
  const ArkStartupScreen({super.key, required this.stage});

  final ArkStartupStage stage;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        const artwork = SizedBox.expand(child: _StartupArtwork());
        if (width > height && width >= 480) {
          return Row(
            children: [
              const Expanded(child: artwork),
              Expanded(child: _buildPanel(context, height)),
            ],
          );
        }

        final artworkHeight = (height * .4).clamp(104.0, 360.0);
        return SingleChildScrollView(
          child: Column(
            children: [
              SizedBox(height: artworkHeight, child: artwork),
              _buildPanel(context, (height - artworkHeight).clamp(0, height)),
            ],
          ),
        );
      },
    ),
  );

  Widget _buildPanel(BuildContext context, double minHeight) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = switch (stage) {
      ArkStartupStage.conversations => 'Restoring conversations…',
      ArkStartupStage.library => 'Opening the offline library…',
      ArkStartupStage.model => 'Preparing the offline model…',
    };

    return ColoredBox(
      color: colors.surface,
      child: SingleChildScrollView(
        primary: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 20,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      arkMarkAsset,
                      width: 72,
                      height: 72,
                      color: colors.primary,
                      colorBlendMode: BlendMode.srcIn,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      header: true,
                      child: Text(
                        'ARK',
                        style: theme.textTheme.displaySmall?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      'Archived Resources & Knowledge',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Semantics(
                      liveRegion: true,
                      child: Text(status, textAlign: TextAlign.center),
                    ),
                    const SizedBox(height: 10),
                    ExcludeSemantics(
                      child: Row(
                        spacing: 6,
                        children: [
                          for (final step in ArkStartupStage.values)
                            Expanded(
                              child: LinearProgressIndicator(
                                value: step == stage
                                    ? null
                                    : (step.index < stage.index ? 1 : 0),
                                minHeight: 6,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StartupArtwork extends StatelessWidget {
  const _StartupArtwork();

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/images/ark_splash_background.png',
    fit: BoxFit.cover,
    excludeFromSemantics: true,
  );
}
