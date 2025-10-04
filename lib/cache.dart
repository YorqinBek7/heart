// import 'dart:async';
// import 'dart:math';
// import 'package:camera/camera.dart';
// import 'package:collection/collection.dart';
// import 'package:flutter/material.dart';
// import 'package:flutter/services.dart';
// import 'package:permission_handler/permission_handler.dart';
// import 'dart:io' show Platform;

// import 'package:vibration/vibration.dart';

// const int ROI_SIZE = 150;
// const int SAMPLE_STEP = 1;
// const double DETECTION_DURATION = 30.0; // 30 soniya yetarli
// const int SMOOTH_COUNT = 15;

// void main() async {
//   WidgetsFlutterBinding.ensureInitialized();
//   final cameras = await availableCameras();
//   runApp(MyApp(cameras: cameras));
// }

// class MyApp extends StatelessWidget {
//   final List<CameraDescription> cameras;
//   const MyApp({required this.cameras, super.key});

//   @override
//   Widget build(BuildContext context) {
//     return MaterialApp(
//       debugShowCheckedModeBanner: false,
//       theme: ThemeData(useMaterial3: true, primaryColor: Colors.teal),
//       home: HomePage(cameras: cameras),
//     );
//   }
// }

// class HomePage extends StatefulWidget {
//   final List<CameraDescription> cameras;
//   const HomePage({required this.cameras, Key? key}) : super(key: key);

//   @override
//   State<HomePage> createState() => _HomePageState();
// }

// class _HomePageState extends State<HomePage> with TickerProviderStateMixin {
//   CameraController? _controller;
//   bool _isStreaming = false;
//   bool _isDisposing = false;
//   String _bpmText = '--';
//   final List<double> _signal = [];
//   final List<double> _timestamps = [];
//   Timer? _updateTimer;
//   double _progress = 0.0;
//   final List<double> _recentSignals = [];

//   late AnimationController _heartController;
//   late Animation<double> _heartScale;

//   late Timer _heartBeatTimer;

//   final List<double> _peakTimes = [];
//   String _hrvText = '--';

//   @override
//   void initState() {
//     super.initState();
//     WidgetsBinding.instance.addPostFrameCallback((_) async {
//       await _requestPermission();
//       await _initCamera();
//     });

//     // Yurak animatsiyasi
//     _heartController = AnimationController(
//       vsync: this,
//       duration: const Duration(milliseconds: 600),
//     )..repeat(reverse: true);
//     _heartScale = Tween<double>(begin: 1.0, end: 1.3).animate(
//       CurvedAnimation(parent: _heartController, curve: Curves.easeInOut),
//     );

//     // initState ichidagi
//   }

//   @override
//   void dispose() {
//     _isDisposing = true;
//     _updateTimer?.cancel();
//     _controller?.dispose();
//     _heartController.dispose();
//     super.dispose();
//   }

//   void _updateBpm(double bpm) async {
//     if (!mounted) return;

//     setState(() {
//       _bpmText = '❤️ BPM: ${bpm.toStringAsFixed(0)}';
//     });

//     // Yurak animatsiyasi va vibratsiya tezligi BPM ga bog‘liq
//     final beatDuration = (60000 / bpm).toInt(); // 1 urish vaqti ms
//     _heartController.duration = Duration(milliseconds: beatDuration ~/ 2);

//     if (!_heartController.isAnimating) _heartController.repeat(reverse: true);
//   }

//   Future<void> _requestPermission() async {
//     if (!(await Permission.camera.status).isGranted) {
//       await Permission.camera.request();
//     }
//   }

//   Future<void> _initCamera() async {
//     if (widget.cameras.isEmpty) {
//       setState(() => _bpmText = 'Kamera topilmadi');
//       return;
//     }
//     final backCam = widget.cameras.firstWhere(
//       (c) => c.lensDirection == CameraLensDirection.back,
//       orElse: () => widget.cameras.first,
//     );

//     _controller = CameraController(
//       backCam,
//       ResolutionPreset.high,
//       enableAudio: false,
//       imageFormatGroup: Platform.isAndroid
//           ? ImageFormatGroup.yuv420
//           : ImageFormatGroup.bgra8888,
//     );

