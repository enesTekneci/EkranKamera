import SwiftUI
import AppKit
import AVFoundation

@main
struct EkranKameraApp: App {
    @StateObject private var model = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Ekran + Kamera Kaydedici", id: "main") {
            ContentView()
                .environmentObject(model)
                .task { await model.bootstrap() }
        }
        .defaultSize(width: 540, height: 860)
        .windowResizability(.contentMinSize)
        .commands {
            CommandMenu("Kayıt") {
                Button(model.isRecording ? "Kaydı Durdur" : "Kaydı Başlat") { model.toggleRecording() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct ContentView: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if m.screenPermissionMissing { permissionBanner }

            Form {
                Section("Ekran") {
                    Picker("Kaydedilecek ekran", selection: $m.selectedDisplayID) {
                        ForEach(m.displays, id: \.displayID) { d in
                            Text(m.displayName(d)).tag(Optional(d.displayID))
                        }
                    }
                    Picker("Çözünürlük", selection: $m.resolution) {
                        ForEach(ResolutionOption.allCases) { Text($0.rawValue).tag($0) }
                    }
                    HStack {
                        Picker("Kare hızı", selection: $m.fps) {
                            Text("30 fps").tag(30); Text("60 fps").tag(60)
                        }
                        .pickerStyle(.segmented)
                    }
                    Picker("Kodek", selection: $m.codec) {
                        ForEach(CodecOption.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Toggle("İmleci göster", isOn: $m.showCursor)
                }

                Section("Webcam") {
                    Toggle("Webcam'i göster", isOn: $m.cameraEnabled)
                    Picker("Kamera", selection: $m.selectedCameraID) {
                        ForEach(m.cameras, id: \.uniqueID) { Text($0.localizedName).tag(Optional($0.uniqueID)) }
                    }
                    .disabled(!m.cameraEnabled)
                    HStack {
                        Button {
                            m.openVideoEffects()
                        } label: {
                            Label("Arka Plan ve Video Efektleri…", systemImage: "person.crop.rectangle.badge.plus")
                        }
                        Spacer()
                        if !m.effects.isEmpty {
                            Text(m.effects.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(!m.cameraEnabled)
                    Picker("Şekil", selection: $m.shape) {
                        ForEach(CameraShape.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("Boyut") {
                        HStack {
                            Slider(value: $m.size, in: 100...720, step: 10)
                            Text("\(Int(m.size)) pt").monospacedDigit().frame(width: 52, alignment: .trailing)
                        }
                    }
                    Picker("Konum", selection: $m.corner) {
                        ForEach(CameraCorner.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text("Balonu ekranda sürükleyerek serbest konumlandırabilir, trackpad'de iki parmakla büyütüp küçültebilirsin.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Toggle("Aynala", isOn: $m.mirrored)
                        Toggle("Beyaz çerçeve", isOn: $m.border)
                    }
                }

                Section("Ses") {
                    Toggle("Mikrofonu kaydet", isOn: $m.micEnabled)
                    Picker("Mikrofon", selection: $m.selectedMicID) {
                        ForEach(m.microphones, id: \.uniqueID) { Text($0.localizedName).tag(Optional($0.uniqueID)) }
                    }
                    .disabled(!m.micEnabled || m.isRecording)
                    LabeledContent("Seviye") {
                        HStack {
                            LevelMeter(level: m.micLevel)
                            Button("Giriş ayarları…") { m.openSoundSettings() }
                                .controlSize(.small)
                        }
                    }
                    Toggle("Bilgisayar sesini de kaydet", isOn: $m.systemAudio)
                        .disabled(m.isRecording)
                }

                Section("Çıktı") {
                    LabeledContent("Klasör") {
                        HStack {
                            Text(m.outputFolder.path(percentEncoded: false))
                                .lineLimit(1).truncationMode(.head)
                                .foregroundStyle(.secondary)
                            Button("Değiştir…") { m.chooseFolder() }
                            Button { NSWorkspace.shared.open(m.outputFolder) } label: { Image(systemName: "folder") }
                                .help("Klasörü aç")
                        }
                    }
                    Toggle("Başlamadan önce 3 sn geri say", isOn: $m.countdownEnabled)
                }
                .disabled(m.isRecording)
            }
            .formStyle(.grouped)
            .disabled(m.screenPermissionMissing && m.displays.isEmpty)

            recordBar
        }
        .padding(.bottom, 14)
        .frame(minWidth: 520, idealWidth: 540, minHeight: 700, idealHeight: 860)
    }

    private var recordBar: some View {
        HStack(spacing: 12) {
            Button {
                m.toggleRecording()
            } label: {
                HStack {
                    Image(systemName: m.isRecording ? "stop.fill" : "record.circle")
                    Text(buttonTitle)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(m.isRecording || m.countdown != nil ? .red : .accentColor)
            .controlSize(.large)
            .disabled(m.isBusy || m.displays.isEmpty)
            .keyboardShortcut(.return, modifiers: [.command])

            if m.isRecording {
                Text(AppModel.format(m.elapsed))
                    .font(.title3.monospacedDigit()).foregroundStyle(.red)
            }
        }
        .padding(.horizontal, 20)
        .overlay(alignment: .bottomLeading) {
            if let msg = m.message {
                HStack(spacing: 6) {
                    Text(msg).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let f = m.lastFile {
                        Button("Göster") { NSWorkspace.shared.activateFileViewerSelecting([f]) }
                            .buttonStyle(.link).font(.caption)
                    }
                }
                .padding(.horizontal, 20)
                .offset(y: 22)
            }
        }
        .padding(.bottom, m.message == nil ? 0 : 16)
    }

    private var buttonTitle: String {
        if let c = m.countdown { return "Başlıyor… \(c)  (iptal)" }
        if m.isBusy { return m.isRecording ? "Kaydediliyor…" : "Hazırlanıyor…" }
        return m.isRecording ? "Kaydı Durdur" : "Kaydı Başlat  (⌘↩)"
    }

    private var permissionBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text("Ekran kaydı izni gerekli").bold()
                Text("Sistem Ayarları › Gizlilik ve Güvenlik › Ekran ve Sistem Sesi Kaydı bölümünde EkranKamera'yı aç, sonra uygulamayı yeniden başlat.")
                    .font(.caption).foregroundStyle(.secondary)
                if let d = m.screenErrorDetail {
                    Text(d).font(.caption2.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                }
                HStack {
                    Button("Ayarları Aç") { m.openScreenPermissionSettings() }
                    Button("Tekrar Dene") { Task { await m.refreshDisplays() } }
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        .padding([.horizontal, .top], 16)
    }
}

struct LevelMeter: View {
    var level: Float
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(level > 0.85 ? Color.red : level > 0.6 ? Color.yellow : Color.green)
                    .frame(width: g.size.width * CGFloat(level))
                    .animation(.linear(duration: 0.1), value: level)
            }
        }
        .frame(height: 8)
    }
}
