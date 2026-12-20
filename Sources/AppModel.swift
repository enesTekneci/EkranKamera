import SwiftUI
import AppKit
import AVFoundation
import ScreenCaptureKit

@MainActor
final class AppModel: ObservableObject {
    // MARK: Cihazlar
    @Published var displays: [SCDisplay] = []
    @Published var cameras: [AVCaptureDevice] = []
    @Published var microphones: [AVCaptureDevice] = []

    // MARK: Seçimler
    @Published var selectedDisplayID: CGDirectDisplayID? { didSet { displayChanged() } }
    @Published var selectedCameraID: String? { didSet { Prefs.set(selectedCameraID, "camera"); cameraDeviceChanged() } }
    @Published var selectedMicID: String? { didSet { Prefs.set(selectedMicID, "mic"); micChanged() } }

    @Published var cameraEnabled = Prefs.bool("cameraEnabled", true) { didSet { Prefs.set(cameraEnabled, "cameraEnabled"); cameraVisibilityChanged() } }
    @Published var micEnabled = Prefs.bool("micEnabled", true) { didSet { Prefs.set(micEnabled, "micEnabled"); micChanged() } }
    @Published var systemAudio = Prefs.bool("systemAudio", false) { didSet { Prefs.set(systemAudio, "systemAudio") } }

    @Published var shape = CameraShape(rawValue: Prefs.string("shape") ?? "") ?? .circle { didSet { Prefs.set(shape.rawValue, "shape"); layoutOverlay() } }
    @Published var size = Prefs.double("size", 240) { didSet { Prefs.set(size, "size"); layoutOverlay() } }
    @Published var corner = CameraCorner(rawValue: Prefs.string("corner") ?? "") ?? .bottomRight { didSet { Prefs.set(corner.rawValue, "corner"); layoutOverlay() } }
    @Published var mirrored = Prefs.bool("mirrored", true) { didSet { Prefs.set(mirrored, "mirrored"); overlay.setMirrored(mirrored) } }
    @Published var border = Prefs.bool("border", true) { didSet { Prefs.set(border, "border"); overlay.setBorder(border) } }

    @Published var fps = Int(Prefs.double("fps", 30)) { didSet { Prefs.set(fps, "fps") } }
    @Published var showCursor = Prefs.bool("cursor", true) { didSet { Prefs.set(showCursor, "cursor") } }
    @Published var resolution = ResolutionOption(rawValue: Prefs.string("resolution") ?? "") ?? .native { didSet { Prefs.set(resolution.rawValue, "resolution") } }
    @Published var codec = CodecOption(rawValue: Prefs.string("codec") ?? "") ?? .h264 { didSet { Prefs.set(codec.rawValue, "codec") } }
    @Published var countdownEnabled = Prefs.bool("countdown", true) { didSet { Prefs.set(countdownEnabled, "countdown") } }
    @Published var outputFolder: URL = {
        if let p = Prefs.string("folder") { return URL(fileURLWithPath: p) }
        return FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("EkranKamera")
    }() { didSet { Prefs.set(outputFolder.path, "folder") } }

    // MARK: Durum
    @Published var isRecording = false
    @Published var isBusy = false
    @Published var countdown: Int?
    @Published var elapsed: TimeInterval = 0
    @Published var micLevel: Float = 0
    @Published var lastFile: URL?
    @Published var message: String?
    @Published var screenPermissionMissing = false
    @Published var screenErrorDetail: String?
    @Published var effects: [String] = []

    let overlay = CameraOverlay()
    private let recorder = Recorder()
    private let mic = MicMonitor()
    private var startDate: Date?
    private var tickTimer: Timer?
    private var statusItem: NSStatusItem?

