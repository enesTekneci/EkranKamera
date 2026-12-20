import Foundation
import AVFoundation
import ScreenCaptureKit

/// ScreenCaptureKit ile seçili ekranı (webcam balonu dahil) ve mikrofonu doğrudan MP4'e yazar.
final class Recorder: NSObject, SCStreamDelegate, SCStreamOutput, SCRecordingOutputDelegate {
    private var stream: SCStream?
    private var recordingOutput: SCRecordingOutput?
    private let sampleQueue = DispatchQueue(label: "recorder.samples")
    private var outputURL: URL?
    private var finished = false

    /// Kayıt bitince (başarılı: url, hata: error) ana iş parçacığında çağrılır.
    var onFinish: ((URL?, Error?) -> Void)?

    func start(filter: SCContentFilter, config: SCStreamConfiguration,
               url: URL, codec: AVVideoCodecType) async throws {
        finished = false
        outputURL = url

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
        if config.capturesAudio {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
        }
        if config.captureMicrophone {
            try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: sampleQueue)
        }

        let rc = SCRecordingOutputConfiguration()
        rc.outputURL = url
        rc.outputFileType = .mp4
        if rc.availableVideoCodecTypes.contains(codec) { rc.videoCodecType = codec }
        let ro = SCRecordingOutput(configuration: rc, delegate: self)
        try stream.addRecordingOutput(ro)

        self.stream = stream
        self.recordingOutput = ro
        try await stream.startCapture()
    }

    func stop() async {
        guard let stream else { return }
        do { try await stream.stopCapture() } catch { /* zaten durmuş olabilir */ }
        // Teslim çağrısı gelmezse güvenlik ağı
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        finish(error: nil)
    }

    private func finish(error: Error?) {
        DispatchQueue.main.async { [self] in
            guard !finished else { return }
            finished = true
            stream = nil
            recordingOutput = nil
            let url = outputURL
            let exists = url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            onFinish?(exists ? url : nil, exists ? nil : error)
        }
    }

    // MARK: SCStreamOutput — kareler SCRecordingOutput tarafından yazılıyor, burada bir şey yapmıyoruz.
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {}

    // MARK: SCStreamDelegate
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        // Kullanıcı menü çubuğundaki sistem göstergesinden durdurmuş olabilir
        finish(error: error)
    }

    // MARK: SCRecordingOutputDelegate
    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        finish(error: nil)
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        finish(error: error)
    }
}

/// Kayıt öncesi/sırası mikrofon seviyesini göstermek için hafif bir ölçer.
final class MicMonitor: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let output = AVCaptureAudioDataOutput()
    private let queue = DispatchQueue(label: "mic.monitor")
    private var input: AVCaptureDeviceInput?

    override init() {
        super.init()
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
    }

    func use(device: AVCaptureDevice?) {
        queue.async { [self] in
            session.beginConfiguration()
            if let input { session.removeInput(input) }
            input = nil
            if let device, let i = try? AVCaptureDeviceInput(device: device), session.canAddInput(i) {
                session.addInput(i)
                input = i
            }
            session.commitConfiguration()
            if input != nil { if !session.isRunning { session.startRunning() } }
            else if session.isRunning { session.stopRunning() }
        }
    }

    func stop() { queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    /// 0...1 arası seviye
    var level: Float {
        guard let ch = output.connections.first?.audioChannels.first else { return 0 }
        let db = ch.averagePowerLevel // yaklaşık -60...0 dB
        return max(0, min(1, (db + 55) / 55))
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {}
}
