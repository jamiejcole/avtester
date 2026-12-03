import AVFoundation
import CoreAudio
import SwiftUI

@main
struct AVTesterApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var m = DeviceManager()

    var body: some Scene {
        WindowGroup("AV Tester") {
            GeometryReader { g in
                HStack(spacing: 0) {
                    VideoPanel(m: m).frame(width: g.size.width * 2 / 3)
                    Divider()
                    AudioPanel(m: m)
                }
            }
            .frame(minWidth: 960, minHeight: 560)
            .overlay(alignment: .bottom) {
                if !m.denied.isEmpty {
                    Text("Access denied for \(m.denied.joined(separator: " & ")). Enable in System Settings › Privacy & Security, then relaunch.")
                        .padding(8).background(.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 6)).padding()
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Closing the window must stop monitoring audio, so just quit.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

protocol CaptureSource: AnyObject {
    var device: AVCaptureDevice { get }
    init(device: AVCaptureDevice)
    func stop()
}

struct OutputDevice: Identifiable, Hashable {
    let uid: String
    let name: String
    var id: String { uid }
}

final class DeviceManager: ObservableObject {
    @Published var video: [VideoSource] = []
    @Published var audio: [AudioSource] = []
    @Published var outputs: [OutputDevice] = []
    @Published var denied: [String] = []
    /// nil = system default output (follows System Settings).
    @Published var globalUID: String? = nil { didSet { audio.forEach { $0.globalUID = globalUID } } }

    init() {
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            self?.outputs = Self.outputDevices()
        }
        outputs = Self.outputDevices()
        Task { @MainActor in
            if !(await AVCaptureDevice.requestAccess(for: .video)) { denied.append("Camera") }
            if !(await AVCaptureDevice.requestAccess(for: .audio)) { denied.append("Microphone") }
            refresh()
        }
    }

    func refresh() {
        video = Self.sync(video, Self.discover([.builtInWideAngleCamera, .external, .continuityCamera, .deskViewCamera], .video))
        audio = Self.sync(audio, Self.discover([.microphone, .external], .audio))
        audio.forEach { $0.globalUID = globalUID }
    }

    private static func discover(_ types: [AVCaptureDevice.DeviceType], _ media: AVMediaType) -> [AVCaptureDevice] {
        var seen = Set<String>()
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: media, position: .unspecified)
            .devices.filter { seen.insert($0.uniqueID).inserted }
    }

    /// Keeps running sources for devices still present, creates new ones, stops removed ones.
    private static func sync<S: CaptureSource>(_ old: [S], _ devices: [AVCaptureDevice]) -> [S] {
        let new = devices.map { d in old.first { $0.device.uniqueID == d.uniqueID } ?? S(device: d) }
        for s in old where !new.contains(where: { $0 === s }) { s.stop() }
        return new
    }

    static func outputDevices() -> [OutputDevice] {
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(sys, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                     mScope: kAudioObjectPropertyScopeOutput,
                                                     mElement: kAudioObjectPropertyElementMain)
            var n: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &n) == noErr, n > 0,
                  let uid = string(id, kAudioDevicePropertyDeviceUID),
                  let name = string(id, kAudioObjectPropertyName) else { return nil }
            return OutputDevice(uid: uid, name: name)
        }
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