    init() {
        overlay.onUserMoved = { [weak self] in
            guard let self, self.corner != .custom else { return }
            self.corner = .custom
        }
        overlay.onUserResized = { [weak self] s in self?.size = Double(s.rounded()) }
        recorder.onFinish = { [weak self] url, error in self?.recordingFinished(url: url, error: error) }

        for n in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshDevices() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.refreshDisplays() }
        }

        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    // MARK: Başlangıç
    func bootstrap() async {
        _ = await AVCaptureDevice.requestAccess(for: .video)
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        refreshDevices()
        await refreshDisplays()
        overlay.setBorder(border)
        cameraVisibilityChanged()
        micChanged()
    }

    func refreshDevices() {
        cameras = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified).devices
        microphones = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices

        if selectedCameraID == nil || !cameras.contains(where: { $0.uniqueID == selectedCameraID }) {
            let saved = Prefs.string("camera")
            selectedCameraID = cameras.first(where: { $0.uniqueID == saved })?.uniqueID
                ?? AVCaptureDevice.default(for: .video)?.uniqueID ?? cameras.first?.uniqueID
        }
        if selectedMicID == nil || !microphones.contains(where: { $0.uniqueID == selectedMicID }) {
            let saved = Prefs.string("mic")
            selectedMicID = microphones.first(where: { $0.uniqueID == saved })?.uniqueID
                ?? AVCaptureDevice.default(for: .audio)?.uniqueID ?? microphones.first?.uniqueID
        }
    }

    func refreshDisplays() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            displays = content.displays
            screenPermissionMissing = false
            if selectedDisplayID == nil || !displays.contains(where: { $0.displayID == selectedDisplayID }) {
                let mainID = NSScreen.main.flatMap(Self.displayID(of:))
                selectedDisplayID = displays.first(where: { $0.displayID == mainID })?.displayID ?? displays.first?.displayID
            }
        } catch {
            let ns = error as NSError
            screenErrorDetail = "\(ns.domain) \(ns.code): \(ns.localizedDescription) · preflight=\(CGPreflightScreenCaptureAccess())"
            screenPermissionMissing = true
        }
    }

    // MARK: Yardımcılar
    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    func screen(for id: CGDirectDisplayID?) -> NSScreen? {
        guard let id else { return nil }
        return NSScreen.screens.first { Self.displayID(of: $0) == id }
    }

    func displayName(_ d: SCDisplay) -> String {
        let name = screen(for: d.displayID)?.localizedName ?? "Ekran \(d.displayID)"
        return "\(name) — \(d.width)×\(d.height)"
    }

    var selectedCamera: AVCaptureDevice? { cameras.first { $0.uniqueID == selectedCameraID } }
    var selectedMic: AVCaptureDevice? { microphones.first { $0.uniqueID == selectedMicID } }

    // MARK: Değişiklik tepkileri
    private func displayChanged() {
        if corner == .custom { corner = .bottomRight } else { layoutOverlay() }
    }

    private func layoutOverlay() {
        overlay.apply(shape: shape, size: CGFloat(size), corner: corner, on: screen(for: selectedDisplayID))
    }

    private func cameraDeviceChanged() {
        overlay.setDevice(cameraEnabled ? selectedCamera : nil, mirrored: mirrored)
    }

    private func cameraVisibilityChanged() {
        if cameraEnabled {
            overlay.setDevice(selectedCamera, mirrored: mirrored)
            layoutOverlay()
            overlay.show()
        } else {
            overlay.hide()
            overlay.setDevice(nil, mirrored: mirrored)
        }
    }

    private func micChanged() {
        mic.use(device: micEnabled ? selectedMic : nil)
        if !micEnabled { micLevel = 0 }
    }

    func openVideoEffects() {
        if !cameraEnabled { cameraEnabled = true }
        AVCaptureDevice.showSystemUserInterface(.videoEffects)
    }

    func openSoundSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension?input")!)
    }

    func openScreenPermissionSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.directoryURL = outputFolder
        p.prompt = "Seç"
        if p.runModal() == .OK, let u = p.url { outputFolder = u }
    }

    private func tick() {
        micLevel = micEnabled ? mic.level : 0
        if let startDate, isRecording {
            elapsed = Date().timeIntervalSince(startDate)
            statusItem?.button?.title = " ● " + Self.format(elapsed)
        }
        // Video efekt durumunu yaklaşık saniyede bir güncelle
        if Int(Date().timeIntervalSince1970 * 10) % 10 == 0 {
            var e: [String] = []
            if AVCaptureDevice.isBackgroundReplacementEnabled { e.append("Arka plan") }
            if AVCaptureDevice.isPortraitEffectEnabled { e.append("Portre") }
            if AVCaptureDevice.isStudioLightEnabled { e.append("Stüdyo ışığı") }
            if AVCaptureDevice.isCenterStageEnabled { e.append("Center Stage") }
            if e != effects { effects = e }
        }
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
                         : String(format: "%02d:%02d", s / 60, s % 60)
    }

    // MARK: Kayıt
    func toggleRecording() {
        if isRecording { stopRecording() }
        else if countdown != nil { countdown = nil }  // geri sayımı iptal
        else { beginWithCountdown() }
    }

    private func beginWithCountdown() {
        message = nil
        guard countdownEnabled else { Task { await startRecording() }; return }
        countdown = 3
        func step() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, let c = self.countdown else { return }
                if c <= 1 { self.countdown = nil; Task { await self.startRecording() } }
                else { self.countdown = c - 1; step() }
            }
        }
        step()
    }

    private func startRecording() async {
        guard !isRecording, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == selectedDisplayID }) ?? content.displays.first else {
                message = "Kaydedilecek ekran bulunamadı."; return
            }
            // Bu uygulamanın kontrol penceresini gizle, webcam balonunu kayda dahil et
            let pid = ProcessInfo.processInfo.processIdentifier
            let camID = overlay.windowID
            let excluded = content.windows.filter {
                $0.owningApplication?.processID == pid && $0.windowID != camID
            }
            let filter = SCContentFilter(display: display, excludingWindows: excluded)

            let cfg = SCStreamConfiguration()
            let info = SCShareableContent.info(for: filter)
            var w = Double(info.contentRect.width) * Double(info.pointPixelScale)
            var h = Double(info.contentRect.height) * Double(info.pointPixelScale)
            if let maxH = resolution.maxHeight, h > Double(maxH) {
                w = w * Double(maxH) / h; h = Double(maxH)
            }
            // H.264 donanım kodlayıcı sınırı
            let maxW: Double = codec == .h264 ? 4096 : 8192
            if w > maxW { h = h * maxW / w; w = maxW }
            cfg.width = Int(w / 2) * 2
            cfg.height = Int(h / 2) * 2
            cfg.scalesToFit = true
            cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
            cfg.queueDepth = 6
            cfg.showsCursor = showCursor
            cfg.capturesAudio = systemAudio
            cfg.excludesCurrentProcessAudio = true
            cfg.sampleRate = 48_000
            cfg.channelCount = 2
            cfg.captureMicrophone = micEnabled && selectedMic != nil
            if cfg.captureMicrophone { cfg.microphoneCaptureDeviceID = selectedMic?.uniqueID }

            try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let url = outputFolder.appendingPathComponent("Kayıt \(df.string(from: Date())).mp4")

            try await recorder.start(filter: filter, config: cfg, url: url, codec: codec.avCodec)
            isRecording = true
            startDate = Date()
            elapsed = 0
            installStatusItem()
        } catch {
            message = "Kayıt başlatılamadı: \(error.localizedDescription)"
            if (error as NSError).domain == SCStreamErrorDomain { screenPermissionMissing = true }
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        isBusy = true
        Task { await recorder.stop() }
    }

    private func recordingFinished(url: URL?, error: Error?) {
        isRecording = false
        isBusy = false
        startDate = nil
        removeStatusItem()
        if let url {
            lastFile = url
            message = "Kaydedildi: \(url.lastPathComponent)"
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else if let error {
            message = "Kayıt hatası: \(error.localizedDescription)"
        }
    }

    // MARK: Menü çubuğu (kayıt sırasında durdurma düğmesi)
    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = " ● 00:00"
        item.button?.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "Kaydı durdur")
        item.button?.imagePosition = .imageLeading
        item.button?.contentTintColor = .systemRed
        item.button?.toolTip = "Kaydı durdurmak için tıkla"
        item.button?.target = StatusTarget.shared
        item.button?.action = #selector(StatusTarget.stop)
        StatusTarget.shared.model = self
        statusItem = item
    }

    private func removeStatusItem() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }
}

final class StatusTarget: NSObject {
    static let shared = StatusTarget()
    weak var model: AppModel?
    @MainActor @objc func stop() { model?.stopRecording() }
}
