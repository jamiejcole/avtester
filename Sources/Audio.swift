import AVFoundation
import SwiftUI

final class AudioSource: NSObject, ObservableObject, Identifiable, CaptureSource, AVCaptureAudioDataOutputSampleBufferDelegate {
    let device: AVCaptureDevice
    let session = AVCaptureSession()
    var id: String { device.uniqueID }

    @Published var channels: [(avg: Float, peak: Float)] = [] // dBFS per channel
    @Published var clipped = false
    @Published var monitoring = false { didSet { applyMonitoring() } }
    @Published var volume: Float = 1 { didSet { preview.volume = volume } }
    /// nil = follow the global monitor output.
    @Published var outputUID: String? = nil { didSet { applyOutput() } }
    var globalUID: String? = nil { didSet { applyOutput() } }

    private let data = AVCaptureAudioDataOutput()
    private let preview = AVCaptureAudioPreviewOutput()
    private let queue = DispatchQueue(label: "audio.samples")
    private var timer: Timer?

    init(device: AVCaptureDevice) {
        self.device = device
        super.init()
        session.beginConfiguration()
        if let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) { session.addInput(input) }
        data.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(data) { session.addOutput(data) }
        session.commitConfiguration()
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in self?.meter() }
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
    }

    func stop() {
        timer?.invalidate()
        let s = session
        DispatchQueue.global().async { s.stopRunning() }
    }

    // Levels come from AVCaptureAudioChannel; samples themselves aren't needed.
    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {}

    private func meter() {
        let ch = data.connection(with: .audio)?.audioChannels ?? []
        channels = ch.map { ($0.averagePowerLevel, $0.peakHoldLevel) }
        if !clipped, ch.contains(where: { $0.peakHoldLevel >= -0.1 }) { clipped = true }
    }

    private func applyOutput() {
        preview.outputDeviceUniqueID = outputUID ?? globalUID // nil = system default
    }

    private func applyMonitoring() {
        session.beginConfiguration()
        if monitoring, !session.outputs.contains(preview), session.canAddOutput(preview) {
            applyOutput()
            preview.volume = volume
            session.addOutput(preview)
        } else if !monitoring {
            session.removeOutput(preview)
        }
        session.commitConfiguration()
    }

    var formatText: String {
        guard let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(device.activeFormat.formatDescription)?.pointee
        else { return "" }
        return String(format: "%g kHz · %d ch", asbd.mSampleRate / 1000, asbd.mChannelsPerFrame)
    }
}

// MARK: - Views

struct AudioPanel: View {
    @ObservedObject var m: DeviceManager

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Audio Inputs").font(.headline)
                Picker("Global monitor", selection: $m.globalUID) {
                    Text("System Default").tag(String?.none)
                    Divider()
                    ForEach(m.outputs) { Text($0.name).tag(String?.some($0.uid)) }
                }
            }
            .padding(12)
            Divider()
            if m.audio.isEmpty {
                ContentUnavailableView("No audio inputs", systemImage: "mic.slash")
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) { ForEach(m.audio) { AudioRow(src: $0, outputs: m.outputs) } }.padding(12)
                }
            }
        }
    }
}

struct AudioRow: View {
    @ObservedObject var src: AudioSource
    let outputs: [OutputDevice]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(src.device.localizedName).bold().lineLimit(1)
                Spacer()
                if src.clipped {
                    Button("CLIP") { src.clipped = false }
                        .buttonStyle(.borderedProminent).tint(.red).controlSize(.mini).help("Click to reset")
                }
            }
            Text(src.formatText).font(.caption).foregroundStyle(.secondary)
            ForEach(src.channels.indices, id: \.self) { i in
                MeterBar(label: "\(i + 1)", avg: src.channels[i].avg, peak: src.channels[i].peak)
            }
            HStack {
                Toggle("Monitor", isOn: $src.monitoring).toggleStyle(.switch).controlSize(.mini)
                Slider(value: $src.volume, in: 0...1).controlSize(.mini).disabled(!src.monitoring)
            }
            Picker("Out", selection: $src.outputUID) {
                Text("Global").tag(String?.none)
                Divider()
                ForEach(outputs) { Text($0.name).tag(String?.some($0.uid)) }
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct MeterBar: View {
    let label: String
    let avg: Float
    let peak: Float

    /// Maps -60...0 dBFS to 0...1.
    static func frac(_ db: Float) -> CGFloat { CGFloat(max(0, min(1, (db + 60) / 60))) }

    var body: some View {
        HStack(spacing: 6) {
            Text(label).font(.caption2.monospacedDigit()).frame(width: 18, alignment: .trailing)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.black.opacity(0.4))
                    // green below -18, yellow to -6, red above
                    LinearGradient(stops: [.init(color: .green, location: 0), .init(color: .green, location: 0.7),
                                           .init(color: .yellow, location: 0.9), .init(color: .red, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                        .mask(alignment: .leading) { Rectangle().frame(width: g.size.width * Self.frac(avg)) }
                    Rectangle().fill(peak >= -0.1 ? Color.red : .white)
                        .frame(width: 2)
                        .offset(x: max(0, g.size.width * Self.frac(peak) - 2))
                }
            }
            .frame(height: 8)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            Text(peak <= -60 ? "-∞" : String(format: "%.0f", peak))
                .font(.caption2.monospacedDigit()).frame(width: 26, alignment: .trailing)
        }
    }
}
