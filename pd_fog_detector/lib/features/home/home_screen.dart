import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/router/app_router.dart';
import '../../core/services/api_service.dart';
import '../../core/services/storage_service.dart';
import '../common/status_card.dart';
import '../common/action_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ApiService _apiService = ApiService();
  final StorageService _storageService = StorageService();
  
  bool _isCheckingServer = true;
  HealthStatus? _serverStatus;
  Map<String, dynamic>? _stats;
  PredictionResult? _lastPrediction;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    await _storageService.init();
    await _checkServerStatus();
    await _loadStats();
  }

  Future<void> _checkServerStatus() async {
    setState(() => _isCheckingServer = true);
    
    final result = await _apiService.checkHealth();
    
    setState(() {
      _isCheckingServer = false;
      _serverStatus = result.data;
    });
  }

  Future<void> _loadStats() async {
    final stats = await _storageService.getStats();
    final history = await _storageService.getHistory();
    
    setState(() {
      _stats = stats;
      _lastPrediction = history.isNotEmpty ? history.first : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await _checkServerStatus();
            await _loadStats();
          },
          child: CustomScrollView(
            slivers: [
              // Header
              SliverToBoxAdapter(
                child: _buildHeader(),
              ),
              
              // Server Status
              SliverToBoxAdapter(
                child: _buildServerStatus(),
              ),
              
              // Last Assessment Card
              if (_lastPrediction != null)
                SliverToBoxAdapter(
                  child: _buildLastAssessment(),
                ),
              
              // Quick Actions
              SliverToBoxAdapter(
                child: _buildQuickActions(),
              ),
              
              // Stats Section
              SliverToBoxAdapter(
                child: _buildStatsSection(),
              ),
              
              // Bottom padding
              const SliverToBoxAdapter(
                child: SizedBox(height: 100),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Welcome back',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'FOG Detector',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              IconButton(
                onPressed: () {
                  Navigator.pushNamed(context, AppRouter.settings);
                },
                icon: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Icon(
                    Icons.settings_outlined,
                    color: AppColors.textSecondary,
                    size: 22,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildServerStatus() {
    final isConnected = _serverStatus?.isHealthy ?? false;
    final hasModels = _serverStatus?.hasAnyModel ?? false;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: StatusCard(
        isLoading: _isCheckingServer,
        isConnected: isConnected,
        hasModels: hasModels,
        onRetry: _checkServerStatus,
      ),
    );
  }

  Widget _buildLastAssessment() {
    final prediction = _lastPrediction!;
    
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Last Assessment',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.getRiskBackgroundColor(prediction.fogProbability),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppColors.getRiskColor(prediction.fogProbability).withOpacity(0.3),
              ),
            ),
            child: Row(
              children: [
                // Risk indicator
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.getRiskColor(prediction.fogProbability)
                            .withOpacity(0.2),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      '${(prediction.fogProbability * 100).toInt()}%',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.getRiskColor(prediction.fogProbability),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${prediction.fogRisk} Risk',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: AppColors.getRiskColor(prediction.fogProbability),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatDate(prediction.timestamp),
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: AppColors.textTertiary,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActions() {
    final isServerReady = _serverStatus?.isHealthy ?? false;
    
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Start Assessment',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ActionCard(
                  icon: Icons.directions_walk_rounded,
                  title: 'Gait Only',
                  subtitle: 'Motion sensors',
                  color: AppColors.primary,
                  enabled: isServerReady && (_serverStatus?.gaitModelLoaded ?? false),
                  onTap: () => _startAssessment(useFusion: false),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ActionCard(
                  icon: Icons.psychology_rounded,
                  title: 'With EEG',
                  subtitle: 'Enhanced accuracy',
                  color: AppColors.secondary,
                  enabled: isServerReady && (_serverStatus?.fusionModelLoaded ?? false),
                  onTap: () => _startAssessment(useFusion: true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatsSection() {
    final totalAssessments = _stats?['total'] ?? 0;
    final avgProbability = _stats?['avgProbability'] ?? 0.0;
    
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Your Stats',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pushNamed(context, AppRouter.history);
                },
                child: const Text('See History'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  'Total Assessments',
                  totalAssessments.toString(),
                  Icons.assessment_outlined,
                  AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildStatCard(
                  'Average Risk',
                  '${(avgProbability * 100).toInt()}%',
                  Icons.trending_up_rounded,
                  avgProbability >= 0.5 ? AppColors.warning : AppColors.success,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(
    String label,
    String value,
    IconData icon,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 12),
          Text(
            value,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNav() {
    return Container(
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
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: SizedBox(
            height: 56,
            child: ElevatedButton.icon(
              onPressed: (_serverStatus?.isHealthy ?? false)
                  ? () => _startAssessment(useFusion: false)
                  : null,
              icon: const Icon(Icons.play_arrow_rounded, size: 24),
              label: const Text('Start Assessment'),
              style: ElevatedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _startAssessment({required bool useFusion}) {
    Navigator.pushNamed(
      context,
      AppRouter.assessment,
      arguments: {'useFusion': useFusion},
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);
    
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    
    return '${date.day}/${date.month}/${date.year}';
  }
}
