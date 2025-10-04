import UIKit
import Flutter
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate, HeartRatePreviewDelegate {

    var hrPreview: HeartRatePreview?
    var hrChannel: FlutterMethodChannel?

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {

        guard let controller = window?.rootViewController as? FlutterViewController else {
            return super.application(application, didFinishLaunchingWithOptions: launchOptions)
        }

        // PlatformView factory
        let factory = HeartRatePreviewFactory(messenger: controller.binaryMessenger)
        registrar(forPlugin: "HeartRatePreview")?.register(factory, withId: "HeartRatePreview")

        // MethodChannel ni bir marta yaratish
        hrChannel = FlutterMethodChannel(name: "com.heart.app", binaryMessenger: controller.binaryMessenger)

        hrChannel?.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { return }

            switch call.method {
            case "startMeasurement":
                if self.hrPreview == nil {
                    // Frame faqat placeholder, PlatformView orqali ko‘rinadi
                    self.hrPreview = HeartRatePreview(.zero, viewId: 0, messenger: controller.binaryMessenger)
                    self.hrPreview?.delegate = self
                }
                self.hrPreview?.startMeasurement()
                result(nil)

            case "stopMeasurement":
                self.hrPreview?.stopMeasurement()
                result(nil)

            default:
                result(FlutterMethodNotImplemented)
            }
        }

        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    // HeartRatePreviewDelegate
    func didUpdateHeartRate(data: [String : Double]) {
        // MethodChannel orqali Flutter-ga yuborish
        hrChannel?.invokeMethod("updateHeartRate", arguments: data)
    }
}
