import SwiftUI
import WebKit

/// Locally loaded editor shared between the independent app and embedded sheets.
public struct StudioView:NSViewRepresentable {
    private let client:ClauraClient
    private let unavailable:String

    /// The host supplies its installation location and localized fallback.
    public init(client:ClauraClient, unavailable:String) {
        self.client=client
        self.unavailable=unavailable
    }

    /// Restrict requests to the local document and the fixed studio command.
    @MainActor public final class Coordinator:NSObject,WKScriptMessageHandlerWithReply,WKNavigationDelegate {
        let client:ClauraClient
        init(client:ClauraClient) { self.client=client }
        /// Block network requests and external navigation.
        public func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,
                            decisionHandler:@escaping @MainActor @Sendable (WKNavigationActionPolicy)->Void) {
            decisionHandler(action.request.url?.absoluteString=="about:blank" ? .allow : .cancel)
        }
        /// JSON is transmitted over standard input and output, never as a shell command.
        public func userContentController(_ userContentController:WKUserContentController,
            didReceive message:WKScriptMessage,replyHandler:@escaping @MainActor @Sendable (Any?,String?)->Void) {
            guard message.frameInfo.isMainFrame,let raw=message.body as? String,raw.utf8.count<=65536 else {
                replyHandler(nil,"invalid");return
            }
            let client=self.client
            Task { @MainActor in
                do {
                    let result=try await Task.detached(priority:.userInitiated) { try client.request(Data(raw.utf8)) }.value
                    replyHandler(String(decoding:result,as:UTF8.self),nil)
                } catch { replyHandler(nil,"invalid") }
            }
        }
    }

    /// Install the message bridge for this particular view.
    public func makeCoordinator()->Coordinator { Coordinator(client:client) }

    /// Load the current editor assets on each presentation, with no HTTP listener.
    public func makeNSView(context:Context)->WKWebView {
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(context.coordinator,contentWorld:.page,name:"claura")
        let view=WKWebView(frame:.zero,configuration:config)
        view.navigationDelegate=context.coordinator
        do {
            func read(_ file:String)throws->String {
                try String(contentsOf:client.studio.appendingPathComponent(file),encoding:.utf8)
            }
            let doc=try read("index.html")
                .replacingOccurrences(of:"/*STYLE*/",with:read("studio.css"))
                .replacingOccurrences(of:"/*LABELS*/",with:read("labels.json"))
                .replacingOccurrences(of:"/*SCRIPT*/",with:read("studio.js"))
            view.loadHTMLString(doc,baseURL:nil)
        } catch {
            let text=unavailable.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;")
            view.loadHTMLString("<body style='background:#101916;color:white;font:16px system-ui;padding:48px'>"+text+"</body>",baseURL:nil)
        }
        return view
    }

    /// The page owns transient control state between messages.
    public func updateNSView(_ view:WKWebView,context:Context) {}
}
