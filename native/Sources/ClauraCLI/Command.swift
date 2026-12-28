import ClauraKit
import ClauraScan
import Darwin
import Foundation

@main
struct Command {
    static func main() async {
        do { try await run() } catch {
            FileHandle.standardError.write(Data(("claura-engine: \(error)\n").utf8))
            exit(1)
        }
    }

    private static func input(limit:Int) throws -> Data {
        var bytes=Data()
        while let chunk=try FileHandle.standardInput.read(upToCount:65536), !chunk.isEmpty {
            guard bytes.count+chunk.count<=limit else { throw Atmosphere.Failure.invalid }
            bytes.append(chunk)
        }
        return bytes
    }

    static func run() async throws {
        var args = Array(CommandLine.arguments.dropFirst())
        guard !args.isEmpty else { throw Atmosphere.Failure.invalid }
        let command = args.removeFirst()
        let store = AtmosphereStore.local(
            home: FileManager.default.homeDirectoryForCurrentUser,
            environment: ProcessInfo.processInfo.environment)
        let hub = AudioHub(store: store)
        switch command {
        case "receive":
            let event=try JSONDecoder().decode(SonicEvent.self,from:input(limit:8192))
            await hub.send(event)
            await hub.wait()
        case "emit":
            guard (2...3).contains(args.count),let kind=SonicEvent.Kind(rawValue:args[0]) else {
                throw Atmosphere.Failure.invalid
            }
            let pid=args.count==3 ? Int32(args[2]) : nil
            try AgentEvents.publish(SonicEvent(kind,id:args[1],pid:pid))
        case "hook":
            guard args.count==1 else { throw Atmosphere.Failure.invalid }
            if args[0]=="cursor" || args[0]=="claude" {
                // Telemetry must never veto or modify an editor action.
                try? AgentEvents.hook(args[0],data:input(limit:8388608))
                print("{}")
            } else { try AgentEvents.hook(args[0],data:input(limit:65536)) }
        case "activity":
            await TerminalWatch(store: store).calibrate()
        case "watch":
            guard args.isEmpty else { throw Atmosphere.Failure.invalid }
            await TerminalWatch(store: store).run()
        case "connect" where args == ["terminals"], "disconnect" where args == ["terminals"]:
            guard let engine = Bundle.main.executableURL?.resolvingSymlinksInPath() else { throw Atmosphere.Failure.unavailable }
            if command == "connect" { try WatchAgent.connect(engine: engine) } else { try WatchAgent.disconnect() }
            print(WatchAgent.plist.path)
        case "follow":
            // claura follow <app-key|default> agents|commands|off
            guard args.count == 2, TerminalRules.modes.contains(args[1]) else { throw Atmosphere.Failure.invalid }
            var rules = store.rules()
            if args[0] == "default" { rules.fallback = args[1] } else { rules.apps[args[0].lowercased()] = args[1] }
            try store.saveRules(rules)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            FileHandle.standardOutput.write(try encoder.encode(rules) + Data([10]))
        case "connect","disconnect":
            guard args==["cursor"] else { throw Atmosphere.Failure.invalid }
            let cursor=ProcessInfo.processInfo.environment["CLAURA_CURSOR_DIR"].map { URL(fileURLWithPath:$0) }
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cursor")
            let path=cursor.appendingPathComponent("hooks.json")
            try CursorHooks.edit(at:path,connect:command=="connect")
            print(path.path)
        case "set", "mix":
            let output = try StudioCommands(store: store).edit(command, args)
            FileHandle.standardOutput.write(output + Data([10]))
        case "sessions","studio","status","on","off","mute","save","load","preset","regenerate","audition":
            let request:StudioCommands.Request
            if command=="studio" {
                request=try JSONDecoder().decode(StudioCommands.Request.self,from:input(limit:65536))
            } else {
                guard command == "audition" ? args.count <= 1 : args.count == (["save","load","preset"].contains(command) ? 1 : 0)
                else { throw Atmosphere.Failure.invalid }
                request=StudioCommands.Request(op:command,name:args.first)
            }
            let output=try StudioCommands(store:store).execute(request)
            FileHandle.standardOutput.write(output+Data([10]))
        case "render-cue":
            guard args.count == 3, args[1] == "--output" else { throw Atmosphere.Failure.invalid }
            let peak = try OfflineRenderer().writeCue(args[0], frequency: store.load().frequency,
                                                       to: URL(fileURLWithPath: args[2]))
            print(peak)
        case "terminals":
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            FileHandle.standardOutput.write(try encoder.encode(TerminalScan.terminals()) + Data([10]))
        case "list-presets":
            print(Atmosphere.elements.joined(separator: "\n"))
        case "stop", "stop-preview", "reload":
            let kind: SonicEvent.Kind = command == "stop" ? .stop : (command == "reload" ? .reload : .stopPreview)
            _ = AudioHub.forward(SonicEvent(kind, id: "cli"))
        case "event", "serve":
            guard args.count == 3, let kind = SonicEvent.Kind(rawValue: args[0]),
                let pid = Int32(args[2])
            else { throw Atmosphere.Failure.invalid }
            let event = SonicEvent(kind, id: args[1], pid: pid)
            if command == "event" {
                if !AudioHub.forward(event) { exit(3) }
            } else {
                await hub.send(event)
                await hub.wait()
            }
        case "play", "preview", "render", "benchmark":
            var flags: [String: String] = [:]
            while args.count >= 2 {
                let key = args.removeFirst()
                guard ["--preset", "--duration", "--output", "--seed", "--frequency", "--volume"].contains(key),
                    flags[key] == nil
                else { throw Atmosphere.Failure.invalid }
                flags[key] = args.removeFirst()
            }
            guard args.isEmpty else { throw Atmosphere.Failure.invalid }
            var config = try Atmosphere.element(flags["--preset"] ?? "earth")
            if let text = flags["--seed"] {
                guard let seed = UInt64(text) else { throw Atmosphere.Failure.invalid }
                config.seed = seed
            } else if command != "render" {
                config.seed = UInt64.random(in: 1...4_294_967_295)
            }
            if let text = flags["--frequency"] {
                guard let value = Double(text) else { throw Atmosphere.Failure.invalid }
                config.frequency = value
            }
            if let text = flags["--volume"] {
                guard let value = Double(text) else { throw Atmosphere.Failure.invalid }
                config.volume = value
            }
            _ = try config.validated()
            if command == "render" || command == "benchmark" {
                guard let path = flags["--output"], let seconds = Double(flags["--duration"] ?? "120")
                else { throw Atmosphere.Failure.invalid }
                let start = clock()
                let peak = try OfflineRenderer().write(config, seconds: seconds, to: URL(fileURLWithPath: path))
                let cpu = Double(clock() - start) / Double(CLOCKS_PER_SEC)
                var usage = rusage()
                getrusage(RUSAGE_SELF, &usage)
                print(
                    "{\"peak\":\(peak),\"cpuSeconds\":\(cpu),\"offlineCorePercent\":\(cpu*100/seconds),\"maxRSSBytes\":\(usage.ru_maxrss)}"
                )
                return
            }
            let current = try store.load()
            guard current.enabled && !current.muted else { throw Atmosphere.Failure.unavailable }
            await hub.send(SonicEvent(.preview, id: command == "play" ? "standalone" : "preview", options: config))
            await hub.wait()
        default: throw Atmosphere.Failure.invalid
        }
    }
}
