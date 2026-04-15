import 'dart:async';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/services/motion_service.dart';

/// Real-time accelerometer data visualization
class MotionVisualizer extends StatefulWidget {
  final MotionService motionService;
  final bool isRecording;

  const MotionVisualizer({
    super.key,
    required this.motionService,
    this.isRecording = false,
  });

  @override
  State<MotionVisualizer> createState() => _MotionVisualizerState();
}

class _MotionVisualizerState extends State<MotionVisualizer> {
  final List<FlSpot> _xData = [];
  final List<FlSpot> _yData = [];
  final List<FlSpot> _zData = [];
  
  StreamSubscription? _subscription;
  int _dataIndex = 0;
  
  static const int maxPoints = 100;

  @override
  void initState() {
    super.initState();
    _subscribeToData();
  }

  @override
  void didUpdateWidget(MotionVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    
    if (widget.isRecording != oldWidget.isRecording) {
      if (widget.isRecording) {
        _clearData();
        _subscribeToData();
      }
    }
  }

  void _subscribeToData() {
    _subscription?.cancel();
    _subscription = widget.motionService.dataStream.listen((data) {
      if (data.isNotEmpty && mounted) {
        final latest = data.last;
        
        setState(() {
          _xData.add(FlSpot(_dataIndex.toDouble(), latest.x));
          _yData.add(FlSpot(_dataIndex.toDouble(), latest.y));
          _zData.add(FlSpot(_dataIndex.toDouble(), latest.z));
          _dataIndex++;
          
          // Keep only last N points
          if (_xData.length > maxPoints) {
            _xData.removeAt(0);
            _yData.removeAt(0);
            _zData.removeAt(0);
          }
        });
      }
    });
  }

  void _clearData() {
    _xData.clear();
    _yData.clear();
    _zData.clear();
    _dataIndex = 0;
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_xData.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.show_chart_rounded,
              size: 48,
              color: AppColors.textTertiary,
            ),
            const SizedBox(height: 12),
            Text(
              widget.isRecording 
                  ? 'Waiting for data...'
                  : 'Motion data will appear here',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textTertiary,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Legend
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildLegendItem('X', Colors.red),
              const SizedBox(width: 16),
              _buildLegendItem('Y', Colors.green),
              const SizedBox(width: 16),
              _buildLegendItem('Z', Colors.blue),
            ],
          ),
          const SizedBox(height: 8),
          
          // Chart
          Expanded(
            child: LineChart(
              LineChartData(
                minY: -15,
                maxY: 15,
                clipData: FlClipData.all(),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: 5,
                  getDrawingHorizontalLine: (value) => FlLine(
                    color: AppColors.border,
                    strokeWidth: 1,
                  ),
                ),
                titlesData: FlTitlesData(
                  show: true,
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 32,
                      interval: 5,
                      getTitlesWidget: (value, meta) {
                        return Text(
                          value.toInt().toString(),
                          style: TextStyle(
                            color: AppColors.textTertiary,
                            fontSize: 10,
                          ),
                        );
                      },
                    ),
                  ),
                  rightTitles: const AxisTitles(),
                  topTitles: const AxisTitles(),
                  bottomTitles: const AxisTitles(),
                ),
                borderData: FlBorderData(show: false),
                lineBarsData: [
                  _buildLineData(_xData, Colors.red),
                  _buildLineData(_yData, Colors.green),
                  _buildLineData(_zData, Colors.blue),
                ],
                lineTouchData: const LineTouchData(enabled: false),
              ),
              duration: Duration.zero,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 3,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
          ),
        ),
      ],
    );
  }

  LineChartBarData _buildLineData(List<FlSpot> spots, Color color) {
    return LineChartBarData(
      spots: spots,
      isCurved: true,
      color: color,
      barWidth: 2,
      isStrokeCapRound: true,
      dotData: const FlDotData(show: false),
      belowBarData: BarAreaData(show: false),
    );
  }
}
