import AppKit
import AudioToolbox

package struct SoundState: Encodable, Equatable, Sendable {
    package struct Media: Encodable, Equatable, Sendable {
        let app: String
        let title: String
        let artist: String?
        let isPlaying: Bool
    }

    /// De 0 a 1. nil quando a saída não aceita ajuste, como em alguns monitores.
    var volume: Double?
    var isMuted: Bool?
    var output: String?
    /// Só Música e Spotify avisam o que tocam. Os demais não têm API pública para isso.
    var media: Media?
}

package enum MediaKey: String, Decodable, Sendable {
    case playPause, next, previous

    var systemKey: SystemKey {
        switch self {
        case .playPause: .playPause
        case .next: .next
        case .previous: .previous
        }
    }
}

@MainActor
package protocol SoundControlling: AnyObject {
    var state: SoundState { get }
    var onChange: (() -> Void)? { get set }
    func setVolume(_ level: Double)
    func setMuted(_ muted: Bool)
    func press(_ key: MediaKey)
}

@MainActor
package final class SoundController: SoundControlling {
    package var onChange: (() -> Void)?
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var media: (state: SoundState.Media, bundleID: String)?
    private lazy var changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.onChange?() }
    }

    private static let volume = output(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
    private static let mute = output(kAudioDevicePropertyMute)
    private static let players = [
        ("com.apple.Music.playerInfo", "com.apple.Music", "Música"),
        ("com.spotify.client.PlaybackStateChanged", "com.spotify.client", "Spotify"),
    ]

    package init() {
        followDevice()
        var address = Self.global(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.followDevice()
                self?.onChange?()
            }
        }
        for (name, bundleID, app) in Self.players {
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(name), object: nil, queue: .main
            ) { [weak self] notification in
                let state = Self.media(app: app, info: notification.userInfo ?? [:])
                MainActor.assumeIsolated {
                    self?.media = state.map { ($0, bundleID) }
                    self?.onChange?()
                }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self, let media = self.media, media.bundleID == bundleID else { return }
                self.media = nil
                self.onChange?()
            }
        }
    }

    package var state: SoundState {
        SoundState(
            volume: Self.isSettable(device, Self.volume) ? Self.read(device, Self.volume, Float32(0)).map(Double.init) : nil,
            isMuted: Self.isSettable(device, Self.mute) ? Self.read(device, Self.mute, UInt32(0)).map { $0 != 0 } : nil,
            output: Self.name(of: device), media: media?.state
        )
    }

    package func setVolume(_ level: Double) {
        Self.write(device, Self.volume, Float32(level))
        // Como nas teclas do Mac: aumentar o volume tira do mudo.
        if level > 0, state.isMuted == true { setMuted(false) }
    }

    package func setMuted(_ muted: Bool) { Self.write(device, Self.mute, UInt32(muted ? 1 : 0)) }

    /// O mesmo evento das teclas de mídia do teclado. Quem responde é o app que o macOS escolher.
    package func press(_ key: MediaKey) { key.systemKey.press() }

    nonisolated static func media(app: String, info: [AnyHashable: Any]) -> SoundState.Media? {
        guard let state = info["Player State"] as? String, state != "Stopped",
              let title = info["Name"] as? String, !title.isEmpty else { return nil }
        let artist = (info["Artist"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return SoundState.Media(app: app, title: title, artist: artist, isPlaying: state == "Playing")
    }

    // MARK: Core Audio

    private func followDevice() {
        for var address in [Self.volume, Self.mute] {
            AudioObjectRemovePropertyListenerBlock(device, &address, .main, changed)
        }
        device = Self.read(
            AudioObjectID(kAudioObjectSystemObject), Self.global(kAudioHardwarePropertyDefaultOutputDevice), AudioObjectID(0)
        ) ?? AudioObjectID(kAudioObjectUnknown)
        for var address in [Self.volume, Self.mute] {
            AudioObjectAddPropertyListenerBlock(device, &address, .main, changed)
        }
    }

    private static func global(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func output(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func isSettable(_ device: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(device, &address)
            && AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    private static func read<Value: BitwiseCopyable>(
        _ device: AudioObjectID, _ address: AudioObjectPropertyAddress, _ initial: Value
    ) -> Value? {
        var address = address
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func write<Value: BitwiseCopyable>(
        _ device: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: Value
    ) {
        var address = address
        var value = value
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value)
    }

    private static func name(of device: AudioObjectID) -> String? {
        var address = global(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }
}
