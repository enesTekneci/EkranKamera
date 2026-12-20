import AppKit
import AVFoundation

/// Webcam oturumu. macOS'un Video Efektleri (Portre, Arka Plan, Stüdyo Işığı, Center Stage)
/// sistem tarafından bu oturumun görüntüsüne otomatik uygulanır.
final class CameraController {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera.session")
    private var currentInput: AVCaptureDeviceInput?

    init() {
        session.sessionPreset = .high
    }

    func use(device: AVCaptureDevice?, completion: @escaping () -> Void = {}) {
        queue.async { [self] in
            session.beginConfiguration()
            if let currentInput { session.removeInput(currentInput) }
            currentInput = nil
            if let device, let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                session.addInput(input)
                currentInput = input
            }
            session.commitConfiguration()
            DispatchQueue.main.async(execute: completion)
        }
    }

    func start() { queue.async { [self] in if !session.isRunning { session.startRunning() } } }
    func stop() { queue.async { [self] in if session.isRunning { session.stopRunning() } } }
}

/// Kameranın görüntülendiği, sürüklenebilir ve pinch ile büyütülebilir görünüm.
final class CameraPreviewView: NSView {
    let previewLayer: AVCaptureVideoPreviewLayer
    var onMagnify: ((CGFloat) -> Void)?
    var cornerRadius: CGFloat = 0 { didSet { needsLayout = true } }
    var showBorder = true { didSet { needsLayout = true } }

    init(session: AVCaptureSession) {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        previewLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(previewLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        layer?.cornerRadius = cornerRadius
        layer?.borderWidth = showBorder ? max(2, bounds.width * 0.012) : 0
        layer?.borderColor = NSColor.white.withAlphaComponent(0.9).cgColor
        CATransaction.commit()
    }

    override func magnify(with event: NSEvent) {
        onMagnify?(event.magnification)
    }

    override func mouseDown(with event: NSEvent) {
        // Kenarlıksız pencereyi sürükle
        window?.performDrag(with: event)
    }
}

final class CameraPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Webcam balonunu ekranın üstünde yüzen bir pencere olarak yönetir.
/// Bu pencere ekran kaydına dahil edilir, böylece videoda köşede görünür.
final class CameraOverlay: NSObject {
    let camera = CameraController()
    let panel: CameraPanel
    private let preview: CameraPreviewView
    private var programmaticMove = false

    /// Kullanıcı balonu elle sürüklediğinde çağrılır.
    var onUserMoved: (() -> Void)?
    /// Pinch ile boyut değiştiğinde yeni boyutu bildirir.
    var onUserResized: ((CGFloat) -> Void)?

    private(set) var shape: CameraShape = .circle
    private(set) var size: CGFloat = 240

    override init() {
        panel = CameraPanel(contentRect: NSRect(x: 0, y: 0, width: 240, height: 240),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        preview = CameraPreviewView(session: camera.session)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar  // diğer uygulamaların yüzen pencerelerinin de üstünde kalsın
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = preview
        preview.onMagnify = { [weak self] m in
            guard let self else { return }
            let newSize = min(720, max(100, self.size * (1 + m)))
            self.onUserResized?(newSize)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(didMove),
                                               name: NSWindow.didMoveNotification, object: panel)
    }

    @objc private func didMove() {
        if !programmaticMove { onUserMoved?() }
    }

    var windowID: CGWindowID { CGWindowID(panel.windowNumber) }

    func setDevice(_ device: AVCaptureDevice?, mirrored: Bool) {
        camera.use(device: device) { [weak self] in self?.setMirrored(mirrored) }
    }

    func setMirrored(_ mirrored: Bool) {
        guard let c = preview.previewLayer.connection, c.isVideoMirroringSupported else { return }
        c.automaticallyAdjustsVideoMirroring = false
        c.isVideoMirrored = mirrored
    }

    func setBorder(_ on: Bool) { preview.showBorder = on }

    func show() {
        camera.start()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
        camera.stop()
    }

    /// Şekil, boyut ve konumu uygular. corner == .custom ise mevcut merkez korunur.
    func apply(shape: CameraShape, size: CGFloat, corner: CameraCorner, on screen: NSScreen?) {
        self.shape = shape
        self.size = size
        let fs = shape.frameSize(for: size)
        var frame = panel.frame
        let screen = screen ?? panel.screen ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let m: CGFloat = 24

        switch corner {
        case .topLeft:     frame.origin = CGPoint(x: vf.minX + m, y: vf.maxY - fs.height - m)
        case .topRight:    frame.origin = CGPoint(x: vf.maxX - fs.width - m, y: vf.maxY - fs.height - m)
        case .bottomLeft:  frame.origin = CGPoint(x: vf.minX + m, y: vf.minY + m)
        case .bottomRight: frame.origin = CGPoint(x: vf.maxX - fs.width - m, y: vf.minY + m)
        case .custom:
            // Merkezi sabit tutarak boyutlandır; seçili ekranın dışındaysa o ekrana taşı
            let center = CGPoint(x: frame.midX, y: frame.midY)
            frame.origin = CGPoint(x: center.x - fs.width / 2, y: center.y - fs.height / 2)
            if let screen, !screen.frame.intersects(NSRect(origin: frame.origin, size: fs)) {
                frame.origin = CGPoint(x: vf.maxX - fs.width - m, y: vf.minY + m)
            }
        }
        frame.size = fs
        programmaticMove = true
        panel.setFrame(frame, display: true)
        programmaticMove = false
        preview.cornerRadius = shape.cornerRadius(for: fs)
    }
}
