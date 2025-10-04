import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(
    const MaterialApp(home: HeartRatePage(), debugShowCheckedModeBanner: false),
  );
}

class HeartRatePage extends StatefulWidget {
  const HeartRatePage({super.key});

  @override
  State<HeartRatePage> createState() => _HeartRatePageState();
}

class _HeartRatePageState extends State<HeartRatePage>
    with SingleTickerProviderStateMixin {
  static const platform = MethodChannel('com.heart.app');

  double bpm = 0;
  double sdnn = 0;
  double rmssd = 0;
  bool isMeasuring = false;

  late AnimationController _animationController;
  double progress = 0;

  @override
  void initState() {
    super.initState();

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
      lowerBound: 0.8,
      upperBound: 1.2,
    );

    platform.setMethodCallHandler((call) async {
      if (call.method == "updateHeartRate") {
        final data = Map<String, dynamic>.from(call.arguments);
        setState(() {
          bpm = (data['bpm'] ?? 0).toDouble();
          sdnn = (data['sdnn'] ?? 0).toDouble();
          rmssd = (data['rmssd'] ?? 0).toDouble();
          isMeasuring = false;
          progress = 1.0;
        });

        _animationController.duration = Duration(
          milliseconds: (60000 / (bpm > 0 ? bpm : 60)).round(),
        );
        _animationController.repeat(reverse: true);

        stopMeasurement();
      }
    });
  }

  @override
  void dispose() {
    _animationController.dispose();

    super.dispose();
  }

  Future<void> startMeasurement() async {
    // Torchni yoqib qo'yamiz

    setState(() {
      isMeasuring = true;
      bpm = 0;
      sdnn = 0;
      rmssd = 0;
      progress = 0;
    });

    _animationController.repeat(reverse: true);
    Future.delayed(const Duration(milliseconds: 100), _updateProgress);

    try {
      await platform.invokeMethod('startMeasurement');
    } on PlatformException catch (e) {
      setState(() {
        isMeasuring = false;
        progress = 0;
      });
      print("Error: ${e.message}");
    }
  }

  void _updateProgress() {
    if (!isMeasuring) return;
    setState(() {
      progress += 0.01;
      if (progress > 1.0) progress = 1.0;
    });
    Future.delayed(const Duration(milliseconds: 150), _updateProgress);
  }

  // Measurement tugaganda chaqiriladi
  void stopMeasurement() async {
    setState(() {
      isMeasuring = false;
    });
    _animationController.stop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.blue,
      appBar: AppBar(
        title: const Text("Heart Rate Monitor"),
        backgroundColor: Colors.redAccent,
        centerTitle: true,
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 260,
                  height: 260,
                  child: CircularProgressIndicator(
                    value: progress,
                    color: Colors.redAccent,
                    backgroundColor: Colors.white24,
                    strokeWidth: 6,
                  ),
                ),
                ClipOval(
                  child: SizedBox(
                    width: 220,
                    height: 220,

                    child: defaultTargetPlatform == TargetPlatform.iOS
                        ? UiKitView(viewType: "HeartRatePreview")
                        : AndroidView(viewType: "HeartRatePreview"),
                  ),
                ),
                ScaleTransition(
                  scale: _animationController,
                  child: const Icon(
                    Icons.favorite,
                    color: Colors.redAccent,
                    size: 60,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 40),
            ElevatedButton.icon(
              onPressed: isMeasuring ? null : startMeasurement,
              icon: const Icon(Icons.play_arrow, color: Colors.white),
              label: Text(
                isMeasuring ? "Measuring..." : "Start Measurement",
                style: const TextStyle(fontSize: 18),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
            ),
            const SizedBox(height: 40),
            _buildStatCard("BPM", bpm.toStringAsFixed(0), Colors.redAccent),
            const SizedBox(height: 15),
            _buildStatCard(
              "SDNN",
              sdnn.toStringAsFixed(2),
              Colors.orangeAccent,
            ),
            const SizedBox(height: 15),
            _buildStatCard(
              "RMSSD",
              rmssd.toStringAsFixed(2),
              Colors.greenAccent,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(String label, String value, Color color) {
    return Card(
      color: Colors.grey[900],
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "$label: ",
              style: const TextStyle(color: Colors.white70, fontSize: 20),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: 26,
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
