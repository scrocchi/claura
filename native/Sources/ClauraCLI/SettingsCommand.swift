import ClauraKit
import Foundation

/// Scriptable equivalents of the Studio controls, with the same model validation.
extension StudioCommands {
    func edit(_ command: String, _ args: [String]) throws -> Data {
        let current = try store.load()
        let encoder = JSONEncoder()
        guard var object = try JSONSerialization.jsonObject(with: encoder.encode(current)) as? [String: Any]
        else { throw Atmosphere.Failure.invalid }
        func value(_ raw: String, for key: String) throws -> Any {
            if ["sound", "engine", "mode", "voice", "stopVoice", "inputVoice", "permissionVoice"].contains(key) { return raw }
            return try JSONSerialization.jsonObject(with: Data(raw.utf8), options: [.fragmentsAllowed])
        }
        switch command {
        case "set":
            guard args.count == 2 else { throw Atmosphere.Failure.invalid }
            if args[0] == "preset" { return try execute(Request(op: "preset", name: args[1])) }
            let key = args[0] == "noise" ? "pinkNoise" : args[0]
            guard object[key] != nil, !["channels", "seedPinned"].contains(key)
            else { throw Atmosphere.Failure.invalid }
            object[key] = try value(args[1], for: key)
            if key == "seed" { object["seedPinned"] = true }
        case "mix":
            let channels = ["strings","winds","brass","synth","rain","ocean","wind"]
            guard args.count == 3, let index = channels.firstIndex(of: args[0]),
                  var strips = object["channels"] as? [[String: Any]], strips[index][args[1]] != nil
            else { throw Atmosphere.Failure.invalid }
            strips[index][args[1]] = try value(args[2], for: args[1])
            object["channels"] = strips
        default: throw Atmosphere.Failure.invalid
        }
        let next = try JSONDecoder().decode(Atmosphere.self, from: JSONSerialization.data(withJSONObject: object))
        return try execute(Request(op: "update", config: next))
    }
}
