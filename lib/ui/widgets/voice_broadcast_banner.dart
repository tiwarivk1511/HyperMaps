import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/navigation_provider.dart';
import '../../services/audio_guidance_service.dart';
import '../theme/app_theme.dart';

class VoiceBroadcastBanner extends StatelessWidget {
  const VoiceBroadcastBanner({super.key});

  Color _colorForSeverity(VoiceAlertSeverity severity) {
    switch (severity) {
      case VoiceAlertSeverity.info:
        return AppTheme.cyberBlue;
      case VoiceAlertSeverity.greenWave:
        return AppTheme.neonGreen;
      case VoiceAlertSeverity.warning:
        return AppTheme.neonAmber;
      case VoiceAlertSeverity.critical:
        return AppTheme.signalRed;
    }
  }

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final announcement = navProvider.audioService.latestAnnouncement;

    if (announcement == null) return const SizedBox.shrink();

    final color = _colorForSeverity(announcement.severity);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      child: Container(
        key: ValueKey('${announcement.timestamp.millisecondsSinceEpoch}_${announcement.text}'),
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: AppTheme.glassCardDecoration(
          glowColor: color,
          showGlow: true,
          borderRadius: 24,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.record_voice_over_rounded, color: color, size: 17),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                announcement.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              onTap: navProvider.audioService.clearAnnouncement,
              child: Icon(
                Icons.close_rounded,
                color: Colors.white.withValues(alpha: 0.6),
                size: 16,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
