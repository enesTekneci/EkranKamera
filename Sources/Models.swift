import Foundation
import AVFoundation

enum CameraShape: String, CaseIterable, Identifiable {
    case circle = "Daire"
    case roundedSquare = "Kare"
    case rectangle = "Dikdörtgen"
    var id: String { rawValue }

    /// Pencere boyutu: genişlik = size, yükseklik şekle göre.
    func frameSize(for size: CGFloat) -> CGSize {
        switch self {
        case .circle, .roundedSquare: return CGSize(width: size, height: size)
        case .rectangle: return CGSize(width: size, height: (size * 9 / 16).rounded())
        }
    }

    func cornerRadius(for frame: CGSize) -> CGFloat {
        switch self {
        case .circle: return min(frame.width, frame.height) / 2
        case .roundedSquare: return min(frame.width, frame.height) * 0.14
        case .rectangle: return min(frame.width, frame.height) * 0.10
        }
    }
}

enum CameraCorner: String, CaseIterable, Identifiable {
    case topLeft = "Sol üst"
    case topRight = "Sağ üst"
    case bottomLeft = "Sol alt"
    case bottomRight = "Sağ alt"
    case custom = "Serbest"
    var id: String { rawValue }
}

enum ResolutionOption: String, CaseIterable, Identifiable {
    case native = "Doğal (Retina)"
    case p1440 = "1440p"
    case p1080 = "1080p"
    case p720 = "720p"
    var id: String { rawValue }

    var maxHeight: Int? {
        switch self {
        case .native: return nil
        case .p1440: return 1440
        case .p1080: return 1080
        case .p720: return 720
        }
    }
}

enum CodecOption: String, CaseIterable, Identifiable {
    case h264 = "H.264 (en uyumlu)"
    case hevc = "HEVC (daha küçük dosya)"
    var id: String { rawValue }

    var avCodec: AVVideoCodecType { self == .h264 ? .h264 : .hevc }
}

/// Basit UserDefaults yardımcıları
enum Prefs {
    static let d = UserDefaults.standard
    static func string(_ k: String) -> String? { d.string(forKey: k) }
    static func double(_ k: String, _ def: Double) -> Double { d.object(forKey: k) == nil ? def : d.double(forKey: k) }
    static func bool(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) == nil ? def : d.bool(forKey: k) }
    static func set(_ v: Any?, _ k: String) { d.set(v, forKey: k) }
}
