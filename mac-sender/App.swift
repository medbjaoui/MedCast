import ScreenCaptureKit
import SwiftUI
import VideoToolbox

func askPIN() throws -> String {
  try DispatchQueue.main.sync {
    NSApp.activate(ignoringOtherApps: true)
    let a = NSAlert()
    a.messageText = "Jumeler la TV"
    a.informativeText = "Saisissez les quatre chiffres affichés sur la TV."
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 28))
    a.accessoryView = field
    a.addButton(withTitle: "Jumeler")
    a.addButton(withTitle: "Annuler")
    a.window.initialFirstResponder = field
    guard a.runModal() == .alertFirstButtonReturn,
      field.stringValue.range(of: "^[0-9]{4}$", options: .regularExpression) != nil
    else { throw Failure("Jumelage annulé") }
    return field.stringValue
  }
}
struct Source: Identifiable {
  let id: String, name: String, filter: SCContentFilter
}
@MainActor final class Model: NSObject, ObservableObject {
  @Published var ip = UserDefaults.standard.string(forKey: "ip") ?? ""
  @Published var devices = [String: String]()
  @Published var sources = [Source]()
  @Published var selected = ""
  @Published var audio = false
  @Published var quality = 1
  @Published var active = false
  @Published var state = "Ouvrez Med Cast TV sur votre téléviseur."
  @Published var stats = ""
  @Published var showStats = true
  private var link: Link?
  private var task: Task<Void, Never>?
  @available(macOS 14, *)
  func chooseSource() {
    let picker = SCContentSharingPicker.shared
    picker.remove(self)
    picker.add(self)
    var config = SCContentSharingPickerConfiguration()
    config.allowedPickerModes = [.singleDisplay, .singleWindow]
    config.allowsChangingSelectedContent = false
    picker.defaultConfiguration = config
    picker.isActive = true
    picker.present()
  }
  func refresh() {
    Task {
      let results = await Task.detached { discover() }.value
      devices = results
      if ip.isEmpty, let first = results.keys.sorted().first { ip = first }
    }
    Task {
      do {
        let c = try await SCShareableContent.excludingDesktopWindows(
          true, onScreenWindowsOnly: true)
        sources = c.displays.enumerated().map { i, d in
          Source(
            id: "d\(d.displayID)", name: "Écran \(i+1) · \(d.width) × \(d.height)",
            filter: SCContentFilter(display: d, excludingWindows: []))
        }
        for w in c.windows where w.windowLayer == 0 && w.frame.width > 100 && w.frame.height > 80 {
          guard let app = w.owningApplication, let title = w.title, !title.isEmpty else { continue }
          sources.append(
            Source(
              id: "w\(w.windowID)", name: app.applicationName + " · " + title,
              filter: SCContentFilter(desktopIndependentWindow: w)))
        }
        if !sources.contains(where: { $0.id == selected }) { selected = sources.first?.id ?? "" }
        if !active { state = "Prêt à partager" }
      } catch {
        if #available(macOS 14, *) {
          if selected.isEmpty {
            state = "Cliquez sur Choisir avec macOS pour autoriser une fenêtre ou un écran."
          }
          return
        }
        state =
          "Autorisez Med Cast dans Réglages Système → Confidentialité et sécurité → Enregistrement de l’écran et de l’audio système, puis relancez l’application."
      }
    }
  }
  func stop() {
    task?.cancel()
    link?.stop()
    state = "Arrêt…"
  }
  func start() {
    guard !active, let source = sources.first(where: { $0.id == selected }) else { return }
    active = true
    stats = ""
    state = "Connexion…"
    let host = ip.trimmingCharacters(in: .whitespacesAndNewlines)
    let sound = audio
    var q = Quality(quality)
    task = Task {
      var cap: Capture?
      let output = Output()
      defer { output.restore() }
      do {
        let conn = try await Task.detached { try Link(ip: host) }.value
        link = conn
        try Task.checkCancellation()
        try await Task.detached { try pair(conn, pin: askPIN) }.value
        UserDefaults.standard.set(host, forKey: "ip")
        try Task.checkCancellation()
        if sound { try output.silence() }
        var rtt = 0
        while !Task.isCancelled {
          let h = q.height
          let w = h * 16 / 9
          try conn.text(String(h))
          let c = try Capture(conn, w, h, q.fps, q.bits)
          cap = c
          try await c.start(source.filter, w, h, sound)
          state = "En direct  •  \(h)p\(q.fps)  •  \(host)"
          var prev = ProcessInfo.processInfo.systemUptime
          while !Task.isCancelled {
            try await Task.sleep(nanoseconds: 1_000_000_000)
            if sound { try output.verify() }
            let last = rtt
            let (values, elapsed) = try await Task.detached { () throws -> ([Int], Int) in
              let start = ProcessInfo.processInfo.systemUptime
              try conn.text("PING \(last)")
              let v = try conn.message().split(separator: " ").compactMap { Int($0) }
              guard v.count == 4 else { throw Failure("Statistiques invalides") }
              return (v, Int(1000 * (ProcessInfo.processInfo.systemUptime - start)))
            }.value
            rtt = elapsed
            let now = ProcessInfo.processInfo.systemUptime
            let dt = max(0.01, now - prev)
            prev = now
            stats = String(
              format: "%.1f i/s   %.2f Mbit/s   RTT %d ms   %d perdues", Double(values[0]) / dt,
              Double(values[1]) * 8e-6 / dt, rtt, values[2])
            if q.update(rtt, values[2], values[3]) {
              if q.height != h { break }
              try check(
                VTSessionSetProperty(
                  c.video.session, key: kVTCompressionPropertyKey_AverageBitRate,
                  value: q.bits as NSNumber))
            }
          }
          await c.stop()
          cap = nil
        }
      } catch { state = error.localizedDescription }
      await cap?.stop()
      if let link { try? link.text("END") }
      link?.stop()
      link = nil
      if Task.isCancelled { state = "Partage arrêté" }
      active = false
      task = nil
    }
  }
}

