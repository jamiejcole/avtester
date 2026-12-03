import AVFoundation
import SwiftUI

final class VideoSource: NSObject, ObservableObject, Identifiable, CaptureSource, AVCaptureVideoDataOutputSampleBufferDelegate {
    let device: AVCaptureDevice
    let session = AVCaptureSession()
    var id: String { device.uniqueID }

    @Published var size = CGSize.zero   // measured from incoming frames
    @Published var fps: Double = 0      // measured from incoming frames
    @Published var format = ""          // device's active format

    private let queue = DispatchQueue(label: "video.frames")
    private let lock = NSLock()
    private var frames = 0
    private var lastSize = CGSize.zero
    private var lastTick = CACurrentMediaTime()
    private var timer: Timer?
    private var formatObs: NSKeyValueObservation?

    init(device: AVCaptureDevice) {
        self.device = device
        super.init()
        session.beginConfiguration()
        if let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) { session.addInput(input) }
        let out = AVCaptureVideoDataOutput()
        out.videoSettings = [:] // native pixel format, no conversion
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(out) { session.addOutput(out) }
        session.commitConfiguration()

        formatObs = device.observe(\.activeFormat, options: [.initial, .new]) { [weak self] d, _ in
            DispatchQueue.main.async { self?.format = Self.describeActive(d) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
    }

    func stop() {
        timer?.invalidate()
        let s = session
        DispatchQueue.global().async { s.stopRunning() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        let dims = sb.formatDescription.map { CMVideoFormatDescriptionGetDimensions($0) }
        lock.lock()
        frames += 1
        if let dims { lastSize = CGSize(width: Int(dims.width), height: Int(dims.height)) }
        lock.unlock()
    }

    private func tick() {
        let now = CACurrentMediaTime()
        lock.lock()
        fps = Double(frames) / (now - lastTick)
        size = lastSize
        frames = 0
        lock.unlock()
        lastTick = now
    }

    func select(_ f: AVCaptureDevice.Format, _ range: AVFrameRateRange) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        device.activeFormat = f
        device.activeVideoMinFrameDuration = range.minFrameDuration
        device.unlockForConfiguration()
        format = Self.describeActive(device)
    }

    static func describeActive(_ d: AVCaptureDevice) -> String {
        let dur = d.activeVideoMinFrameDuration
        let rate = dur.value > 0 ? String(format: " @ %.2f", Double(dur.timescale) / Double(dur.value)) : ""
        return describe(d.activeFormat) + rate
    }

    static func describe(_ f: AVCaptureDevice.Format) -> String {
        let dims = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
        let c = CMFormatDescriptionGetMediaSubType(f.formatDescription)
        let cc = String(bytes: [24, 16, 8, 0].map { UInt8((c >> $0) & 0xff) }, encoding: .ascii) ?? "?"
        return "\(dims.width)×\(dims.height) \(cc.trimmingCharacters(in: .whitespaces))"
    }
}

struct PreviewView: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = NSColor.black.cgColor
        let v = NSView()
        v.layer = layer
        v.wantsLayer = true
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {
        if let l = v.layer as? AVCaptureVideoPreviewLayer, l.session !== session { l.session = session }
    }
}

// MARK: - Views

enum VideoLayout: String, CaseIterable { case list, grid, single }

struct VideoPanel: View {
    @ObservedObject var m: DeviceManager
    @State private var layout = VideoLayout.list
    @State private var selected: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Video Inputs").font(.headline)
                Text("\(m.video.count)").foregroundStyle(.secondary)
                Spacer()
                Picker("Layout", selection: $layout) {
                    Image(systemName: "list.bullet.rectangle").tag(VideoLayout.list).help("List")
                    Image(systemName: "square.grid.2x2").tag(VideoLayout.grid).help("Grid")
                    Image(systemName: "rectangle.inset.filled").tag(VideoLayout.single).help("Single")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            .padding(12)
            Divider()
            if m.video.isEmpty {
                ContentUnavailableView("No video inputs", systemImage: "video.slash")
            } else {
                switch layout {
                case .list:
                    ScrollView { LazyVStack(spacing: 16) { ForEach(m.video) { VideoTile(src: $0) } }.padding(12) }
                case .grid:
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12)], spacing: 12) {
                            ForEach(m.video) { VideoTile(src: $0) }
                        }.padding(12)
                    }
                case .single:
                    single
                }
            }
        }
    }

    @ViewBuilder private var single: some View {
        let current = m.video.first { $0.id == selected } ?? m.video[0]
        VStack(spacing: 8) {
            PreviewView(session: current.session).background(.black)
            VideoInfo(src: current).padding(.horizontal, 12)
            Divider()
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(m.video) { s in
                        VStack(spacing: 2) {
                            PreviewView(session: s.session).frame(width: 160, height: 90)
                            Text(s.device.localizedName).font(.caption).lineLimit(1)
                        }
                        .frame(width: 160)
                        .overlay(Color.clear.contentShape(Rectangle()).onTapGesture { selected = s.id })
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(.tint, lineWidth: s === current ? 2 : 0))
                    }
                }.padding(8)
            }.frame(height: 124)
        }
    }
}

struct VideoTile: View {
    @ObservedObject var src: VideoSource

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PreviewView(session: src.session)
                .aspectRatio(src.size.width > 0 ? src.size.width / src.size.height : 16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VideoInfo(src: src)
        }
    }
}

struct VideoInfo: View {
    @ObservedObject var src: VideoSource

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(src.device.localizedName).bold().lineLimit(1)
                if src.fps < 0.5 {
                    Text("No signal").foregroundStyle(.red).font(.callout)
                } else {
                    Text("\(Int(src.size.width))×\(Int(src.size.height)) · \(src.fps, specifier: "%.2f") fps measured")
                        .font(.callout.monospacedDigit())
                }
                Text("Format: \(src.format) · \(src.device.manufacturer) \(src.device.modelID)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Menu {
                ForEach(src.device.formats, id: \.self) { f in
                    ForEach(f.videoSupportedFrameRateRanges, id: \.self) { r in
                        Button("\(VideoSource.describe(f)) @ \(r.maxFrameRate, specifier: "%.2f")") { src.select(f, r) }
                    }
                }
            } label: { Image(systemName: "slider.horizontal.3") }
            .menuStyle(.borderlessButton).fixedSize().help("Device format")
        }
    }
}
