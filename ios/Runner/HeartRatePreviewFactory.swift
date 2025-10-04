import UIKit
import Flutter

class HeartRatePreviewFactory: NSObject, FlutterPlatformViewFactory {
    private var messenger: FlutterBinaryMessenger

    init(messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
        super.init()
    }

    func create(
        withFrame frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?
    ) -> FlutterPlatformView {
        // HeartRatePreview klassining mos init chaqiriladi
        let preview = HeartRatePreview(frame, viewId: viewId, messenger: messenger)
        return preview
    }

    
}
