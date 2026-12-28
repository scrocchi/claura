import Foundation
import ClauraKit

/// JSON RPC for the local web view. No paths, commands or navigation from JavaScript.
struct StudioCommands {
    let store:AtmosphereStore

    struct Request:Decodable {
        let op:String
        var name:String?
        var config:Atmosphere?
        var playing:Bool?
        var session: String?
        var muted: Bool?
        var enabled: Bool?
        var keepMaster: Bool?
        var solo: Bool?
        var app: String?
        var mode: String?
    }

    private struct Snapshot:Encodable {
        let config:Atmosphere
        let master: Atmosphere
        let custom: Bool
        let sessionMuted: Bool
        let scenes:[String]
        let tracks:[String]
        let references:[String:Double]
        let presets:[String]
        let families:[[String]]
        let cues:[String]
        let saving:Bool
    }

    private func list(_ directory:String,_ ext:String) -> [String] {
        let folder=store.root.appendingPathComponent(directory)
        let files=(try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? []
        return files.filter { $0.pathExtension == ext }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }

    func execute(_ request:Request) throws -> Data {
        if request.op == "sessions" {
            return try JSONEncoder().encode(SessionDirectory.list(store: store))
        }
        if request.op == "solo" {
            guard let session = request.session, let on = request.solo else { throw Atmosphere.Failure.invalid }
            try store.setSolo(on ? session : (store.solo() == session.lowercased() ? nil : store.solo()))
            _ = AudioHub.forward(SonicEvent(.reload, id: "editor"))
            return try JSONEncoder().encode(SessionDirectory.list(store: store))
        }
        if request.op == "follow" {
            guard let app = request.app, let mode = request.mode else { throw Atmosphere.Failure.invalid }
            var rules = store.rules()
            rules.apps[app.lowercased()] = mode
            try store.saveRules(rules)
            return try JSONEncoder().encode(SessionDirectory.list(store: store))
        }
        var master = try store.load()
        let session = request.session
        var profile = try session.map { try store.profile($0) } ?? SessionProfile()
        var p = session == nil ? master : profile.editor(master)
        if session != nil && ["on", "off", "mute"].contains(request.op) { throw Atmosphere.Failure.invalid }
        var profileOnly = false
        var write=false
        var event:SonicEvent.Kind?
        switch request.op {
        case "status": break
        case "resetSession":
            guard session != nil else { throw Atmosphere.Failure.invalid }
            profile = SessionProfile()
            profileOnly = true
        case "muteSession":
            guard session != nil, let muted = request.muted else { throw Atmosphere.Failure.invalid }
            profile.muted = muted
            profileOnly = true
        case "master":
            guard request.muted != nil || request.enabled != nil else { throw Atmosphere.Failure.invalid }
            if let muted = request.muted { master.muted = muted }
            if let enabled = request.enabled { master.enabled = enabled }
            if !master.enabled || master.muted { event = .stopPreview }
            try store.save(master)
            p = session == nil ? master : profile.editor(master)
            _ = AudioHub.forward(SonicEvent(.reload,id:"editor"))
        case "preset": p=try p.selecting(request.name ?? ""); write=true
        case "save":
            guard let name=request.name else { throw Atmosphere.Failure.invalidName }
            var snapshot=p
            snapshot.seedPinned=true
            try store.save(snapshot,as:name)
        case "load":
            guard let name=request.name else { throw Atmosphere.Failure.invalidName }
            p=try store.load(name);write=true
        case "update":
            guard let next=request.config else { throw Atmosphere.Failure.invalid }
            p=try next.validated();write=true
        case "regenerate": p.seed=UInt64.random(in:1...4294967295);p.seedPinned=false;write=true
        case "mute": p.muted=true;write=true
        case "on": p.enabled=true;p.muted=false;write=true
        case "off": p.enabled=false;write=true
        case "preview": event = .preview
        case "audition":
            guard ["complete","input","permission"].contains(request.name ?? "complete") else {
                throw Atmosphere.Failure.invalid
            }
            event = .audition
        case "stopPreview": event = .stopPreview
        default: throw Atmosphere.Failure.invalid
        }
        if write || profileOnly {
            if let session {
                if write {
                    p.enabled = true
                    p.muted = false
                    p.engine = master.engine
                    profile.mix = p
                }
                try store.saveProfile(profile, id: session)
                p = profile.editor(master)
            } else {
                if request.keepMaster == true {
                    p.enabled = master.enabled
                    p.muted = master.muted
                }
                master = p
                try store.save(master)
            }
            _ = AudioHub.forward(SonicEvent(.reload,id:"editor"))
            if request.playing==true { event = p.enabled && !p.muted && !profile.muted ? .preview : .stopPreview }
        }
        if let event {
            let start=event != .stopPreview
            var preview = p
            if session != nil { preview.volume *= master.volume / 100 }
            guard !start || (master.enabled && !master.muted && !profile.muted) else { throw Atmosphere.Failure.unavailable }
            let id = event == .audition ? (request.name ?? "complete") : "editor"
            try AgentEvents.dispatch(SonicEvent(event,id:id,options:start ? preview : nil),start:start)
        }
        let response=Snapshot(config:p,master:master,custom:profile.mix != nil,sessionMuted:profile.muted,scenes:list("saved","json"),tracks:list("sounds","mp3"),
            references:Dictionary(uniqueKeysWithValues:Atmosphere.cosmic),presets:Atmosphere.elements,
            families:MixChannel.families,cues:Atmosphere.stopVoices,saving:Power.saving && (master.batterySaver ?? true))
        return try JSONEncoder().encode(response)
    }
}
