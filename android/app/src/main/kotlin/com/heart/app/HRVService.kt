package com.heart.app 

import android.Manifest
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.core.*
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import java.util.concurrent.Executors
import kotlin.math.sqrt

class HRVService(
    private val previewView: PreviewView,
    private val lifecycleOwner: LifecycleOwner
) {
    private val samples = mutableListOf<Double>()
    private val rrIntervals = mutableListOf<Double>()
    private var camera: Camera? = null
    private var analyzing = false
    private val cameraExecutor = Executors.newSingleThreadExecutor()
    private val TAG = "HRVService"

    fun startMeasurement(callback: (Map<String, Any>) -> Unit) {
        if (analyzing) {
            Log.w(TAG, "Already analyzing")
            return
        }

        // Kamera ruxsatini tekshirish
        if (ContextCompat.checkSelfPermission(
                previewView.context,
                Manifest.permission.CAMERA
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            Log.e(TAG, "Camera permission not granted")
            val errorMap = HashMap<String, Any>()
            errorMap["error"] = "Camera permission required"
            callback(errorMap)
            return
        }

        analyzing = true
        samples.clear()

        val cameraProviderFuture = ProcessCameraProvider.getInstance(previewView.context)
        cameraProviderFuture.addListener({
            try {
                val cameraProvider = cameraProviderFuture.get()

                cameraProvider.unbindAll()

                // Preview
                val preview = Preview.Builder()
                    .build()
                    .also { it.setSurfaceProvider(previewView.surfaceProvider) }

                // ImageAnalysis
                val analysis = ImageAnalysis.Builder()
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_YUV_420_888)
                    .build()

                // FPS hisoblash uchun
                var frameCount = 0
                var startTime = System.currentTimeMillis()
                var msPerSample = 33.33 // default 30 FPS

                analysis.setAnalyzer(cameraExecutor) { image ->
                    try {
                        val redAvg = calculateRedAverage(image)
                        if (redAvg > 0) {
                            samples.add(redAvg)
                            if (samples.size > 600) samples.removeAt(0)
                            if (samples.size % 30 == 0) {
                                Log.d(TAG, "Sample: $redAvg, Total: ${samples.size}, Avg: ${samples.takeLast(30).average()}")
                            }
                        }

                        // FPS aniqlash
                        frameCount++
                        val currentTime = System.currentTimeMillis()
                        if (currentTime - startTime >= 1000) {
                            val fps = frameCount
                            msPerSample = 1000.0 / fps
                            frameCount = 0
                            startTime = currentTime
                            Log.d(TAG, "Actual FPS: $fps, msPerSample: $msPerSample")
                        }

                    } catch (e: Exception) {
                        Log.e(TAG, "Error analyzing image", e)
                    } finally {
                        image.close()
                    }
                }

                val cameraSelector = CameraSelector.DEFAULT_BACK_CAMERA

                camera = cameraProvider.bindToLifecycle(
                    lifecycleOwner,
                    cameraSelector,
                    preview,
                    analysis
                )

                // Torch yoqish
                Handler(Looper.getMainLooper()).postDelayed({
                    camera?.cameraControl?.enableTorch(true)?.addListener({
                        Log.d(TAG, "Torch enabled")
                    }, ContextCompat.getMainExecutor(previewView.context))
                }, 500)

                // 15 soniya o'lchash
                Handler(Looper.getMainLooper()).postDelayed({
                    try {
                        camera?.cameraControl?.enableTorch(false)
                        Log.d(TAG, "=== MEASUREMENT COMPLETE ===")
                        Log.d(TAG, "Total samples collected: ${samples.size}")
                        Log.d(TAG, "Sample range: ${samples.minOrNull()} - ${samples.maxOrNull()}")
                        Log.d(TAG, "Sample average: ${samples.average()}")

                        if (samples.size > 20) {
                            val bpm = calculateBPM(samples, msPerSample)
                            val sdnn = calculateSDNN()
                            val rmssd = calculateRMSSD()

                            Log.d(TAG, "RR Intervals (ms): ${rrIntervals.take(5)}")
                            Log.d(TAG, "Results - BPM: $bpm, SDNN: %.2f ms, RMSSD: %.2f ms".format(sdnn, rmssd))

                            val resultMap = HashMap<String, Any>()
                            resultMap["bpm"] = bpm
                            resultMap["sdnn"] = sdnn
                            resultMap["rmssd"] = rmssd
                            callback(resultMap)
                        } else {
                            Log.w(TAG, "Not enough samples: ${samples.size}")
                            val errorMap = HashMap<String, Any>()
                            errorMap["error"] = "Not enough data"
                            callback(errorMap)
                        }

                        samples.clear()
                        cameraProvider.unbindAll()
                    } catch (e: Exception) {
                        Log.e(TAG, "Error finishing measurement", e)
                        val errorMap = HashMap<String, Any>()
                        errorMap["error"] = e.message ?: "Unknown error"
                        callback(errorMap)
                    } finally {
                        analyzing = false
                    }
                }, 15000)

            } catch (e: Exception) {
                Log.e(TAG, "Error starting camera", e)
                analyzing = false
                val errorMap = HashMap<String, Any>()
                errorMap["error"] = e.message ?: "Camera error"
                callback(errorMap)
            }
        }, ContextCompat.getMainExecutor(previewView.context))
    }

    private fun calculateRedAverage(image: ImageProxy): Double {
        try {
            val planes = image.planes
            if (planes.size < 3) return 0.0

            val yBuffer = planes[0].buffer
            val vBuffer = planes[2].buffer

            val yData = ByteArray(yBuffer.remaining())
            val vData = ByteArray(vBuffer.remaining())

            yBuffer.get(yData)
            vBuffer.get(vData)

            var sum = 0.0
            var count = 0
            val width = image.width
            val height = image.height

            for (y in 0 until height step 3) {
                for (x in 0 until width step 3) {
                    val yIndex = y * width + x
                    val uvIndex = (y / 2) * (width / 2) + (x / 2)
                    if (yIndex < yData.size && uvIndex < vData.size) {
                        val yVal = yData[yIndex].toInt() and 0xFF
                        val vVal = (vData[uvIndex].toInt() and 0xFF) - 128
                        val r = (yVal + 1.370705 * vVal).coerceIn(0.0, 255.0)
                        if (r > 100) { sum += r; count++ }
                    }
                }
            }
            return if (count > 100) sum / count else 0.0
        } catch (e: Exception) {
            Log.e(TAG, "Error calculating red average", e)
            return 0.0
        }
    }

    private fun calculateBPM(samples: List<Double>, msPerSample: Double): Int {
        if (samples.size < 50) return 0
        val mean = samples.average()
        val acSignal = samples.map { it - mean }
        val smoothed = smooth(acSignal, 2)

        val sortedAbs = smoothed.map { kotlin.math.abs(it) }.sorted()
        val median = sortedAbs[sortedAbs.size / 2]
        val thresholdValue = median * 0.5

        val peakIndices = mutableListOf<Int>()
        var lastPeakIndex = -15
        for (i in 2 until smoothed.size - 2) {
            val isPeak = smoothed[i] > smoothed[i - 1] &&
                         smoothed[i] > smoothed[i + 1] &&
                         smoothed[i] > thresholdValue &&
                         i - lastPeakIndex >= 15
            if (isPeak) { peakIndices.add(i); lastPeakIndex = i }
        }

        rrIntervals.clear()
        for (i in 1 until peakIndices.size) {
            val intervalMs = (peakIndices[i] - peakIndices[i - 1]) * msPerSample
            if (intervalMs in 300.0..2000.0) rrIntervals.add(intervalMs)
        }

        val bpm = ((peakIndices.size.toDouble() / 15.0) * 60.0).toInt()
        return bpm.coerceIn(45, 180)
    }

    private fun calculateSDNN(): Double {
        if (rrIntervals.size < 2) return 0.0
        val mean = rrIntervals.average()
        var sumSq = 0.0
        for (rr in rrIntervals) sumSq += (rr - mean).let { it*it }
        val sdnn = sqrt(sumSq / rrIntervals.size)
        Log.d(TAG, "SDNN: mean=$mean, sdnn=$sdnn")
        return sdnn
    }

    private fun calculateRMSSD(): Double {
        if (rrIntervals.size < 2) return 0.0
        var sumSq = 0.0
        for (i in 0 until rrIntervals.size - 1) sumSq += (rrIntervals[i+1] - rrIntervals[i]).let { it*it }
        val rmssd = sqrt(sumSq / (rrIntervals.size - 1))
        Log.d(TAG, "RMSSD: $rmssd")
        return rmssd
    }

    private fun smooth(data: List<Double>, window: Int): List<Double> {
        if (data.size < window) return data
        val smoothed = mutableListOf<Double>()
        for (i in 0..data.size - window) {
            smoothed.add(data.subList(i, i+window).average())
        }
        return smoothed
    }

    fun stopMeasurement() {
        camera?.cameraControl?.enableTorch(false)
        analyzing = false
        samples.clear()
    }

    fun release() {
        cameraExecutor.shutdown()
    }
}