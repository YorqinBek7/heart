package com.heart.app

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Bundle
import android.util.Log
import android.widget.FrameLayout
import android.widget.Toast
import android.view.View
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import androidx.camera.view.PreviewView
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.heart.app"
    private val CAMERA_PERMISSION_CODE = 101
    private lateinit var methodChannel: MethodChannel
    private val TAG = "MainActivity"
    
    // Global PreviewView va HRVService
    companion object {
        var currentPreviewView: PreviewView? = null
        var currentHRVService: HRVService? = null
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Log.d(TAG, "onCreate called")
        
        // Kamera permission tekshirish
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA)
            != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.CAMERA),
                CAMERA_PERMISSION_CODE
            )
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == CAMERA_PERMISSION_CODE) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                Log.d(TAG, "Camera permission granted")
                Toast.makeText(this, "Camera permission granted", Toast.LENGTH_SHORT).show()
            } else {
                Log.e(TAG, "Camera permission denied")
                Toast.makeText(this, "Camera permission required", Toast.LENGTH_SHORT).show()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Log.d(TAG, "configureFlutterEngine called")

        // PlatformView ro'yxatga olish
        flutterEngine.platformViewsController
            .registry
            .registerViewFactory("HeartRatePreview", HeartRatePreviewFactory(this))

        // MethodChannel sozlash
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel.setMethodCallHandler { call, result ->
            Log.d(TAG, "Method called: ${call.method}")
            
            when (call.method) {
                "startMeasurement" -> {
                    // PreviewView mavjudligini tekshirish
                    if (currentPreviewView == null) {
                        Log.e(TAG, "PreviewView not initialized")
                        result.error("ERROR", "Camera preview not ready", null)
                        return@setMethodCallHandler
                    }

                    // Kamera ruxsatini tekshirish
                    if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA)
                        != PackageManager.PERMISSION_GRANTED
                    ) {
                        Log.e(TAG, "Camera permission not granted")
                        result.error("PERMISSION", "Camera permission not granted", null)
                        return@setMethodCallHandler
                    }

                    try {
                        // HRVService yaratish yoki qayta ishlatish
                        if (currentHRVService == null) {
                            currentHRVService = HRVService(currentPreviewView!!, this)
                        }

                        Log.d(TAG, "Starting measurement...")
                        currentHRVService?.startMeasurement { res ->
                            Log.d(TAG, "Measurement result: $res")
                            
                            runOnUiThread {
                                if (res.containsKey("error")) {
                                    methodChannel.invokeMethod("onError", res)
                                } else {
                                    methodChannel.invokeMethod("updateHeartRate", res)
                                }
                            }
                        }
                        result.success(null)
                        
                    } catch (e: Exception) {
                        Log.e(TAG, "Error starting measurement", e)
                        result.error("ERROR", e.message, null)
                    }
                }
                
                "stopMeasurement" -> {
                    try {
                        currentHRVService?.stopMeasurement()
                        result.success(null)
                    } catch (e: Exception) {
                        Log.e(TAG, "Error stopping measurement", e)
                        result.error("ERROR", e.message, null)
                    }
                }
                
                "checkPermission" -> {
                    val hasPermission = ContextCompat.checkSelfPermission(
                        this, 
                        Manifest.permission.CAMERA
                    ) == PackageManager.PERMISSION_GRANTED
                    result.success(hasPermission)
                }
                
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        currentHRVService?.release()
        currentHRVService = null
        currentPreviewView = null
    }
}

// PlatformView Factory
class HeartRatePreviewFactory(
    private val lifecycleOwner: LifecycleOwner
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    private val TAG = "HeartRatePreviewFactory"
    
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        Log.d(TAG, "Creating HeartRatePreview with viewId: $viewId")
        return HeartRatePreview(context, lifecycleOwner)
    }
}

// PlatformView
class HeartRatePreview(
    context: Context,
    private val lifecycleOwner: LifecycleOwner
) : PlatformView {
    private val TAG = "HeartRatePreview"
    private val previewView = PreviewView(context)
    private val container = FrameLayout(context)

    init {
        Log.d(TAG, "HeartRatePreview initialized")
        
        previewView.layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT
        )
        previewView.implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        
        container.addView(previewView)
        
        // Global PreviewView ni saqlash
        MainActivity.currentPreviewView = previewView
        Log.d(TAG, "PreviewView saved to MainActivity.currentPreviewView")
    }

    override fun getView(): View {
        Log.d(TAG, "getView() called")
        return container
    }

    override fun dispose() {
        Log.d(TAG, "dispose() called")
        MainActivity.currentPreviewView = null
    }
}