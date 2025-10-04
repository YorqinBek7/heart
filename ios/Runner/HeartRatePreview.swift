import UIKit
import AVFoundation
import Flutter

protocol HeartRatePreviewDelegate: AnyObject {
    func didUpdateHeartRate(data: [String: Double])
}

class HeartRatePreview: NSObject, FlutterPlatformView, AVCaptureVideoDataOutputSampleBufferDelegate {

    private var previewView: ResizablePreviewView
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var session: AVCaptureSession?
    private var samples: [Double] = []
    private var isMeasuring = false

    weak var delegate: HeartRatePreviewDelegate?

    init(_ frame: CGRect, viewId: Int64, messenger: FlutterBinaryMessenger) {
        previewView = ResizablePreviewView(frame: frame)
        super.init()
        setupCamera()
    }

    func view() -> UIView { return previewView }

   private func setupCamera() {
    session = AVCaptureSession()
    session?.sessionPreset = .high

    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
          let input = try? AVCaptureDeviceInput(device: device),
          session!.canAddInput(input) else { return }
    session!.addInput(input)

    let output = AVCaptureVideoDataOutput()
    output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    output.setSampleBufferDelegate(self, queue: DispatchQueue(label: "videoQueue"))
    session!.addOutput(output)

    // Preview layer yaratish
    previewLayer = AVCaptureVideoPreviewLayer(session: session!)
    previewLayer?.videoGravity = .resizeAspectFill
    previewView.layer.addSublayer(previewLayer!)
    previewView.previewLayer = previewLayer

    // Torchni o‘chirish
    if device.hasTorch {
        try? device.lockForConfiguration()
        device.torchMode = .off
        device.unlockForConfiguration()
    }

    // Sessionni ishga tushirishni main queue da chaqirish
    DispatchQueue.main.async {
        self.previewLayer?.frame = self.previewView.bounds
        self.session?.startRunning()
    }
}

// Layout o‘zgarganda layerni frame bilan update qilish
class ResizablePreviewView: UIView {
    var previewLayer: AVCaptureVideoPreviewLayer?
    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
}

// private func setupCamera() {
//     session = AVCaptureSession()
//     session?.sessionPreset = .high

//     guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
//           let input = try? AVCaptureDeviceInput(device: device),
//           session!.canAddInput(input) else { return }
//     session!.addInput(input)

//     let output = AVCaptureVideoDataOutput()
//     output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
//     output.setSampleBufferDelegate(self, queue: DispatchQueue(label: "videoQueue"))
//     session!.addOutput(output)

//     previewLayer = AVCaptureVideoPreviewLayer(session: session!)
//     previewLayer?.videoGravity = .resizeAspectFill
//     previewLayer?.frame = previewView.bounds
//     previewView.layer.addSublayer(previewLayer!)
//     previewView.previewLayer = previewLayer

//     // Torchni o‘chirish
//     if device.hasTorch {
//         try? device.lockForConfiguration()
//         device.torchMode = .off
//         device.unlockForConfiguration()
//     }

//     // Sessionni ishga tushirish
//     DispatchQueue.global(qos: .userInitiated).async {
//         self.session?.startRunning()
//         print("Session running: \(self.session?.isRunning ?? false)")
//     }
// }

  func startMeasurement() {
    guard !isMeasuring else { return }
    isMeasuring = true
    samples.removeAll()

    // Sessionni background queue da ishga tushirish
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        guard let self = self else { return }
        self.session?.startRunning() // Kamera ishga tushadi

        // Torchni main queue da yoqish
        DispatchQueue.main.async {
            self.setTorch(on: true)
        }
    }

    // 15 soniyadan keyin measurementni to‘xtatish
    DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
        self?.stopMeasurement()
    }
}


func setTorch(on: Bool) {
    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
          device.hasTorch else { return }
    do {
        try device.lockForConfiguration()
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    } catch {
        print("Torch error: \(error)")
    }
}


   func stopMeasurement() {
    guard isMeasuring else { return }
    isMeasuring = false

    // BPM, SDNN, RMSSD hisoblash
    let bpm = calculateBPM()
    let sdnn = calculateSDNN()
    let rmssd = calculateRMSSD()

    // Natijani delegate orqali yuborish
    DispatchQueue.main.async { [weak self] in
        self?.delegate?.didUpdateHeartRate(data: ["bpm": Double(bpm),
                                                  "sdnn": sdnn,
                                                  "rmssd": rmssd])
    }

    // Torchni o‘chirish va sessionni to‘xtatish
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        self?.setTorch(on: false)
        self?.session?.stopRunning()
    }

    samples.removeAll()
}


    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard isMeasuring,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }

        let buffer = baseAddress.assumingMemoryBound(to: UInt8.self)
        let count = width * height * 4
        if count == 0 { return }

        var redSum = 0
        for i in stride(from: 2, to: count, by: 4) {
            redSum += Int(buffer[i])
        }

        let redAvg = Double(redSum) / Double(width * height)
        samples.append(redAvg)
    }

    // MARK: - Signal processing
    private func calculateBPM() -> Int {
        guard samples.count > 3 else { return 0 }
        let smoothSamples = movingAverage(samples, window: 3)
        var peaks = 0
        let threshold = (smoothSamples.max() ?? 0) * 0.5

        for i in 1..<smoothSamples.count-1 {
            if smoothSamples[i] > smoothSamples[i-1] &&
               smoothSamples[i] > smoothSamples[i+1] &&
               smoothSamples[i] > threshold {
                peaks += 1
            }
        }

        let durationSec = 15.0
        return max(Int(Double(peaks) * 60.0 / durationSec), 0)
    }

    private func calculateSDNN() -> Double {
        guard samples.count > 1 else { return 0 }
        let mean = samples.reduce(0, +) / Double(samples.count)
        let sumSq = samples.map { ($0 - mean) * ($0 - mean) }.reduce(0, +)
        return sqrt(sumSq / Double(samples.count - 1))
    }

    private func calculateRMSSD() -> Double {
        guard samples.count > 1 else { return 0 }
        var diffSquares = [Double]()
        for i in 1..<samples.count {
            let diff = samples[i] - samples[i-1]
            diffSquares.append(diff * diff)
        }
        return sqrt(diffSquares.reduce(0, +) / Double(diffSquares.count))
    }

    private func movingAverage(_ data: [Double], window: Int) -> [Double] {
        guard data.count >= window else { return data }
        var smoothed = [Double]()
        for i in 0..<(data.count - window + 1) {
            let avg = data[i..<i+window].reduce(0, +) / Double(window)
            smoothed.append(avg)
        }
        return smoothed
    }
}

class ResizablePreviewView: UIView {
    var previewLayer: AVCaptureVideoPreviewLayer?
    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
}

