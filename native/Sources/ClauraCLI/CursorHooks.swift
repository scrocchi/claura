import Foundation
import ClauraKit

/// Opt-in user-level hooks. Remove only the exact command installed by this adapter.
struct CursorHooks {
    static let events=["sessionStart","beforeSubmitPrompt","preToolUse","postToolUse","postToolUseFailure",
                       "subagentStart","subagentStop","stop","sessionEnd"]
    static let command="\"$HOME/.local/bin/claura-engine\" hook cursor"

    static func edit(at file:URL,connect:Bool) throws {
        let fm=FileManager.default
        let exists=fm.fileExists(atPath:file.path)
        if !connect && !exists { return }
        let original=exists ? try Data(contentsOf:file) : Data(#"{"version":1,"hooks":{}}"#.utf8)
        guard var config=try JSONSerialization.jsonObject(with:original) as? [String:Any],
              (config["version"] == nil || config["version"] as? Int == 1),
              var hooks=(config["hooks"] ?? [String:Any]()) as? [String:Any] else { throw Atmosphere.Failure.invalid }
        var changed=false
        for event in events {
            guard var entries=(hooks[event] ?? [[String:Any]]()) as? [[String:Any]] else {
                throw Atmosphere.Failure.invalid
            }
            let prior=entries.count
            if connect {
                if !entries.contains(where: { $0["command"] as? String == command }) {
                    entries.append(["command":command])
                }
            } else { entries.removeAll { $0["command"] as? String == command && $0.count==1 } }
            if entries.count != prior {
                changed=true
                hooks[event]=entries.isEmpty ? nil : entries
            }
        }
        guard changed else { return }
        config["version"]=1
        config["hooks"]=hooks
        try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        if exists {
            guard (try file.resourceValues(forKeys:[.isSymbolicLinkKey])).isSymbolicLink != true,
                  try Data(contentsOf:file)==original else { throw Atmosphere.Failure.invalid }
            let backup=file.appendingPathExtension("before-claura")
            if !fm.fileExists(atPath:backup.path) { try original.write(to:backup,options:.withoutOverwriting) }
        }
        try JSONSerialization.data(withJSONObject:config,options:[.prettyPrinted,.sortedKeys]).write(to:file,options:.atomic)
    }
}
