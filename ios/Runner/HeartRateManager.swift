import Foundation
import AVFoundation
import Flutter

class HeartRateManager: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    
    private var session: AVCaptureSession?
    private var samples: [Double] = []
    private var isMeasuring = false
    var completion: (([String: Double]) -> Void)? // BPM, SDNN, RMSSD
    
    // MARK: Start Measurement
    func startMeasurement(_ result: @escaping ([String: Double]) -> Void) {
        samples.removeAll()
        isMeasuring = true
        completion = result
        session = AVCaptureSession()
        
        // Kamera input
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session!.canAddInput(input) else {
            result(["bpm": 0, "rmssd": 0, "sdnn": 0])
            return
        }
        session?.addInput(input)
        
        // Video output
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: DispatchQueue(label: "videoQueue"))
        session?.addOutput(output)
        
        // Session ishga tushirish
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session?.startRunning()
        }
        
        // 15 sekunddan keyin natijani hisoblash va to‘xtatish
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            self?.stopMeasurement()
        }
    }
    
    // MARK: Stop Measurement
    func stopMeasurement() {
        guard isMeasuring else { return }
        isMeasuring = false
        
        // BPM, SDNN, RMSSD hisoblash
        let bpm = calculateBPM()
        let sdnn = calculateSDNN()
        let rmssd = calculateRMSSD()
        
        // Natijani yuborish
        completion?(["bpm": Double(bpm), "sdnn": sdnn, "rmssd": rmssd])
        
        // Sessionni o‘chirish
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session?.stopRunning()
            self?.session = nil
            self?.samples.removeAll()
        }
    }
    
    // MARK: Capture output
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard isMeasuring else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }
        let buffer = baseAddress.assumingMemoryBound(to: UInt8.self)
        let count = width * height * 4
        if count == 0 { return }
        
        var redSum = 0
        for i in stride(from: 2, to: count, by: 4) { // R kanal
            redSum += Int(buffer[i])
        }
        let redAvg = Double(redSum) / Double(width * height)
        samples.append(redAvg)
    }
    
    // MARK: Signal processing
    private func calculateBPM() -> Int {
        guard samples.count > 3 else { return 0 }
        let smoothed = smooth(samples, window: 3)
        var peaks = 0
        let threshold = (smoothed.max() ?? 0) * 0.5
        for i in 1..<smoothed.count-1 {
            if smoothed[i] > smoothed[i-1] &&
               smoothed[i] > smoothed[i+1] &&
               smoothed[i] > threshold {
                peaks += 1
            }
        }
        let durationSec = 15.0 // 15 sekundlik o‘lchov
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
        var diffs = [Double]()
        for i in 1..<samples.count {
            let diff = samples[i] - samples[i-1]
            diffs.append(diff * diff)
        }
        return sqrt(diffs.reduce(0, +) / Double(diffs.count))
    }
    
    private func smooth(_ data: [Double], window: Int) -> [Double] {
        guard data.count >= window else { return data }
        var smoothed = [Double]()
        for i in 0..<(data.count - window + 1) {
            let avg = data[i..<i+window].reduce(0, +) / Double(window)
            smoothed.append(avg)
        }
        return smoothed
    }
}
