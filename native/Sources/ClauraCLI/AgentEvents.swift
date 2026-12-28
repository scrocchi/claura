import Foundation
import ClauraKit
import ClauraTransport
import ClauraScan

/// Extract a fixed semantic vocabulary. Never retain or send a prompt or tool argument.
struct AgentEvents {
    private static let allowed: Set<SonicEvent.Kind> = [
        .start,.prompt,.planning,.thinking,.reading,.writing,.tool,.subagentStart,.subagentStop,
        .complete,.input,.permission,.idle,.end,.error
    ]

    static func publish(_ event: SonicEvent) throws {
        guard allowed.contains(event.kind), !event.id.isEmpty, event.id.utf8.count<=128,
              event.id.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) || [45,46,95,58].contains($0) })
        else { throw Atmosphere.Failure.invalid }
        try dispatch(event,start: ![.idle,.complete,.error,.end,.subagentStop].contains(event.kind))
    }

    static func dispatch(_ event: SonicEvent,start: Bool) throws {
        guard let executable=Bundle.main.executableURL else { throw Atmosphere.Failure.unavailable }
        try ClauraTransport.publish(JSONEncoder().encode(event),engine:executable.resolvingSymlinksInPath(),start:start)
    }

    static func hook(_ provider:String, data:Data) throws {
        guard ["cursor","claude","generic"].contains(provider),
              let obj=try JSONSerialization.jsonObject(with:data) as? [String:Any] else {
            throw Atmosphere.Failure.invalid
        }
        if provider=="generic" {
            guard let raw=obj["kind"] as? String, let kind=SonicEvent.Kind(rawValue:raw),
                  let id=obj["id"] as? String else { throw Atmosphere.Failure.invalid }
            try publish(SonicEvent(kind,id:id))
            return
        }
        guard let raw=obj["hook_event_name"] as? String,
              let id=(obj["conversation_id"] ?? obj["session_id"]) as? String, !id.isEmpty else { return }
        let kind:SonicEvent.Kind
        let tool = (obj["tool_name"] as? String ?? "").lowercased()
        let asks = ["askuserquestion","askquestion","ask_user_question","request_user_input"].contains(tool)
        switch raw.lowercased() {
        case "sessionstart": kind = .start
        case "beforesubmitprompt","userpromptsubmit": kind = .prompt
        case "askuserquestion", "requestuserinput": kind = .input
        case "pretooluse" where asks: kind = .input
        case "pretooluse":
            switch tool {
            case "read","readfile","read_file","grep","glob","listdir","websearch": kind = .reading
            case "edit","write","multiedit","strreplace","applypatch","write_file": kind = .writing
            case "enterplanmode","exitplanmode","todowrite","createplan": kind = .planning
            default: kind = .tool
            }
        case "posttooluse","afteragentthought": kind = .thinking
        case "afterfileedit": kind = .writing
        case "subagentstart": kind = .subagentStart
        case "subagentstop": kind = .subagentStop
        case "posttoolusefailure","stopfailure": kind = .error
        case "permissionrequest": kind = asks ? .input : .permission
        case "notification":
            switch obj["notification_type"] as? String {
            case "permission_prompt": kind = asks ? .input : .permission
            case "elicitation_dialog": kind = .input
            default: kind = .idle
            }
        case "stop": kind = (obj["status"] as? String)=="error" ? .error : .complete
        case "sessionend": kind = .end
        default: return
        }
        // In a terminal, share the scanner's identity so hooks and heartbeats are one session.
        if let terminal = TerminalScan.identifierForAncestor() {
            try publish(SonicEvent(kind,id:terminal))
            return
        }
        let token=id.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        try publish(SonicEvent(kind,id:provider+"-"+String(token,radix:16)))
    }
}
