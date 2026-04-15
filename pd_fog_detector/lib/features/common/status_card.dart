import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

/// Status card showing server connection and model availability
class StatusCard extends StatelessWidget {
  final bool isLoading;
  final bool isConnected;
  final bool hasModels;
  final VoidCallback onRetry;

  const StatusCard({
    super.key,
    required this.isLoading,
    required this.isConnected,
    required this.hasModels,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return _buildCard(
        context,
        icon: Icons.sync,
        iconColor: AppColors.primary,
        backgroundColor: AppColors.primaryLight,
        title: 'Connecting to server...',
        subtitle: 'Please wait',
        trailing: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(AppColors.primary),
          ),
        ),
      );
    }

    if (!isConnected) {
      return _buildCard(
        context,
        icon: Icons.cloud_off_outlined,
        iconColor: AppColors.error,
        backgroundColor: AppColors.errorLight,
        title: 'Server Offline',
        subtitle: 'Cannot connect to the analysis server',
        trailing: TextButton(
          onPressed: onRetry,
          child: const Text('Retry'),
        ),
      );
    }

    if (!hasModels) {
      return _buildCard(
        context,
        icon: Icons.warning_amber_rounded,
        iconColor: AppColors.warning,
        backgroundColor: AppColors.warningLight,
        title: 'Models Not Loaded',
        subtitle: 'Server is running but models are not available',
        trailing: TextButton(
          onPressed: onRetry,
          child: const Text('Refresh'),
        ),
      );
    }

    return _buildCard(
      context,
      icon: Icons.check_circle_outline,
      iconColor: AppColors.success,
      backgroundColor: AppColors.successLight,
      title: 'Ready',
      subtitle: 'Connected to analysis server',
      trailing: Icon(
        Icons.chevron_right,
        color: AppColors.textTertiary,
      ),
    );
  }

  Widget _buildCard(
    BuildContext context, {
    required IconData icon,
    required Color iconColor,
    required Color backgroundColor,
    required String title,
    required String subtitle,
    Widget? trailing,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: iconColor.withOpacity(0.2),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }
}

/// Action card for quick actions
class ActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final bool enabled;
  final VoidCallback? onTap;

  const ActionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    this.enabled = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.5,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: color, size: 24),
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                if (!enabled) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Unavailable',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