struct Panel: View {
  @ObservedObject var model: Model
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Image(systemName: "rectangle.on.rectangle").font(.largeTitle).foregroundStyle(.mint)
        Text("Med Cast").font(.largeTitle.bold())
        Spacer()
        Button {
          model.refresh()
        } label: {
          Label("Actualiser", systemImage: "arrow.clockwise")
        }.disabled(model.active)
      }
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          TextField("Adresse IP de la TV", text: $model.ip).textFieldStyle(.roundedBorder)
          Menu("TV détectées") {
            ForEach(model.devices.keys.sorted(), id: \.self) { ip in
              Button((model.devices[ip] ?? "") + " · " + ip) {
                model.ip = ip
                model.start()
              }
            }
          }.disabled(model.devices.isEmpty || model.selected.isEmpty).frame(width: 150)
        }
        Picker("Source", selection: $model.selected) {
          if model.sources.isEmpty { Text("Aucune source").tag("") }
          ForEach(model.sources) { Text($0.name).lineLimit(1).tag($0.id) }
        }
        if #available(macOS 14, *) {
          Button("Choisir avec macOS…") { model.chooseSource() }
        }
        Picker("Qualité", selection: $model.quality) {
          Text("Économie · 2 Mb/s").tag(0)
          Text("Normal · 4 Mb/s").tag(1)
          Text("Fluide · 6 Mb/s").tag(2)
        }.pickerStyle(.segmented)
        Picker("Sortie audio", selection: $model.audio) {
          Text("Mac uniquement").tag(false)
          Text("TV uniquement").tag(true)
        }.pickerStyle(.segmented)
      }.disabled(model.active)
      Divider()
      HStack {
        Text(model.state).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer()
        Button(model.active ? "Arrêter" : "Partager") {
          if model.active { model.stop() } else { model.start() }
        }.controlSize(.large).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          .disabled(!model.active && (model.ip.isEmpty || model.selected.isEmpty))
      }
      DisclosureGroup("Statistiques", isExpanded: $model.showStats) {
        Text(model.stats.isEmpty ? "Mesures disponibles pendant le partage" : model.stats).font(
          .system(.callout, design: .monospaced)
        ).padding(.top, 6)
      }
    }.padding(26).frame(width: 550).onAppear { model.refresh() }
  }
}
@main struct MedCastApp: App {
  @StateObject var model = Model()
  @Environment(\.openWindow) var openWindow
  var body: some Scene {
    Window("Med Cast", id: "main") { Panel(model: model) }.windowResizability(.contentSize)
    MenuBarExtra("Med Cast", systemImage: model.active ? "tv.fill" : "tv") {
      Button("Afficher Med Cast") {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
      }
      if model.active { Button("Arrêter") { model.stop() } }
      Button("Quitter") {
        model.stop()
        NSApp.terminate(nil)
      }
    }
  }
}

@available(macOS 14, *)
extension Model: SCContentSharingPickerObserver {
  nonisolated func contentSharingPicker(
    _ picker: SCContentSharingPicker, didCancelFor stream: SCStream?
  ) {
    Task { @MainActor in if !active { state = "Sélection annulée" } }
  }
  nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
    Task { @MainActor in state = error.localizedDescription }
  }
  nonisolated func contentSharingPicker(
    _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?
  ) {
    Task { @MainActor in
      guard !active else { return }
      sources.removeAll { $0.id == "system" }
      sources.append(
        Source(
          id: "system",
          name: filter.style == .display ? "Écran choisi dans macOS" : "Fenêtre choisie dans macOS",
          filter: filter))
      selected = "system"
      state = "Prêt à partager"
    }
  }
}
