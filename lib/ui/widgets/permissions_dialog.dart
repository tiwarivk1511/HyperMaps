import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/navigation_provider.dart';
import '../../services/permissions_service.dart';
import '../theme/app_theme.dart';

class PermissionsDialog extends StatelessWidget {
  const PermissionsDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    if (!navProvider.showPermissionsDialog) {
      return const SizedBox.shrink();
    }

    final statuses = navProvider.permissionStatuses;
    final grantedCount = navProvider.grantedPermissionsCount;
    final totalCount = navProvider.totalPermissionsCount;
    final media = MediaQuery.sizeOf(context);

    return Positioned.fill(
      child: Material(
        color: Colors.black.withValues(alpha: 0.72),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 460,
                maxHeight: (media.height - 40).clamp(320.0, 620.0),
              ),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: AppTheme.glassCardDecoration(
                  glowColor: AppTheme.cyberBlue,
                  showGlow: true,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: AppTheme.cyberBlue.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppTheme.cyberBlue.withValues(alpha: 0.55),
                            ),
                          ),
                          child: const Icon(
                            Icons.verified_user_rounded,
                            color: AppTheme.cyberBlue,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                navProvider.tr("App Permissions Required"),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                "$grantedCount / $totalCount ${navProvider.tr("Allowed")} · ${navProvider.permissionsService.isWeb ? 'Web Browser' : 'Windows Desktop'}",
                                style: const TextStyle(
                                  color: AppTheme.cyberBlue,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: navProvider.dismissPermissionsDialog,
                          tooltip: navProvider.tr("Close"),
                          icon: const Icon(Icons.close_rounded, color: Colors.white70),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: totalCount == 0 ? 0 : grantedCount / totalCount,
                        minHeight: 5,
                        backgroundColor: Colors.white12,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          navProvider.hasAllRequiredPermissions
                              ? AppTheme.neonGreen
                              : AppTheme.cyberBlue,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: AppPermissionType.values.map((type) {
                            final status =
                                statuses[type] ?? AppPermissionStatus.unknown;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _PermissionTile(
                                type: type,
                                status: status,
                                isBusy: navProvider.isRequestingPermissions,
                                onRequest: () =>
                                    navProvider.requestSinglePermission(type),
                                onOpenSettings: () => navProvider.permissionsService
                                    .openSystemSettingsFor(type),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          TextButton(
                            onPressed: navProvider.dismissPermissionsDialog,
                            child: Text(
                              navProvider.tr("Continue"),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: navProvider.isRequestingPermissions
                                ? null
                                : navProvider.requestAllAppPermissions,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: navProvider.hasAllRequiredPermissions
                                  ? AppTheme.neonGreen
                                  : AppTheme.cyberBlue,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: navProvider.isRequestingPermissions
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.black,
                                    ),
                                  )
                                : Icon(
                                    navProvider.hasAllRequiredPermissions
                                        ? Icons.check_circle_rounded
                                        : Icons.shield_rounded,
                                    size: 17,
                                  ),
                            label: Text(
                              navProvider.tr(
                                navProvider.hasAllRequiredPermissions
                                    ? "All Permissions Active"
                                    : "Allow All Permissions",
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                              ),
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

class _PermissionTile extends StatelessWidget {
  final AppPermissionType type;
  final AppPermissionStatus status;
  final bool isBusy;
  final VoidCallback onRequest;
  final VoidCallback onOpenSettings;

  const _PermissionTile({
    required this.type,
    required this.status,
    required this.isBusy,
    required this.onRequest,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final Color statusColor = switch (status) {
      AppPermissionStatus.granted => AppTheme.neonGreen,
      AppPermissionStatus.denied ||
      AppPermissionStatus.permanentlyDenied =>
        AppTheme.signalRed,
      AppPermissionStatus.serviceDisabled => AppTheme.neonAmber,
      AppPermissionStatus.unknown => AppTheme.cyberBlue,
    };

    final bool needsSettings = status == AppPermissionStatus.permanentlyDenied ||
        status == AppPermissionStatus.serviceDisabled;

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.36),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: status.isGranted
              ? AppTheme.neonGreen.withValues(alpha: 0.45)
              : Colors.white12,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(type.icon, color: statusColor, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        type.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (type.isRequired) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.neonAmber.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const Text(
                          "REQUIRED",
                          style: TextStyle(
                            color: AppTheme.neonAmber,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  type.description,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.68),
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  status.label,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (status.isGranted)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Icon(
                Icons.check_circle_rounded,
                color: AppTheme.neonGreen,
                size: 22,
              ),
            )
          else if (needsSettings)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: onOpenSettings,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.neonAmber,
                    side: const BorderSide(color: AppTheme.neonAmber),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    "Settings",
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 4),
                InkWell(
                  onTap: isBusy ? null : onRequest,
                  child: const Text(
                    "Retry",
                    style: TextStyle(
                      color: AppTheme.cyberBlue,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            )
          else
            ElevatedButton(
              onPressed: isBusy ? null : onRequest,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.cyberBlue.withValues(alpha: 0.2),
                foregroundColor: AppTheme.cyberBlue,
                side: const BorderSide(color: AppTheme.cyberBlue),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                "Allow",
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
    );
  }
}
