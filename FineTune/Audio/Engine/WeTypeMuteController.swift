import AppKit
import AudioToolbox

/// Owns only a change made by this dictation session. A user's manual unmute
/// is respected for the remainder of the session, even across timer ticks.
struct DictationSession {
    enum Change: Equatable {
        case alreadySilent, mute, volume(Float), software
    }
    struct Route: Equatable {
        let uid: String
        let id: AudioDeviceID
    }
    private(set) var route: Route?
    private(set) var pending = [String: Change]()
    private var until: TimeInterval = 0

    mutating func update(now: TimeInterval, enabled: Bool, recording: Bool, output: Route?,
                         restore: (String, Change) -> Bool, silence: (Route) -> Change) {
        if !enabled { until = 0 }
        else if recording { until = now + 0.32 }
        let target = enabled && now < until ? output : nil
        let changed = route != target
        if changed { route = nil }
        for (uid, change) in pending where uid != route?.uid {
            if restore(uid, change) { pending[uid] = nil }
        }
        guard changed, let target, pending[target.uid] == nil else { return }
        route = target
        let change = silence(target)
        if change != .alreadySilent { pending[target.uid] = change }
    }
}

@MainActor
final class WeTypeMuteController: NSObject {
    private let engine: AudioEngine
    private var timer: Timer?
    private var session = DictationSession()
    private var sleeping = false
    private var cachedProcess: AudioObjectID?
    private var nextRetry: TimeInterval = 0

    init(engine: AudioEngine) { self.engine = engine }

    func start() {
        guard timer == nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.025
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    func stop() {
        timer?.invalidate()
        timer = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        sleep()
    }
    @objc private func sleep() { sleeping = true; tick() }
    @objc private func wake() { sleeping = false; cachedProcess = nil; tick() }

    // Read HAL state only. No key monitoring, audio capture or text inspection.
    private func weTypeIsRecording() -> Bool {
        let bundle = "com.tencent.inputmethod.wetype"
        if let p = cachedProcess, p.readProcessBundleID() == bundle,
           let running = try? p.readBool(kAudioProcessPropertyIsRunningInput), running { return true }
        cachedProcess = nil
        guard let processes = try? AudioObjectID.readProcessList() else { return false }
        for p in processes where (try? p.readBool(kAudioProcessPropertyIsRunningInput)) == true {
            if p.readProcessBundleID() == bundle {
                cachedProcess = p
                return true
            }
            if let pid = try? p.readProcessPID(), pid > 0,
               NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == bundle { return true }
        }
        return false
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let settings = engine.settingsManager.appSettings
        let enabled = !sleeping && settings.muteDuringWeType
        let recording = enabled && weTypeIsRecording()
        if !recording && session.route == nil && (session.pending.isEmpty || now < nextRetry) { return }
        var target: DictationSession.Route?
        if enabled, let id = try? AudioDeviceID.readDefaultOutputDevice(), id.isValid,
           let uid = try? id.readDeviceUID(), !uid.isEmpty {
            let transport = id.readTransportType()
            if !settings.weTypeExternalOnly || transport == .usb || id.isBluetoothDevice()
                || (transport == .builtIn && id.builtInHasHeadphonesActive()) {
                target = .init(uid: uid, id: id)
            }
        }
        session.update(now: now, enabled: enabled, recording: recording, output: target,
                       restore: restore, silence: silence)
        if session.route == nil && !session.pending.isEmpty { nextRetry = now + 1 }
    }

    private func silence(_ route: DictationSession.Route) -> DictationSession.Change {
        let id = route.id
        if id.readMuteState() || id.readOutputVolumeScalar() == 0 {
            return .alreadySilent
        }
        if (try? id.readBool(kAudioDevicePropertyMute, scope: .output)) == false && id.setMuteState(true) {
            engine.setDictationOutput(route.uid, software: false)
            return .mute
        }
        if id.hasOutputVolumeControl(),
           let old: Float = try? id.read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                         scope: .output, defaultValue: Float(0)),
           old > 0, old <= 1, id.setOutputVolumeScalar(0) {
            engine.setDictationOutput(route.uid, software: false)
            return .volume(old)
        }
        engine.setDictationOutput(route.uid, software: true)
        return .software
    }

    private func restore(_ uid: String, _ change: DictationSession.Change) -> Bool {
        if engine.dictationOutputUID == uid { engine.setDictationOutput(nil, software: false) }
        if change == .software || change == .alreadySilent { return true }
        // A reconnected device can have a different object ID. Never apply a
        // stored value to the new default output just because the old one vanished.
        guard let id = (try? AudioObjectID.readDeviceList())?.first(where: { (try? $0.readDeviceUID()) == uid }),
              id.isDeviceAlive() else { return false }
        switch change {
        case .mute:
            guard let muted = try? id.readBool(kAudioDevicePropertyMute, scope: .output) else { return false }
            return !muted || id.setMuteState(false)
        case .volume(let old):
            guard let current: Float = try? id.read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                    scope: .output, defaultValue: Float(0)) else { return false }
            return current > 0 || id.setOutputVolumeScalar(old)
        default: return true
        }
    }
}
