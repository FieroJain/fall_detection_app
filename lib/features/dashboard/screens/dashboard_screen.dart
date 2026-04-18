import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/services/firebase_service.dart';
import '../../../shared/widgets/metric_tile.dart';
import '../../../shared/widgets/status_badge.dart';
import '../widgets/heartbeat_painter.dart';
import '../../alert/cubit/alert_cubit.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with SingleTickerProviderStateMixin {

  late AnimationController _heartbeatController;
  final FirebaseService _firebase = FirebaseService();

  double _confidence = 0.0;
  bool _isMonitoring = true;
  String _statusText = 'Safe';
  bool _alertShown = false;
  bool _sosShown = false;
  bool _goingOutShown = false;

  @override
  void initState() {
    super.initState();

    _heartbeatController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();

    print("🟢 Dashboard initialized — starting Firebase listeners");
    _listenToFalls();
    _listenToConfidence();
    _listenToSOS();
    _listenToGoingOut();
  }

  void _listenToFalls() {
    print("🟢 Setting up fall listener...");
    _firebase.fallStream.listen(
      (fallEvent) {
        print("🔥 FALL EVENT RECEIVED: $fallEvent");
        if (fallEvent != null && mounted && !_alertShown) {
          _alertShown = true;
          context.read<AlertCubit>().triggerFallDetected(fall: fallEvent);
          context.push('/alert');
          Future.delayed(const Duration(seconds: 30), () {
            _alertShown = false;
          });
        }
      },
      onError: (error) {
        print("❌ Firebase listener error: $error");
      },
    );
  }

  void _listenToConfidence() {
    _firebase.confidenceStream.listen((confidence) {
      if (mounted) {
        setState(() {
          _confidence = confidence;
          if (confidence > 0.95) {
            _statusText = '⚠️ Fall Risk High';
          } else if (confidence > 0.5) {
            _statusText = '⚡ Movement Detected';
          } else {
            _statusText = 'Safe';
          }
        });
      }
    });
  }

  void _listenToSOS() {
    print("[Dashboard] 🟢 Setting up SOS listener...");
    _firebase.sosStream.listen(
      (sosData) {
        print("[Dashboard] 🆘 SOS RECEIVED: $sosData");
        if (sosData != null && mounted && !_sosShown) {
          _sosShown = true;

          // Format timestamp for display
          final rawTs = sosData['timestamp']?.toString() ?? '';
          String displayTime = rawTs;
          try {
            final dt = DateTime.parse(rawTs).toLocal();
            displayTime = '${dt.hour.toString().padLeft(2, '0')}:'
                '${dt.minute.toString().padLeft(2, '0')}:'
                '${dt.second.toString().padLeft(2, '0')}';
          } catch (_) {}

          final lat = sosData['lat'];
          final lon = sosData['lon'];
          final userId = sosData['userId']?.toString() ?? 'Unknown';
          final severity = sosData['severity']?.toString() ?? 'critical';

          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) => AlertDialog(
              backgroundColor: const Color(0xFF1C0404),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: AppColors.danger, width: 2),
              ),
              title: Row(
                children: [
                  Icon(Icons.sos, color: AppColors.danger, size: 32),
                  const SizedBox(width: 12),
                  const Text(
                    'SOS ALERT!',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 22,
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Patient pressed the SOS button!',
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                  const SizedBox(height: 12),
                  _sosInfoRow(Icons.access_time, 'Time: $displayTime'),
                  const SizedBox(height: 6),
                  _sosInfoRow(Icons.person, 'User: $userId'),
                  const SizedBox(height: 6),
                  _sosInfoRow(Icons.warning, 'Severity: ${severity.toUpperCase()}'),
                  if (lat != null && lon != null) ...[
                    const SizedBox(height: 6),
                    _sosInfoRow(
                      Icons.location_on,
                      'Location: ${(lat as num).toStringAsFixed(4)}, '
                          '${(lon as num).toStringAsFixed(4)}',
                    ),
                  ],
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.warning.withOpacity(0.4),
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.priority_high, color: AppColors.warning, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Patient needs immediate assistance!',
                            style: TextStyle(
                              color: AppColors.warning,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    _sosShown = false;
                  },
                  child: Text(
                    'I AM RESPONDING',
                    style: TextStyle(
                      color: AppColors.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.danger,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    _sosShown = false;
                    context.read<AlertCubit>().triggerSOSFromFirebase(sosData);
                    context.push('/alert');
                  },
                  child: const Text(
                    'DISPATCH NOW',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ).then((_) {
            // Reset guard after dialog is dismissed
            Future.delayed(const Duration(seconds: 5), () {
              _sosShown = false;
            });
          });
        }
      },
      onError: (error) {
        print("[Dashboard] ❌ SOS listener error: $error");
      },
    );
  }

  Widget _sosInfoRow(IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, color: AppColors.textTertiary, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: AppColors.textTertiary, fontSize: 13),
          ),
        ),
      ],
    );
  }

  void _listenToGoingOut() {
    print("[Dashboard] 🚶 Setting up going-out listener...");
    _firebase.goingOutStream.listen(
      (data) {
        print("[Dashboard] 🚶 Going out event: $data");
        if (data != null && mounted && !_goingOutShown) {
          _goingOutShown = true;

          final destination = data['destination']?.toString() ?? 'Unknown';
          final weather = data['weather']?.toString() ?? 'Unknown';
          final aiSuggestion = data['ai_suggestion']?.toString() ?? '';
          final rawTs = data['timestamp']?.toString() ?? '';
          String displayTime = rawTs;
          try {
            final dt = DateTime.parse(rawTs).toLocal();
            displayTime = '${dt.hour.toString().padLeft(2, '0')}:'
                '${dt.minute.toString().padLeft(2, '0')}';
          } catch (_) {}

          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) => AlertDialog(
              backgroundColor: const Color(0xFF0A1A2A),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: AppColors.blueFg.withValues(alpha: 0.5),
                  width: 2,
                ),
              ),
              title: Row(
                children: [
                  Icon(Icons.directions_walk,
                      color: AppColors.blueFg, size: 28),
                  const SizedBox(width: 10),
                  const Text(
                    'Patient Going Out!',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _goingOutInfoRow(
                      Icons.place, 'Destination: $destination'),
                  const SizedBox(height: 8),
                  _goingOutInfoRow(
                      Icons.cloud, 'Weather: $weather'),
                  const SizedBox(height: 8),
                  _goingOutInfoRow(
                      Icons.smart_toy, 'AI says: $aiSuggestion'),
                  const SizedBox(height: 8),
                  _goingOutInfoRow(
                      Icons.access_time, 'Time: $displayTime'),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.blueFg.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.blueFg.withValues(alpha: 0.3),
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.info_outline,
                            color: AppColors.blueFg, size: 16),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Patient has decided to go out.',
                            style: TextStyle(
                              color: AppColors.blueFg,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    _goingOutShown = false;
                    context.push('/map');
                  },
                  child: const Text(
                    'TRACK LOCATION',
                    style: TextStyle(
                      color: AppColors.blueFg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () async {
                    Navigator.pop(dialogContext);
                    _goingOutShown = false;
                    final uri = Uri.parse('tel:+911234567890');
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(uri);
                    }
                  },
                  child: const Text(
                    'CALL PATIENT',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ).then((_) {
            Future.delayed(const Duration(seconds: 5), () {
              _goingOutShown = false;
            });
          });
        }
      },
      onError: (error) {
        print("[Dashboard] ❌ Going out listener error: $error");
      },
    );
  }

  Widget _goingOutInfoRow(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: AppColors.textTertiary, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _heartbeatController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundDark,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              _buildGreeting(),
              _buildHeartbeatLine(),
              _buildPatientHeroCard(),
              _buildConfidenceBar(),
              _buildMetricsGrid(),
              _buildQuickActions(),
              const SizedBox(height: 100),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.3),
                  blurRadius: 12,
                ),
              ],
            ),
            child: const Icon(
              Icons.medical_services,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isMonitoring ? 'MONITORING ACTIVE' : 'MONITORING OFF',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: _isMonitoring ? AppColors.accent : AppColors.danger,
                  letterSpacing: 1.2,
                ),
              ),
              const Text(
                AppStrings.appName,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          const Spacer(),
          GestureDetector(
            onTap: () {
              setState(() => _isMonitoring = !_isMonitoring);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _isMonitoring
                    ? AppColors.accent.withValues(alpha: 0.15)
                    : AppColors.danger.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _isMonitoring ? AppColors.accent : AppColors.danger,
                ),
              ),
              child: Text(
                _isMonitoring ? 'ON' : 'OFF',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _isMonitoring ? AppColors.accent : AppColors.danger,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGreeting() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppStrings.goodMorning,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            AppStrings.monitoringSince,
            style: TextStyle(fontSize: 14, color: AppColors.textTertiary),
          ),
        ],
      ),
    );
  }

  Widget _buildHeartbeatLine() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: Column(
        children: [
          SizedBox(
            height: 60,
            child: AnimatedBuilder(
              animation: _heartbeatController,
              builder: (context, _) {
                return CustomPaint(
                  size: const Size(double.infinity, 60),
                  painter: HeartbeatPainter(
                    animationValue: _heartbeatController.value,
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '60 BPM',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textTertiary,
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: AppColors.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'LIVE',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
              Text(
                '120 BPM',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConfidenceBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.cardDark,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: _confidence > 0.95
                ? AppColors.danger.withValues(alpha: 0.5)
                : AppColors.accent.withValues(alpha: 0.2),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Fall Risk Level',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                Text(
                  _statusText,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _confidence > 0.95
                        ? AppColors.danger
                        : AppColors.accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: _confidence,
                minHeight: 8,
                backgroundColor: AppColors.glassDark,
                valueColor: AlwaysStoppedAnimation<Color>(
                  _confidence > 0.95
                      ? AppColors.danger
                      : _confidence > 0.5
                          ? AppColors.warning
                          : AppColors.accent,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Confidence: ${(_confidence * 100).toStringAsFixed(0)}%',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPatientHeroCard() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1A3A2A), Color(0xFF0A1A15)],
            ),
            border: Border.all(
              color: AppColors.accent.withValues(alpha: 0.4),
              width: 2,
            ),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.green.withValues(alpha: 0.1),
                          AppColors.backgroundDark.withValues(alpha: 0.9),
                        ],
                      ),
                    ),
                    child: Center(
                      child: Icon(
                        Icons.person,
                        size: 120,
                        color: Colors.white.withValues(alpha: 0.15),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        AppColors.backgroundDark.withValues(alpha: 0.95),
                      ],
                    ),
                    borderRadius: const BorderRadius.only(
                      bottomLeft: Radius.circular(18),
                      bottomRight: Radius.circular(18),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      StatusBadge(
                        label: _confidence > 0.95
                            ? '⚠️ FALL DETECTED'
                            : AppStrings.statusSafe,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        AppStrings.patientName,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.location_on,
                              size: 16, color: AppColors.textSecondary),
                          const SizedBox(width: 4),
                          Text(
                            AppStrings.patientLocation,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.1)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        AppStrings.liveCam,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: 1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetricsGrid() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: MetricTile(
                  icon: Icons.directions_walk,
                  iconBgColor: AppColors.blueGlow,
                  iconColor: AppColors.blueFg,
                  value: '1,240',
                  label: 'Steps Taken',
                  topRight: 'Today',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: MetricTile(
                  icon: Icons.favorite,
                  iconBgColor: AppColors.redGlow,
                  iconColor: AppColors.redFg,
                  value: '72',
                  unit: 'bpm',
                  label: 'Resting Rate',
                  topRight: 'Avg',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: MetricTile(
                  icon: Icons.battery_full,
                  iconBgColor: AppColors.greenGlow,
                  iconColor: AppColors.greenFg,
                  value: '94%',
                  label: 'Device Battery',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: MetricTile(
                  icon: Icons.wifi,
                  iconBgColor: AppColors.purpleGlow,
                  iconColor: AppColors.purpleFg,
                  value: 'Strong',
                  label: 'Signal Quality',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActions() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppStrings.quickActions,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textTertiary,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  icon: Icons.call,
                  label: AppStrings.callPatient,
                  gradient: AppColors.callGradient,
                  onTap: () {
                    debugPrint('Call Patient tapped');
                  },
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _ActionButton(
                  icon: Icons.emergency_share,
                  label: AppStrings.sosAlert,
                  gradient: AppColors.sosGradient,
                  onTap: () {
                    context.read<AlertCubit>().triggerSOS();
                    context.push('/alert');
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final LinearGradient gradient;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.gradient,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(16),
          ),
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}