//     try {
//       await _controller!.initialize();
//       setState(() {});
//     } catch (e) {
//       setState(() => _bpmText = 'Kamera init xato: $e');
//     }
//   }

//   void _startStream() async {
//     _heartBeatTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
//       if (mounted) {
//         _heartController.forward(from: 0.0);
//       }
//     });
//     if (_controller == null || !_controller!.value.isInitialized) return;
//     if (_isStreaming || _isDisposing) return;

//     try {
//       await _controller!.setFlashMode(FlashMode.torch);
//     } catch (_) {}

//     _signal.clear();
//     _timestamps.clear();
//     _recentSignals.clear();
//     _progress = 0.0;
//     _isStreaming = true;
//     setState(() => _bpmText = '--');

//     double elapsed = 0.0;
//     const updateInterval = 0.1;

//     _updateTimer?.cancel();
//     _updateTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
//       if (!_isStreaming) return;
//       elapsed += updateInterval;
//       setState(() {
//         _progress = (elapsed / DETECTION_DURATION).clamp(0.0, 1.0);
//       });
//       if (elapsed >= DETECTION_DURATION) {
//         _onDetectionComplete();
//       }
//     });

//     try {
//       await _controller!.startImageStream(_processCameraImage);
//     } catch (e) {
//       print('startImageStream xato: $e');
//       _isStreaming = false;
//       setState(() {});
//     }
//   }

//   Future<void> _onDetectionComplete() async {
//     if (!_isStreaming) return;
//     await _stopStream();
//     Future.microtask(() {
//       if (!_isDisposing) _computeFinalBpm();
//     });
//   }

//   Future<void> _stopStream() async {
//     _isStreaming = false;
//     _updateTimer?.cancel();
//     try {
//       if (_controller?.value.isStreamingImages == true) {
//         await _controller?.stopImageStream();
//       }
//       await _controller?.setFlashMode(FlashMode.off);
//     } catch (_) {}
//     setState(() => _progress = 0.0);
//   }

//   void _processCameraImage(CameraImage image) {
//     if (!_isStreaming || _isDisposing) return;

//     final width = image.width;
//     final height = image.height;
//     final roiHalf = ROI_SIZE ~/ 2;
//     final cx = width ~/ 2;
//     final cy = height ~/ 2;
//     final x0 = max(0, cx - roiHalf);
//     final y0 = max(0, cy - roiHalf);
//     final x1 = min(width - 1, cx + roiHalf);
//     final y1 = min(height - 1, cy + roiHalf);

//     double sum = 0;
//     int count = 0;

//     try {
//       if (Platform.isAndroid) {
//         final yPlane = image.planes[0];
//         final bytes = yPlane.bytes;
//         final rowStride = yPlane.bytesPerRow;
//         for (int row = y0; row <= y1; row += SAMPLE_STEP) {
//           final base = row * rowStride;
//           for (int col = x0; col <= x1; col += SAMPLE_STEP) {
//             sum += bytes[base + col].toDouble();
//             count++;
//           }
//         }
//       } else {
//         final bytes = image.planes[0].bytes;
//         for (int row = y0; row <= y1; row += SAMPLE_STEP) {
//           for (int col = x0; col <= x1; col += SAMPLE_STEP) {
//             final index = (row * width + col) * 4;
//             final r = bytes[index + 2].toDouble();
//             final g = bytes[index + 1].toDouble();
//             final b = bytes[index].toDouble();
//             sum += 0.299 * r + 0.587 * g + 0.114 * b;
//             count++;
//           }
//         }
//       }
//     } catch (_) {
//       return;
//     }

//     if (count == 0) return;
//     double meanVal = sum / count;

//     _recentSignals.add(meanVal);
//     if (_recentSignals.length > SMOOTH_COUNT) _recentSignals.removeAt(0);

//     final smooth =
//         _recentSignals.reduce((a, b) => a + b) / _recentSignals.length;

//     _signal.add(smooth);
//     _timestamps.add(DateTime.now().millisecondsSinceEpoch / 1000.0);

//     while (_timestamps.isNotEmpty &&
//         _timestamps.last - _timestamps.first > DETECTION_DURATION) {
//       _timestamps.removeAt(0);
//       _signal.removeAt(0);
//     }

//     if (_signal.length > 20) {
//       final detrended = _detrend(_signal);

