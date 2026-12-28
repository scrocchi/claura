import AppKit
import SwiftUI
import ClauraClient

/// Closing the editor pauses the sound; opening it resumes. Sessions keep being followed.
final class DesktopDelegate:NSObject,NSApplicationDelegate {
    static let client=ClauraClient(home:FileManager.default.homeDirectoryForCurrentUser,
                                   environment:ProcessInfo.processInfo.environment)
    func applicationDidFinishLaunching(_ notification:Notification) { Self.client.setPaused(false) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { true }
    func applicationWillTerminate(_ notification:Notification) { Self.client.setPaused(true) }
}

@main
struct Desktop:App {
    @NSApplicationDelegateAdaptor(DesktopDelegate.self) private var delegate
    var body:some Scene {
        Window("Claura",id:"studio") {
            StudioView(client:DesktopDelegate.client,unavailable:"Claura · Studio")
                .frame(minWidth:700,minHeight:560)
                .preferredColorScheme(.dark)
        }.defaultSize(width:1130,height:850)
    }
}
