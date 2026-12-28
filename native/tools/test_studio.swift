import AppKit
import SwiftUI
import WebKit
import ClauraClient

/// Exercise the actual embedded bridge and installed auxiliary executable.
@main
enum StudioSmoke {
    @MainActor static func webView(_ view: NSView) -> WKWebView? {
        if let web = view as? WKWebView { return web }
        for child in view.subviews {
            if let found = webView(child) { return found }
        }
        return nil
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let env = ProcessInfo.processInfo.environment
        let home = URL(fileURLWithPath: CommandLine.arguments[1])
        precondition(env["CLAURA_DATA"] == home.appendingPathComponent("data").path)
        let client = ClauraClient(home: home, environment: env)
        guard client.engine.resolvingSymlinksInPath().path == home.appendingPathComponent("Applications/Claura.app/Contents/MacOS/claura-engine").resolvingSymlinksInPath().path else { print("Bad lookup",client.engine.path,home.path);exit(1) }
        let editor = StudioView(client: client, unavailable: "missing")
        let window = NSWindow(contentRect: NSRect(x:0,y:0,width:900,height:790),
                              styleMask:[.titled], backing:.buffered, defer:false)
        window.contentView = NSHostingView(rootView: editor)
        window.contentView?.layoutSubtreeIfNeeded()
        Task { @MainActor in
            do {
                for _ in 0..<100 {
                    try await Task.sleep(for: .milliseconds(150))
                    guard let page = webView(window.contentView!) else { continue }
                    let ready = try await page.evaluateJavaScript("document.querySelectorAll('details').length") as? Int
                    if ready != 7 { continue }
                    let value = try await page.callAsyncJavaScript("""
                        if(document.body.scrollWidth > innerWidth) throw Error('overflow');
                        document.querySelector('[data-preset=water]').click();
                        await serial;
                        document.querySelector('[data-mute="1"]').click();
                        await serial;
                        document.querySelector('[data-tab=advanced]').click();
                        const f = document.querySelector('[data-key=warmth]');
                        f.value=44;
                        for(const name of ['input','change']) f.dispatchEvent(new Event(name,{bubbles:true}));
                        await serial;
                        document.querySelector('[data-tab=alerts]').click();
                        if(document.querySelectorAll('[data-op=audition]').length!==3) throw Error('cue count');
                        for (const [key,voice] of [['stopVoice','wood'],['inputVoice','bells'],['permissionVoice','droplets']]) {
                            const field=document.querySelector('[data-key='+key+']');
                            field.value=voice;
                            field.dispatchEvent(new Event('change',{bubbles:true}));
                            await serial;
                        }
                        await refreshSessions();
                        if(!document.querySelector('[data-pick="first"]')) throw Error('no session');
                        document.querySelector('[data-pick="first"]').click();
                        await serial;
                        document.querySelector('[data-preset=fire]').click();
                        await serial;
                        document.querySelector('#sessionMute').click();
                        await serial;
                        const main = document.querySelector('main');
                        if(main.scrollWidth > main.clientWidth) throw Error('session editor overflow');
                        if(!state.sessionMuted || !cfg.muted || cfg.preset!=='fire') throw Error('profile');
                        document.querySelector('[data-pick="second"]').click();
                        await serial;
                        if(state.sessionMuted || cfg.preset!=='water' || !cfg.muted) throw Error('isolation');
                        document.querySelector('[data-pick="first"]').click();
                        await serial;
                        document.querySelector('#resetSession').click();
                        await serial;
                        if(state.custom || state.sessionMuted || cfg.preset!=='water') throw Error('reset');
                        document.querySelector('[data-pick=""]').click();
                        await serial;
                        const actual=JSON.parse(await window.webkit.messageHandlers.claura.postMessage('{"op":"status"}'));
                        return actual.config.preset==='water' && actual.config.channels[1].muted &&
                            actual.config.warmth===44 && actual.config.inputVoice==='bells' &&
                            actual.config.stopVoice==='wood' && actual.config.permissionVoice==='droplets' && document.body.scrollWidth<=innerWidth;
                        """, arguments: [:], in: nil, contentWorld: .page)
                    guard value as? Bool == true else { break }
                    print("PASS WebKit, 7 mixer strips, preset, mute, live slider and three independent cues, per-session settings, mute and reset")
                    exit(0)
                }
                print("Studio did not finish its control sequence")
            } catch { print(error) }
            exit(1)
        }
        withExtendedLifetime(window) { app.run() }
    }
}
