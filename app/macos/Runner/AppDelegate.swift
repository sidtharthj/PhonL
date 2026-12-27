import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var asked = false

  /// Playing on from the menu bar only hides the window, which does not count as closing it.
  /// Asked for once at most, and for the device's own window only. While Flutter is still writing
  /// everything down, any other window that goes, such as the icon in the menu bar, would bring a second
  /// request, and Flutter answers that by ending the app at once.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    guard !asked, MainFlutterWindow.isGone else { return false }
    asked = true
    return true
  }

  /// A click on the Dock icon brings back a hidden window.
  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows visible: Bool
  ) -> Bool {
    if !visible, let window = mainFlutterWindow {
      if window.isMiniaturized { window.deminiaturize(nil) }
      window.makeKeyAndOrderFront(nil)
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