//       // Piklarni aniqlash
//       final meanSig = detrended.reduce((a, b) => a + b) / detrended.length;
//       final stdSig = sqrt(
//         detrended.map((x) => pow(x - meanSig, 2)).reduce((a, b) => a + b) /
//             detrended.length,
//       );

//       final peaks = <double>[];
//       for (int i = 1; i < detrended.length - 1; i++) {
//         if (detrended[i] > detrended[i - 1] &&
//             detrended[i] > detrended[i + 1] &&
//             detrended[i] > meanSig + 0.5 * stdSig) {
//           // dinamik threshold
//           peaks.add(_timestamps[i]);
//         }
//       }

//       // RR intervallar
//       final rr = <double>[];
//       for (int i = 1; i < peaks.length; i++) {
//         final interval = (peaks[i] - peaks[i - 1]) * 1000;
//         if (interval >= 300 && interval <= 1500) rr.add(interval);
//       }

//       if (rr.isNotEmpty) {
//         final bpm = 60000 / rr.reduce((a, b) => a + b) * rr.length;
//         if (bpm.isFinite && mounted) _updateBpm(bpm);

//         if (rr.length > 1) {
//           final meanRR = rr.reduce((a, b) => a + b) / rr.length;
//           final sdnn = sqrt(
//             rr.map((x) => pow(x - meanRR, 2)).reduce((a, b) => a + b) /
//                 rr.length,
//           );
//           final rmssd = sqrt(
//             rr
//                     .skip(1)
//                     .mapIndexed((i, x) => pow(x - rr[i], 2))
//                     .reduce((a, b) => a + b) /
//                 (rr.length - 1),
//           );

//           setState(() {
//             _hrvText =
//                 'HRV: SDNN ${sdnn.toStringAsFixed(1)} ms, RMSSD ${rmssd.toStringAsFixed(1)} ms';
//           });
//         }
//       }
//     }
//   }

//   void _computeFinalBpm() {
//     final localSignal = List<double>.from(_signal);
//     final localTimestamps = List<double>.from(_timestamps);

//     if (localSignal.isEmpty || localTimestamps.length < 5) {
//       setState(() => _bpmText = 'Signal yetarli emas');
//       return;
//     }

//     final duration = localTimestamps.last - localTimestamps.first;
//     if (duration <= 0) {
//       setState(() => _bpmText = 'Signal noto‘g‘ri');
//       return;
//     }

//     final fs = localSignal.length / duration;
//     final detrended = _detrend(localSignal);
//     final filtered = _bandPassFilter(detrended, fs, 0.66, 3.0); // 40–180 BPM
//     final bpm = _fftBpm(filtered, fs);

//     if (bpm != null && bpm.isFinite) {
//       setState(() => _bpmText = '❤️ BPM: ${bpm.toStringAsFixed(0)}');
//     } else {
//       setState(() => _bpmText = 'Signal noto‘g‘ri');
//     }
//   }

//   List<double> _detrend(List<double> x) {
//     final n = x.length;
//     final t = List.generate(n, (i) => i.toDouble());
//     final meanT = t.reduce((a, b) => a + b) / n;
//     final meanX = x.reduce((a, b) => a + b) / n;
//     double num = 0, den = 0;
//     for (int i = 0; i < n; i++) {
//       final dt = t[i] - meanT;
//       num += dt * (x[i] - meanX);
//       den += dt * dt;
//     }
//     final slope = den == 0 ? 0.0 : num / den;
//     final intercept = meanX - slope * meanT;
//     return List.generate(n, (i) => x[i] - (slope * t[i] + intercept));
//   }

//   List<double> _bandPassFilter(
//     List<double> x,
//     double fs,
//     double fLow,
//     double fHigh,
//   ) {
//     final n = x.length;
//     final filtered = List<double>.filled(n, 0.0);
//     if (n == 0) return filtered;
//     final dt = 1 / fs;
//     final rcLow = 1 / (2 * pi * fHigh);
//     final rcHigh = 1 / (2 * pi * fLow);
//     double yLow = x[0], yHigh = x[0];
//     final alphaLow = dt / (rcLow + dt);
//     final alphaHigh = rcHigh / (rcHigh + dt);
//     for (int i = 1; i < n; i++) {
//       yLow += alphaLow * (x[i] - yLow);
//       yHigh = alphaHigh * (yHigh + x[i] - (i > 1 ? x[i - 1] : x[0]));
//       filtered[i] = yLow - yHigh;
//     }
//     return filtered;
//   }

