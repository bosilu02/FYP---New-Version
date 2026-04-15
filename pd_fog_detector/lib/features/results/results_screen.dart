import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/router/app_router.dart';

class ResultsScreen extends StatelessWidget {
  final Map<String, dynamic>? predictionResult;

  const ResultsScreen({super.key, this.predictionResult});

  @override
  Widget build(BuildContext context) {
    if (predictionResult == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Results')),
        body: const Center(child: Text('No results available')),
      );
    }

    final probability = (predictionResult!['fog_probability'] as num).toDouble();
    final riskLevel = predictionResult!['fog_risk'] as String;
    final confidence = (predictionResult!['confidence'] as num).toDouble();
    final predictionType = predictionResult!['prediction_type'] as String;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.all(24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: () => Navigator.pushReplacementNamed(
                      context, 
                      AppRouter.home,
                    ),
                    icon: const Icon(Icons.close),
                  ),
                  Text(
                    'Assessment Results',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 48), // Balance the close button
                ],
              ),
            ),
            
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    // Main Risk Display
                    _buildMainRiskDisplay(context, probability, riskLevel),
                    
                    const SizedBox(height: 32),
                    
                    // Details Cards
                    _buildDetailsCard(context, probability, confidence, predictionType),
                    
                    const SizedBox(height: 24),
                    
                    // Recommendations
                    _buildRecommendations(context, riskLevel),
                    
                    const SizedBox(height: 24),
                    
                    // Disclaimer
                    _buildDisclaimer(context),
                    
                    const SizedBox(height: 100),
                  ],
                ),
              ),
            ),
            
            // Bottom Actions
            _buildBottomActions(context),
          ],
        ),
      ),
    );
  }

  Widget _buildMainRiskDisplay(
    BuildContext context, 
    double probability, 
    String riskLevel,
  ) {
    final color = AppColors.getRiskColor(probability);
    final bgColor = AppColors.getRiskBackgroundColor(probability);
    
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          // Risk circle
          Container(
            width: 160,
            height: 160,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: color.withOpacity(0.3),
                  blurRadius: 30,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: CircularProgressIndicator(
                    value: probability,
                    strokeWidth: 10,
                    backgroundColor: color.withOpacity(0.15),
                    valueColor: AlwaysStoppedAnimation(color),
                  ),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${(probability * 100).toInt()}%',
                        style: Theme.of(context).textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                      Text(
                        'FOG Risk',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          
          const SizedBox(height: 24),
          
          // Risk Level Badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '$riskLevel Risk',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          
          const SizedBox(height: 16),
          
          Text(
            _getRiskDescription(riskLevel),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildDetailsCard(
    BuildContext context,
    double probability,
    double confidence,
    String predictionType,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Assessment Details',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          _buildDetailRow(
            context,
            'Analysis Type',
            predictionType == 'fusion' ? 'Fusion (Motion + EEG)' : 'Gait Only',
            Icons.analytics_outlined,
          ),
          const Divider(height: 24),
          _buildDetailRow(
            context,
            'Model Confidence',
            '${(confidence * 100).toInt()}%',
            Icons.verified_outlined,
          ),
          const Divider(height: 24),
          _buildDetailRow(
            context,
            'Assessment Time',
            _formatTime(DateTime.now()),
            Icons.schedule_outlined,
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(
    BuildContext context,
    String label,
    String value,
    IconData icon,
  ) {
    return Row(
      children: [
        Icon(icon, color: AppColors.textTertiary, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ),
        Text(
          value,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildRecommendations(BuildContext context, String riskLevel) {
    final recommendations = _getRecommendations(riskLevel);
    
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lightbulb_outline, color: AppColors.warning, size: 20),
              const SizedBox(width: 8),
              Text(
                'Recommendations',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...recommendations.map((rec) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    rec,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildDisclaimer(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: AppColors.warning, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'This assessment is for informational purposes only and '
              'should not replace professional medical advice.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActions(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  Navigator.pushReplacementNamed(context, AppRouter.home);
                },
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: const Text('Done'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pushReplacementNamed(context, AppRouter.assessment);
                },
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: const Text('New Assessment'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _getRiskDescription(String riskLevel) {
    switch (riskLevel) {
      case 'Low':
        return 'Your gait pattern shows minimal signs of freezing episodes.';
      case 'Moderate':
        return 'Some indicators of potential freezing episodes detected.';
      case 'High':
        return 'Significant indicators of freezing episodes present.';
      case 'Critical':
        return 'Strong indicators of freezing episodes. Please consult your doctor.';
      default:
        return '';
    }
  }

  List<String> _getRecommendations(String riskLevel) {
    switch (riskLevel) {
      case 'Low':
        return [
          'Continue your regular exercise routine',
          'Maintain good sleep habits',
          'Consider periodic reassessments',
        ];
      case 'Moderate':
        return [
          'Practice rhythmic walking with a metronome',
          'Use visual cues like floor markings when walking',
          'Consider discussing with your healthcare provider',
        ];
      case 'High':
        return [
          'Schedule an appointment with your neurologist',
          'Use assistive devices if recommended',
          'Avoid rushing and take your time when walking',
          'Consider physical therapy for gait training',
        ];
      case 'Critical':
        return [
          'Contact your healthcare provider immediately',
          'Use walking aids for safety',
          'Avoid walking alone in unfamiliar environments',
          'Review your medication schedule with your doctor',
        ];
      default:
        return [];
    }
  }

  String _formatTime(DateTime time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}
