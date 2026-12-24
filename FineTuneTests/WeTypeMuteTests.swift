import Foundation
import Testing
@testable import FineTune

@MainActor
struct WeTypeMuteTests {
    @Test func transitions() {
        var session = DictationSession()
        let usb = DictationSession.Route(uid: "USB", id: 52)
        let bt = DictationSession.Route(uid: "BT", id: 90)
        let reconnected = DictationSession.Route(uid: "USB", id: 84)
        var events = [String]()
        var connected = true
        var change: DictationSession.Change = .mute
        func step(_ t: Double, _ recording: Bool, _ output: DictationSession.Route?, enabled: Bool = true) {
            session.update(now: t, enabled: enabled, recording: recording, output: output,
                           restore: { uid, action in
                if uid == "USB" && !connected { return false }
                events.append("restore " + uid)
                return true
            }, silence: { dev in
                events.append("silence " + dev.uid)
                return change
            })
        }
        step(1,false,usb)
        step(2,true,nil)
        step(3,true,usb,enabled:false)
        #expect(events.isEmpty)
        step(4,true,usb)
        step(4.1,true,usb)
        step(4.2,false,usb)
        #expect(events == ["silence USB"])
        step(4.5,false,usb)
        #expect(events == ["silence USB","restore USB"])
        events = []
        change = .alreadySilent
        step(5,true,usb)
        step(6,false,usb)
        #expect(events == ["silence USB"])
        events = []
        change = .volume(0.33)
        step(7,true,usb)
        step(7.1,true,bt)
        step(7.2,true,bt,enabled:false)
        #expect(events == ["silence USB","restore USB","silence BT","restore BT"])
        events = []
        step(8,true,usb)
        connected = false
        step(8.2,true,bt)
        step(9,false,bt)
        #expect(events == ["silence USB","silence BT","restore BT"])
        #expect(session.pending["USB"] == .volume(0.33))
        connected = true
        step(10,true,reconnected)
        step(11,false,reconnected)
        #expect(session.pending.isEmpty && events.suffix(3) == ["restore USB","silence USB","restore USB"])
        events = []
        change = .software
        step(12,true,usb)
        step(12.01,true,usb,enabled:false)
        #expect(events == ["silence USB","restore USB"])
    }

    @Test func existingPreferences() throws {
        let decoder = JSONDecoder()
        var old = try decoder.decode(AppSettings.self, from: Data("{}".utf8))
        #expect(old.muteDuringWeType && old.weTypeExternalOnly)
        old.muteDuringWeType = false
        let saved = try JSONEncoder().encode(old)
        let loaded = try decoder.decode(AppSettings.self, from: saved)
        #expect(!loaded.muteDuringWeType)
    }
}
