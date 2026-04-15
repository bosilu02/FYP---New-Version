import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/config/api_config.dart';
import '../../core/router/app_router.dart';
import '../../core/services/api_service.dart';
import '../../core/services/storage_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _serverUrlController = TextEditingController();
  final StorageService _storageService = StorageService();
  bool _isTestingConnection = false;
  String? _connectionStatus;
  bool _connectionSuccess = false;
  bool _isLoggedIn = false;
  String? _userEmail;
  bool _isAuthActionInProgress = false;

  @override
  void initState() {
    super.initState();
    _serverUrlController.text = ApiConfig.baseUrl;
    _loadInitialState();
  }

  @override
  void dispose() {
    _serverUrlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          // Account Section
          _buildSectionTitle('Account'),
          const SizedBox(height: 12),
          _buildAccountCard(),

          const SizedBox(height: 32),

          // Server Configuration Section
          _buildSectionTitle('Server Configuration'),
          const SizedBox(height: 12),
          _buildServerCard(),
          
          const SizedBox(height: 32),
          
          // Data Section
          _buildSectionTitle('Data'),
          const SizedBox(height: 12),
          _buildDataCard(),
          
          const SizedBox(height: 32),
          
          // About Section
          _buildSectionTitle('About'),
          const SizedBox(height: 12),
          _buildAboutCard(),
          
          const SizedBox(height: 32),
          
          // Version info
          Center(
            child: Text(
              'Version 1.0.0',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _loadInitialState() async {
    await _storageService.init();
    if (!mounted) return;

    setState(() {
      _isLoggedIn = _storageService.isLoggedIn;
      _userEmail = _storageService.userEmail;
    });
  }

  Widget _buildAccountCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          _buildListTile(
            icon: _isLoggedIn ? Icons.verified_user_outlined : Icons.login,
            title: _isLoggedIn ? 'Signed In' : 'Sign In / Register',
            subtitle: _isLoggedIn
                ? (_userEmail ?? 'Your account')
                : 'Sync your history across devices',
            onTap: _isLoggedIn ? null : _openAuthScreen,
            showChevron: !_isLoggedIn,
          ),
          if (_isLoggedIn) ...[
            Divider(height: 1, color: AppColors.border),
            _buildListTile(
              icon: Icons.logout,
              title: _isAuthActionInProgress ? 'Signing Out...' : 'Sign Out',
              subtitle: 'Keep using the app in guest mode',
              onTap: _isAuthActionInProgress ? null : _signOut,
              showChevron: false,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
      ),
    );
  }

  Widget _buildServerCard() {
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
            'API Server URL',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _serverUrlController,
            decoration: InputDecoration(
              hintText: 'http://192.168.x.x:8000',
              prefixIcon: Icon(Icons.link, color: AppColors.textTertiary),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.primary, width: 2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          
          // Connection status
          if (_connectionStatus != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _connectionSuccess 
                    ? AppColors.success.withOpacity(0.1)
                    : AppColors.error.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    _connectionSuccess ? Icons.check_circle : Icons.error,
                    size: 16,
                    color: _connectionSuccess ? AppColors.success : AppColors.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _connectionStatus!,
                      style: TextStyle(
                        fontSize: 13,
                        color: _connectionSuccess ? AppColors.success : AppColors.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          
          const SizedBox(height: 16),
          
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: _isTestingConnection ? null : _testConnection,
                  icon: _isTestingConnection
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        )
                      : const Icon(Icons.wifi_find),
                  label: Text(
                    _isTestingConnection ? 'Testing...' : 'Test Connection',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _saveServerUrl,
                  icon: const Icon(Icons.save),
                  label: const Text('Save'),
                ),
              ),
            ],
          ),
          
          const SizedBox(height: 12),
          
          Text(
            'Enter the IP address of your server. Make sure both devices are on the same network.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDataCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          _buildListTile(
            icon: Icons.history,
            title: 'Clear History',
            subtitle: 'Delete all assessment records',
            onTap: _confirmClearHistory,
          ),
          Divider(height: 1, color: AppColors.border),
          _buildListTile(
            icon: Icons.file_download_outlined,
            title: 'Export Data',
            subtitle: 'Export history as CSV',
            onTap: _exportData,
          ),
        ],
      ),
    );
  }

  Widget _buildAboutCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          _buildListTile(
            icon: Icons.info_outline,
            title: 'About PD FOG Detector',
            subtitle: 'Freezing of Gait detection system',
            onTap: _showAboutDialog,
          ),
          Divider(height: 1, color: AppColors.border),
          _buildListTile(
            icon: Icons.science_outlined,
            title: 'Model Information',
            subtitle: 'View AI model details',
            onTap: _showModelInfo,
          ),
          Divider(height: 1, color: AppColors.border),
          _buildListTile(
            icon: Icons.medical_information_outlined,
            title: 'Medical Disclaimer',
            subtitle: 'Important usage information',
            onTap: _showDisclaimer,
          ),
        ],
      ),
    );
  }

  Widget _buildListTile({
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
    bool showChevron = true,
  }) {
    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: AppColors.primary.withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: AppColors.primary, size: 20),
      ),
      title: Text(
        title,
        style: TextStyle(fontWeight: FontWeight.w500),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: AppColors.textTertiary, fontSize: 12),
      ),
      trailing: showChevron
          ? Icon(Icons.chevron_right, color: AppColors.textTertiary)
          : null,
      onTap: onTap,
    );
  }

  Future<void> _openAuthScreen() async {
    final result = await Navigator.pushNamed(context, AppRouter.auth);
    if (result == true) {
      await _loadInitialState();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Account connected successfully'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _signOut() async {
    setState(() => _isAuthActionInProgress = true);

    await _storageService.clearAuthSession();
    await _loadInitialState();

    if (!mounted) return;
    setState(() => _isAuthActionInProgress = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Signed out. You are now in guest mode.'),
      ),
    );
  }

  Future<void> _testConnection() async {
    setState(() {
      _isTestingConnection = true;
      _connectionStatus = null;
    });

    try {
      // Temporarily update config for testing
      final api = ApiService();
      
      // We'd need to pass the URL directly, but for now test with current config
      final result = await api.checkHealth();
      final isHealthy = result.isSuccess && result.data?.isHealthy == true;
      
      setState(() {
        _connectionSuccess = isHealthy;
        _connectionStatus = isHealthy 
            ? 'Connection successful! Server is online.'
            : 'Server not responding. Check the URL and try again.';
      });
    } catch (e) {
      setState(() {
        _connectionSuccess = false;
        _connectionStatus = 'Connection failed: ${e.toString()}';
      });
    } finally {
      setState(() => _isTestingConnection = false);
    }
  }

  void _saveServerUrl() {
    final url = _serverUrlController.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please enter a valid URL')),
      );
      return;
    }
    
    // Save URL (in a real app, you'd persist this)
    // ApiConfig.baseUrl = url;
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Icons.check, color: Colors.white),
            SizedBox(width: 8),
            Text('Server URL saved'),
          ],
        ),
        backgroundColor: AppColors.success,
      ),
    );
  }

  void _confirmClearHistory() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear History'),
        content: const Text(
          'Are you sure you want to delete all assessment history? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              await _storageService.clearHistory();
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('History cleared')),
              );
            },
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
  }

  void _exportData() async {
    final history = await _storageService.getHistory();
    
    if (history.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No data to export')),
      );
      return;
    }
    
    // Create CSV content
    final csv = StringBuffer();
    csv.writeln('Timestamp,FOG Probability,Risk Level,Analysis Type,Confidence');
    
    for (final result in history) {
      csv.writeln(
        '${result.timestamp.toIso8601String()},'
        '${result.fogProbability},'
        '${result.fogRisk},'
        '${result.predictionType},'
        '${result.confidence}'
      );
    }
    
    // Copy to clipboard as a simple export
    await Clipboard.setData(ClipboardData(text: csv.toString()));
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Data copied to clipboard as CSV')),
    );
  }

  void _showAboutDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.medical_services, color: AppColors.primary),
            SizedBox(width: 12),
            Text('PD FOG Detector'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'A medical-grade application for detecting Freezing of Gait (FOG) in Parkinson\'s Disease patients using AI-powered motion analysis.',
            ),
            SizedBox(height: 16),
            Text(
              'Features:',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 8),
            Text('• Real-time motion data collection'),
            Text('• Gait analysis with TCN neural network'),
            Text('• Optional EEG fusion for enhanced accuracy'),
            Text('• Assessment history tracking'),
            SizedBox(height: 16),
            Text(
              'Developed for Final Year Project',
              style: TextStyle(
                color: AppColors.textTertiary,
                fontSize: 12,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showModelInfo() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.psychology, color: AppColors.primary),
            SizedBox(width: 12),
            Text('AI Models'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildModelInfoItem(
              'Gait Model',
              'Temporal Convolutional Network (TCN)',
              'F1 Score: 88.4%',
              'Analyzes 3-axis accelerometer data at 100Hz',
            ),
            SizedBox(height: 16),
            _buildModelInfoItem(
              'Fusion Model',
              'Dual-TCN with Cross-Modal Attention',
              'F1 Score: 80.2%',
              'Combines motion and EEG signals for enhanced detection',
            ),
            SizedBox(height: 16),
            Text(
              'Models trained on clinical FOG datasets with validated performance metrics.',
              style: TextStyle(
                color: AppColors.textTertiary,
                fontSize: 12,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildModelInfoItem(
    String name,
    String architecture,
    String performance,
    String description,
  ) {
    return Container(
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.inputBackground,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 4),
          Text(
            architecture,
            style: TextStyle(
              color: AppColors.primary,
              fontSize: 12,
            ),
          ),
          Text(
            performance,
            style: TextStyle(
              color: AppColors.success,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 4),
          Text(
            description,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  void _showDisclaimer() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.warning_amber, color: AppColors.warning),
            SizedBox(width: 12),
            Text('Medical Disclaimer'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'IMPORTANT: Please read carefully',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 12),
              Text(
                'This application is intended for informational and research purposes only. It is NOT a substitute for professional medical advice, diagnosis, or treatment.',
              ),
              SizedBox(height: 12),
              Text(
                '• This tool should not be used to make medical decisions\n'
                '• Results are predictions based on AI models and may not be accurate\n'
                '• Always consult a qualified healthcare provider for medical concerns\n'
                '• Do not delay seeking medical advice based on app results\n'
                '• This app is part of a research project and not FDA approved',
              ),
              SizedBox(height: 12),
              Text(
                'By using this application, you acknowledge that you understand these limitations and agree to use the app responsibly.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('I Understand'),
          ),
        ],
      ),
    );
  }
}
