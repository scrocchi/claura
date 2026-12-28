import Foundation

/// Fold concurrent clients to a single bounded control signal. All times are monotonic.
struct SessionMixer {
    struct Session {
        var last: Double = 0
        var phase: SonicEvent.Kind = .idle
        var changed: Double = -.infinity
        var release: Double = -.infinity
        var pid: Int32?
        var children = 0
        var surface = false
        /// Last event from an agent hook; hooks know the phase better than CPU does.
        var hooked: Double = -.infinity
        var signature: UInt32 = 0
        var silent = false
        var runningCommand = false
    }
    private(set) var sessions: [String: Session] = [:]
    private var preview: (Atmosphere, Double)?
    private(set) var stopped = false
    private var lastCue = -Double.infinity
    private var serial: UInt32 = 0
    private var category = AgentCue.complete
    private var lastByCategory: [AgentCue: Double] = [:]
    private var queued: [(kind: AgentCue, due: Double)] = []
    private var manual = false
    private(set) var pendingStops: [String: Double] = [:]

    // Low six bits identify panels, bits 6–10 carry gestures, high half carries a cue edge.
    private mutating func finish(_ s: Session?, at now: Double) {
        guard let s, !s.silent,
            [.prompt, .thinking, .planning, .reading, .writing, .tool].contains(s.phase)
        else { return }
        trigger(at: now)
    }

    // Merge repeated reports without letting a completion hide a request for attention.
    private mutating func trigger(_ cue: AgentCue = .complete, at now: Double) {
        guard now - (lastByCategory[cue] ?? -.infinity) >= 3, !queued.contains(where: { $0.kind == cue }) else { return }
        let due = max(now, (queued.last?.due ?? lastCue) + 0.95)
        queued.append((cue, due))
    }

    private mutating func dispatchCue(_ cue: AgentCue, at now: Double, manual: Bool) {
        self.manual = manual
        if !manual { lastByCategory[cue] = now }
        category = cue
        serial = serial % 65535 + 1
        lastCue = now
    }

    private mutating func cueMask(_ config: Atmosphere, at now: Double) -> UInt32 {
        guard config.engine == "generative", config.enabled, !config.muted, config.volume > 0 else {
            queued.removeAll()
            lastCue = -.infinity
            return 0
        }
        // An old notification after sleep or a stalled device would be misleading.
        queued.removeAll { now - $0.due >= 0.35 || $0.kind.settings(config).level == 0 }
        if let next = queued.first, now >= next.due, now - lastCue >= 0.95 {
            queued.removeFirst()
            dispatchCue(next.kind, at: now, manual: false)
        }
        guard now - lastCue < 0.35, category.settings(config).level > 0 else { return 0 }
        return (serial << 16) | category.bits
    }

    mutating func accept(_ event: SonicEvent, at now: Double, lifetime: Double = 24) {
        let key = event.id.lowercased()
        guard !key.isEmpty, key.utf8.count <= 128 else { return }
        switch event.kind {
        case .audition:
            guard let p = try? event.options?.validated(), p.enabled, !p.muted else { return }
            let requested: AgentCue = key == "permission" ? .permission : (key == "input" ? .input : .complete)
            guard p.engine == "generative", requested.settings(p).level > 0 else { return }
            stopped = false
            if let (_, deadline) = preview, deadline > now {
                preview = (p, max(deadline, now + 3.4))
            } else {
                // Studio may be auditioning a different session from the shared soundscape.
                var sample = p
                sample.fadeInSeconds = 0.15
                preview = (sample, now + 3.4)
            }
            if now - lastCue >= 0.32 { dispatchCue(requested, at: now, manual: true) }
            return
        case .preview:
            if let config = try? event.options?.validated() {
                stopped = false
                preview = (config, now + lifetime)
            }
            return
        case .stopPreview:
            preview = nil
            return
        case .stop:
            sessions.removeAll()
            pendingStops.removeAll()
            preview = nil
            lastCue = -.infinity
            queued.removeAll()
            lastByCategory.removeAll()
            stopped = true
            return
        case .end:
            let ending = sessions[key]
            finish(ending, at: now)
            if pendingStops.removeValue(forKey: key) != nil { trigger(at: now) }
            sessions[key] = nil
            return
        case .reload: return
        default: break
        }
        guard sessions[key] != nil || sessions.count < 256 else { return }
        stopped = false
        var s = sessions[key] ?? Session()
        s.last = now
        if let pid = event.pid, pid > 1 { s.pid = pid; s.runningCommand=key.hasPrefix("run-") }
        if s.signature == 0 {
            let hash = key.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
            // Prefer a stable partial but exhaust the palette before reusing one.
            let used = sessions.values.reduce(UInt32(0)) { $0 | $1.signature }
            let start = Int(hash % 6)
            s.signature = 1 << start
            for offset in 0..<6 {
                let candidate = UInt32(1) << ((start + offset) % 6)
                guard used & candidate == 0 else { continue }
                s.signature = candidate
                break
            }
        }
        let wasSilent = s.silent
        let kind: SonicEvent.Kind = event.kind == .paused ? .idle : event.kind
        if [.active, .waiting, .paused, .silence].contains(event.kind) {
            s.surface = true
            s.silent = kind == .silence
        }
        if ![.active, .waiting, .paused, .silence, .end].contains(event.kind) { s.hooked = now }
        defer { sessions[key] = s }
        if [.input, .permission, .active, .planning, .prompt, .reading, .writing, .tool, .thinking, .idle, .silence, .error].contains(kind) {
            pendingStops[key] = nil
        }
        switch kind {
        case .input, .permission:
            guard !s.silent, s.phase != kind else { return }
            trigger(kind == .input ? .input : .permission, at: now)
            s.phase = kind
            s.release = now + 0.35
        case .active:
            if [.prompt, .planning, .thinking, .tool, .reading, .writing].contains(s.phase) { return }
            if now - s.changed < 0.8 && [.complete, .idle, .error].contains(s.phase) { return }
            s.phase = .thinking
        case .waiting:
            if [.input, .permission, .idle, .start, .complete, .error, .waiting].contains(s.phase) { return }
            // A quiet CPU sample does not end a turn the hooks say is still running;
            // Stop does. The guard expires in case a hook is lost.
            if now - s.hooked < 180 && [.prompt, .planning, .thinking, .tool, .reading, .writing].contains(s.phase) {
                return
            }
            if !wasSilent && s.phase != .silence { pendingStops[key] = now + 0.6 }
            s.phase = .waiting
            s.release = now + 0.6
        case .subagentStart:
            s.children = min(4, s.children + 1)
            return
        case .subagentStop:
            s.children = max(0, s.children - 1)
            return
        case .complete, .idle, .error, .silence:
            if kind == .idle && [.idle, .input, .permission].contains(s.phase) { return }
            if kind == .complete {
                if pendingStops.removeValue(forKey: key) != nil { trigger(at: now) } else { finish(s, at: now) }
            }
            s.phase = kind
            s.children = 0
            s.release = now + (kind == .complete ? 1.2 : 0.35)
        case .start:
            if s.changed.isFinite { return }
            s.phase = kind
        default:
            if kind == .thinking && [.planning, .tool, .writing, .reading].contains(s.phase) && now - s.changed < 1.5 {
                return
            }
            if kind == s.phase
                || (now - s.changed < 0.24 && [.reading, .writing, .tool].contains(s.phase)
                    && [.reading, .writing, .tool].contains(kind))
            {
                return
            }
            s.phase = kind
        }
        s.changed = now
    }

