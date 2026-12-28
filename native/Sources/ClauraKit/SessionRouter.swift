import Foundation

/// Unchanged sessions share one soundscape. A custom mix gets a source on the same device graph.
struct SessionRouter {
    struct Output {
        var config: Atmosphere
        let mask: UInt32
    }

    private var shared = SessionMixer()
    private var individual: [String: SessionMixer] = [:]
    private var overrides: [String: SessionProfile] = [:]
    private var lastProfiles: Date?
    private var lastSolo: Date?
    private var refresh = true
    private var groups: [String: String] = [:]
    private(set) var solo: String?
    /// Set once a second by the hub: custom mixes also go reactive on battery.
    var saving = false

    var isEmpty: Bool { shared.isEmpty && individual.isEmpty }
    var stopped: Bool { shared.stopped && individual.isEmpty }
    var count: Int { shared.sessions.count + individual.count }

    var rows: [SessionDirectory.Row] {
        let leases = shared.sessions.merging(individual.compactMapValues { $0.sessions.values.first }) { a, _ in a }
        return leases.map { id, lease in
            SessionDirectory.Row(id: id, phase: lease.phase.rawValue)
        }.sorted { $0.id < $1.id }
    }

    mutating func accept(_ event: SonicEvent, at now: Double, store: AtmosphereStore) {
        let id = event.id.lowercased()
        switch event.kind {
        case .reload:
            refresh = true
            return
        case .stop:
            individual.removeAll()
            overrides.removeAll()
            shared.accept(event, at: now)
            return
        case .preview, .stopPreview, .audition:
            shared.accept(event, at: now, lifetime: id == "standalone" ? 86400 : 24)
            return
        default: break
        }
        if let group = event.group, groups[id] != group {
            groups[id] = group
            if shared.sessions[id] != nil || individual[id] != nil { route(id, store: store) }
        }
        if shared.sessions[id] == nil && individual[id] == nil {
            guard count < 256, event.kind != .end else { return }
            route(id, store: store)
        }
        if event.kind == .end { groups[id] = nil }
        if individual[id] != nil { individual[id]?.accept(event, at: now) }
        else { shared.accept(event, at: now) }
    }

    /// A session's own profile, else its application's, else the shared sound.
    func preference(_ id: String, store: AtmosphereStore) -> SessionProfile? {
        guard let own = try? store.profile(id) else { return nil }
        if own != SessionProfile() { return own }
        if let group = groups[id], let key = AtmosphereStore.groupProfileID(group),
           let inherited = try? store.profile(key) { return inherited }
        return own
    }

    /// Whether a session renders on its own source rather than the shared one.
    func isIndividual(_ id: String) -> Bool { individual[id] != nil }

    private mutating func route(_ id: String, store: AtmosphereStore) {
        guard var pref = preference(id, store: store) else { return }
        if id == solo { pref.muted = false }
        if pref != SessionProfile() || id == solo {
            overrides[id] = pref
            if individual[id] == nil {
                var mixer = SessionMixer()
                shared.move(id, into: &mixer)
                individual[id] = mixer
            }
        } else if var mixer = individual.removeValue(forKey: id) {
            overrides[id] = nil
            mixer.move(id, into: &shared)
        }
    }

    mutating func reload(_ store: AtmosphereStore) {
        let modified = try? store.profiles.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let soloDate = store.soloModified
        guard refresh || modified != lastProfiles || soloDate != lastSolo else { return }
        lastProfiles = modified
        lastSolo = soloDate
        solo = store.solo()
        refresh = false
        for id in Array(shared.sessions.keys) + Array(individual.keys) {
            route(id, store: store)
        }
    }

    mutating func mix(_ master: Atmosphere, at now: Double, alive: (Int32) -> Bool) -> [String: Output] {
        let (value, mask) = shared.mix(master, at: now, alive: alive)
        var output: [String: Output] = [:]
        if value.volume > 0 { output[""] = Output(config: value, mask: mask) }
        for id in Array(individual.keys) {
            guard let profile = overrides[id] else { continue }
            let base = profile.effective(master).adjustedForPower(saving && (master.batterySaver ?? true))
            guard let (p, word) = individual[id]?.mix(base, at: now, alive: alive) else { continue }
            if !shared.previewing && p.volume > 0 { output[id] = Output(config: p, mask: word) }
            if let mixer = individual[id], mixer.isEmpty && !mixer.hasTail(at: now) {
                individual[id] = nil
                overrides[id] = nil
            }
        }
        // A soloed, live session silences every other source.
        if let solo, shared.sessions[solo] != nil || individual[solo] != nil {
            output = output.filter { $0.key == solo }
        }
        // The original MP3 backend has one shared track. Only the loudest eligible send is needed.
        if master.engine == "mp3", !shared.previewing,
           let track = output.values.max(by: { $0.config.volume < $1.config.volume }) {
            return ["": track]
        }
        let divisor = Double(max(1, output.count))
        for key in output.keys { output[key]?.config.volume /= divisor }
        return output
    }
}