//   double? _fftBpm(List<double> x, double fs) {
//     final n = x.length;
//     if (n < 10) return null;
//     final freq = <double>[];
//     final mag = <double>[];
//     for (int k = 0; k < n ~/ 2; k++) {
//       double re = 0, im = 0;
//       for (int t = 0; t < n; t++) {
//         final angle = 2 * pi * k * t / n;
//         re += x[t] * cos(angle);
//         im -= x[t] * sin(angle);
//       }
//       freq.add(k * fs / n);
//       mag.add(sqrt(re * re + im * im));
//     }
//     double maxMag = 0;
//     double bpmFreq = 0;
//     for (int i = 0; i < freq.length; i++) {
//       final bpmCandidate = freq[i] * 60.0;
//       if (bpmCandidate < 40 || bpmCandidate > 180) continue;
//       if (mag[i] > maxMag) {
//         maxMag = mag[i];
//         bpmFreq = bpmCandidate;
//       }
//     }
//     return bpmFreq > 0 ? bpmFreq : null;
//   }

//   @override
//   Widget build(BuildContext context) {
//     return Scaffold(
//       backgroundColor: Colors.grey[100],
//       body: Center(
//         child: Column(
//           mainAxisAlignment: MainAxisAlignment.center,
//           children: [
//             AnimatedBuilder(
//               animation: _heartController,
//               builder: (context, child) {
//                 return Transform.scale(scale: _heartScale.value, child: child);
//               },
//               child: ClipOval(
//                 child: _controller != null && _controller!.value.isInitialized
//                     ? SizedBox(
//                         height: 150,
//                         width: 150,
//                         child: CameraPreview(_controller!),
//                       )
//                     : const SizedBox(
//                         width: 100,
//                         height: 100,
//                         child: CircularProgressIndicator(),
//                       ),
//               ),
//             ),
//             const SizedBox(height: 30),
//             SizedBox(
//               height: 60,
//               width: 60,
//               child: CircularProgressIndicator(
//                 value: _progress,
//                 strokeWidth: 6,
//                 color: Colors.redAccent,
//                 backgroundColor: Colors.redAccent.withOpacity(0.2),
//               ),
//             ),
//             const SizedBox(height: 20),
//             Text(
//               _bpmText,
//               style: const TextStyle(
//                 fontSize: 48,
//                 fontWeight: FontWeight.bold,
//                 color: Colors.red,
//               ),
//             ),
//             const SizedBox(height: 20),
//             Text(
//               _hrvText,
//               style: const TextStyle(
//                 fontSize: 28,
//                 fontWeight: FontWeight.w500,
//                 color: Colors.blueGrey,
//               ),
//             ),
//             ElevatedButton(
//               onPressed: _isStreaming ? null : _startStream,
//               style: ElevatedButton.styleFrom(
//                 padding: const EdgeInsets.symmetric(
//                   horizontal: 40,
//                   vertical: 15,
//                 ),
//                 shape: RoundedRectangleBorder(
//                   borderRadius: BorderRadius.circular(30),
//                 ),
//                 backgroundColor: Colors.redAccent,
//               ),
//               child: const Text(
//                 "Boshlash",
//                 style: TextStyle(fontSize: 20, color: Colors.white),
//               ),
//             ),
//             const SizedBox(height: 10),
//             ElevatedButton(
//               onPressed: _isStreaming ? _stopStream : null,
//               style: ElevatedButton.styleFrom(
//                 padding: const EdgeInsets.symmetric(
//                   horizontal: 40,
//                   vertical: 15,
//                 ),
//                 shape: RoundedRectangleBorder(
//                   borderRadius: BorderRadius.circular(30),
//                 ),
//                 backgroundColor: Colors.grey,
//               ),
//               child: const Text(
//                 "To‘xtatish",
//                 style: TextStyle(fontSize: 20, color: Colors.white),
//               ),
//             ),
//           ],
//         ),
//       ),
//     );
//   }
// }