    mutating func mix(_ base: Atmosphere, at now: Double, alive: (Int32) -> Bool) -> (Atmosphere, UInt32) {
        sessions = sessions.filter { _, s in
            if s.surface { return now - s.last < 9 }
            if let pid = s.pid { return alive(pid) }
            return now - s.last < base.max_stale
        }
        for (key, deadline) in pendingStops where now >= deadline {
            pendingStops[key] = nil
            if let s = sessions[key], s.phase == .waiting, !s.silent { trigger(at: now) }
        }
        if let (p, deadline) = preview, deadline > now, base.enabled, !base.muted {
            let cue = cueMask(p, at: now)
            return (p, (1 << 6) | cue)
        }
        preview = nil
        let cue = cueMask(base, at: now)
        var p = base
        var mask: UInt32 = 0
        var present = false
        var richness = 0.0
        var air = 0.0
        var motion = 0.0
        var depth = 0.0
        var simplifying = false
        for s in sessions.values where !s.silent {
            present = true
            let t = now - s.changed
            let state: SonicEvent.Kind = !s.surface && !s.runningCommand && now - s.last > base.max_stale ? .idle : s.phase
            switch state {
            case .planning, .prompt: mask |= 1 << 6
            case .reading where t < 6:
                air = 8
                mask |= 1 << 7
            case .writing where t < 7:
                richness = max(richness, 12)
                mask |= 1 << 8
            case .tool where t < 5:
                motion = 10
                mask |= 1 << 9
            case .error, .complete:
                if now >= s.release { continue }
                simplifying = true
            case .start, .waiting, .idle, .input, .permission:
                if now >= s.release { continue }
            default: depth = 7
            }
            if s.children > 0 {
                richness = max(richness, 16)
                mask |= 1 << 10
            }
            mask |= s.signature
        }
        if !p.enabled || p.muted || !present {
            p.volume = 0
        } else if mask == 0 {
            if p.mode == "reactive" || p.engine == "mp3" { p.volume = 0 }
            if p.mode == "adaptive" { p.volume *= p.adaptiveIdleGain }
            if p.mode != "continuous" { p.foundation *= 0.7 }
        }
        p.complexity = min(100, p.complexity + richness)
        p.field = min(100, p.field + richness)
        if simplifying {
            p.field *= 0.72
            p.particles *= 0.5
        }
        p.depth = min(100, p.depth + depth)
        p.pinkNoise = min(100, p.pinkNoise + air)
        p.movement = min(100, p.movement + motion)
        if p.engine == "generative" && p.enabled && !p.muted && category.settings(p).level > 0 {
            // Let a short cue finish even if the last terminal closes immediately after Stop.
            if now - lastCue < (manual ? 3.4 : 1.4) {
                p.volume = base.volume
            }
            mask |= cue
        }
        return (p, mask)
    }

    var isEmpty: Bool { sessions.isEmpty && preview == nil && queued.isEmpty }
}

extension SessionMixer {
    var previewing: Bool { preview != nil }

    func hasTail(at now: Double) -> Bool { now - lastCue < 3.4 }

    /// Moving between inherited and custom sound must not synthesize a stop event.
    mutating func move(_ id: String, into destination: inout SessionMixer) {
        guard var session = sessions.removeValue(forKey: id) else { return }
        let used = destination.sessions.values.reduce(UInt32(0)) { $0 | $1.signature }
        if used & session.signature != 0, let free = (0..<6).first(where: { used & (1 << $0) == 0 }) {
            session.signature = 1 << free
        }
        destination.sessions[id] = session
        destination.pendingStops[id] = pendingStops.removeValue(forKey: id)
    }
}
