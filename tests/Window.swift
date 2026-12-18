import AppKit
import ScreenCaptureKit

@available(macOS 14.4, *)
@MainActor func windowTest(_ link: Link) async throws {
  let app = NSApplication.shared
  app.setActivationPolicy(.accessory)
  app.finishLaunching()
  let win = NSWindow(
    contentRect: NSRect(x: 40, y: 40, width: 640, height: 360), styleMask: [.titled],
    backing: .buffered, defer: false)
  win.title = "Med Cast · Test local"
  win.backgroundColor = NSColor(calibratedRed: 0.05, green: 0.13, blue: 0.21, alpha: 1)
  let label = NSTextField(labelWithString: "MED CAST")
  label.font = .boldSystemFont(ofSize: 46)
  label.textColor = .systemMint
  label.frame = NSRect(x: 0, y: 140, width: 640, height: 80)
  label.alignment = .center
  win.contentView?.addSubview(label)
  win.orderFrontRegardless()
  defer { win.orderOut(nil) }
  try await Task.sleep(nanoseconds: 300_000_000)
  let content = try await SCShareableContent.currentProcess
  guard let target = content.windows.first(where: { $0.windowID == win.windowNumber }) else {
    throw Failure("Fenêtre de test inaccessible")
  }
  var c = try Capture(link, 1280, 720, 30, 4_000_000)
  try await c.start(SCContentFilter(desktopIndependentWindow: target), 1280, 720, false)
  var rtt = 0
  for i in 0..<360 {
    if i == 180 && CommandLine.arguments.contains("--drop") {
      await c.stop()
      try link.text("540")
      c = try Capture(link, 960, 540, 30, 1_200_000)
      try await c.start(SCContentFilter(desktopIndependentWindow: target), 960, 540, false)
      print("540p")
    }
    label.stringValue = String(format: "MED CAST   %05.2f", Double(i) / 30)
    win.displayIfNeeded()
    try await Task.sleep(nanoseconds: 33_000_000)
    if i % 30 == 29 {
      let last = rtt
      rtt = try await Task.detached {
        let start = ProcessInfo.processInfo.systemUptime
        try link.text("PING \(last)")
        let msg = try link.message()
        let ms = Int(1000 * (ProcessInfo.processInfo.systemUptime - start))
        print("Fenêtre", msg, "RTT", ms)
        fflush(stdout)
        return ms
      }.value
    }
  }
  if CommandLine.arguments.contains("--drop") { link.stop() } else { try link.text("END") }
  await c.stop()
}
