import SwiftUI
import AppKit
import Combine

// MARK: - Talks to the Apple Music app
final class MusicSync: ObservableObject {
    @Published var title = "Nothing playing"
    @Published var artist = "—"
    @Published var artwork: NSImage?
    @Published var isPlaying = false
    @Published var progress = 0.0
    @Published var dragging = false

    private var duration = 0.0
    private var lastKey = ""
    private var timer: Timer?
    private let artPath = NSTemporaryDirectory() + "cdplayer_art"

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }

    @discardableResult
    private func run(_ source: String) -> String {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return result?.stringValue ?? ""
    }

    func refresh() {
        let out = run("""
        if application "Music" is not running then return "stopped"
        tell application "Music"
            set s to player state as text
            if s is "stopped" then return "stopped"
            set t to current track
            return s & "||" & (name of t) & "||" & (artist of t) & "||" & (player position as text) & "||" & ((duration of t) as text)
        end tell
        """)

        let parts = out.components(separatedBy: "||")
        guard parts.count == 5 else {
            title = "Nothing playing"; artist = "—"; artwork = nil
            isPlaying = false; if !dragging { progress = 0 }; lastKey = ""
            return
        }

        isPlaying = parts[0] == "playing"
        title = parts[1]
        artist = parts[2]
        let pos = Double(parts[3].replacingOccurrences(of: ",", with: ".")) ?? 0
        duration = Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0
        if !dragging, duration > 0 { progress = pos / duration }

        let key = parts[1] + parts[2]
        if key != lastKey {
            lastKey = key
            loadArtwork()
        }
    }

    private func loadArtwork() {
        let r = run("""
        tell application "Music"
            try
                set d to data of artwork 1 of current track
                set f to open for access POSIX file "\(artPath)" with write permission
                set eof f to 0
                write d to f
                close access f
                return "ok"
            on error
                try
                    close access POSIX file "\(artPath)"
                end try
                return "none"
            end try
        end tell
        """)
        if r == "ok", let data = FileManager.default.contents(atPath: artPath) {
            artwork = NSImage(data: data)
        } else {
            artwork = nil
        }
    }

    private func tell(_ cmd: String) {
        run("tell application \"Music\" to \(cmd)")
        refresh()
    }

    func playPause() { tell("playpause") }
    func next()      { tell("next track") }
    func previous()  { tell("previous track") }
    func stop()      { tell("stop") }
    func openMusic() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Music.app"))
    }

    func seek(to value: Double) {
        guard duration > 0 else { return }
        tell("set player position to \(value * duration)")
    }
}


// MARK: - Win98 look
struct Bevel: ViewModifier {
    var inset = false
    func body(content: Content) -> some View {
        content.overlay(
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                let light = Color(white: 0.8)
                let dark = Color(white: 0.35)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h))
                    p.addLine(to: CGPoint(x: 0, y: 0))
                    p.addLine(to: CGPoint(x: w, y: 0))
                }.stroke(inset ? dark : light, lineWidth: 2)
                Path { p in
                    p.move(to: CGPoint(x: w, y: 0))
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.addLine(to: CGPoint(x: 0, y: h))
                }.stroke(inset ? light : dark, lineWidth: 2)
            }
        )
    }
}

extension View {
    func bevel(inset: Bool = false) -> some View { modifier(Bevel(inset: inset)) }
}

struct RetroButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 72, height: 30)
            .background(    Color(white: 0.72))
            .bevel(inset: configuration.isPressed)
    }
}

struct DragArea: NSViewRepresentable {
    class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

// Slider with a thin groove and a square bevelled handle, like the original
struct RetroSlider: View {
    @Binding var value: Double
    var onEditing: (Bool) -> Void

    var body: some View {
        GeometryReader { g in
            let thumbW: CGFloat = 16
            let x = CGFloat(value) * (g.size.width - thumbW)
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(white: 0.45)).frame(height: 2)
                Rectangle().fill(Color(white: 0.5)).frame(height: 1).offset(y: 2)
                Rectangle()
                    .fill(    Color(white: 0.72))
                    .frame(width: thumbW, height: 26)
                    .bevel()
                    .offset(x: x)
            }
            .frame(height: g.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        onEditing(true)
                        let p = (v.location.x - thumbW / 2) / (g.size.width - thumbW)
                        value = min(max(Double(p), 0), 1)
                    }
                    .onEnded { _ in onEditing(false) }
            )
        }
        .frame(height: 28)
    }
}

struct RetroField: View {
    let label: String
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(white: 0.85))
                .lineLimit(1)
                .fixedSize()
                .frame(width: 70, alignment: .trailing)
            HStack {
                Text(text)
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundColor(.black)
                    .lineLimit(1)
                Spacer()
                Text("<D:>").font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.black)
                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: 8)).foregroundColor(.black)
                    .frame(width: 18, height: 22)
                    .background(    Color(white: 0.72))
                    .bevel()
            }
            .padding(.horizontal, 6)
            .frame(height: 34)
            .background(Color(white: 0.84))
            .bevel(inset: true)
        }
    }
}

// MARK: - Turns the window into a widget
struct WindowConfigurator: NSViewRepresentable {
    let mode: Int   // 0 = stay on desktop, 1 = normal window, 2 = always on top

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { configure(v.window) }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { configure(nsView.window) }
    }

    private func configure(_ w: NSWindow?) {
        guard let w = w else { return }
        w.styleMask = [.borderless, .resizable]
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = true
        w.isMovableByWindowBackground = true
        w.standardWindowButton(.closeButton)?.isHidden = true
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.contentAspectRatio = NSSize(width: 640, height: 230)
        w.minSize = NSSize(width: 320, height: 115)

        switch mode {
        case 0:
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            w.collectionBehavior = [.canJoinAllSpaces, .stationary]
        case 2:
            w.level = .floating
            w.collectionBehavior = [.canJoinAllSpaces, .stationary]
        default:
            w.level = .normal
            w.collectionBehavior = []
        }
    }
}

// MARK: - Main view
struct ContentView: View {
    @StateObject private var music = MusicSync()
    @AppStorage("windowMode") private var mode = 0
    @State private var dragStartMouse: NSPoint?
    @State private var dragStartOrigin: NSPoint?

    var body: some View {
        GeometryReader { g in
            player
                .scaleEffect(min(g.size.width / 640, g.size.height / 230))
                .frame(width: g.size.width, height: g.size.height)
        }
        .ignoresSafeArea()
        .background(WindowConfigurator(mode: mode))
        .contextMenu {
            Button(mode == 0 ? "✓ Stay on desktop" : "Stay on desktop") { mode = 0 }
            Button(mode == 2 ? "✓ Always on top" : "Always on top") { mode = 2 }
            Button(mode == 1 ? "✓ Normal window" : "Normal window") { mode = 1 }
            Divider()
            Button("Quit") { NSApp.terminate(nil) }
        }
    }

    var player: some View {
        VStack(spacing: 0) {
            titleBar

            HStack(alignment: .top, spacing: 16) {
                Group {
                    if let art = music.artwork {
                        Image(nsImage: art).resizable().scaledToFill()
                    } else {
                        Color(white: 0.1)
                            .overlay(Image(systemName: "music.note")
                                .font(.largeTitle).foregroundColor(.gray))
                    }
                }
                .frame(width: 130, height: 130)
                .clipped()

                VStack(spacing: 8) {
                    RetroField(label: "Artist:", text: music.artist)
                    RetroField(label: "Track:", text: music.title)

                    RetroSlider(value: $music.progress) { editing in
                        music.dragging = editing
                        if !editing { music.seek(to: music.progress) }
                    }

                    HStack(spacing: 4) {
                        Button { music.previous() } label: { Image(systemName: "backward.fill") }
                        Button { music.next() } label: { Image(systemName: "forward.fill") }
                        Button { music.playPause() } label: {
                            Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                        }
                        Button { music.stop() } label: { Image(systemName: "stop.fill") }
                        Button { music.openMusic() } label: { Image(systemName: "music.note.list") }
                    }
                    .buttonStyle(RetroButtonStyle())
                    .foregroundColor(.black)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.13))
        }
        .padding(4)
        .background(    Color(white: 0.72))
        .bevel()
        .frame(width: 640, height: 230)
    }

    func titleButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(.black)
                .frame(width: 20, height: 18)
        }
        .buttonStyle(.plain)
        .background(    Color(white: 0.72))
        .bevel()
    }

    var titleBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "opticaldisc.fill")
            Text("CD Player").font(.system(size: 15, weight: .bold))
            Spacer()
            titleButton("minus") { NSApp.keyWindow?.miniaturize(nil) }
            titleButton("square") { NSApp.keyWindow?.zoom(nil) }
            titleButton("xmark") { NSApp.terminate(nil) }
        }
        .foregroundColor(Color(white: 0.85))
        .padding(.horizontal, 6)
        .frame(height: 28)
        .background(
            LinearGradient(colors: [Color(red: 0.08, green: 0.14, blue: 0.38),
                                    Color(red: 0.25, green: 0.45, blue: 0.68)],
                           startPoint: .leading, endPoint: .trailing)
        )
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard let w = NSApp.windows.first(where: { $0.isVisible }) else { return }
                    let m = NSEvent.mouseLocation
                    if dragStartMouse == nil {
                        dragStartMouse = m
                        dragStartOrigin = w.frame.origin
                    }
                    guard let sm = dragStartMouse, let so = dragStartOrigin else { return }
                    w.setFrameOrigin(NSPoint(x: so.x + (m.x - sm.x),
                                             y: so.y + (m.y - sm.y)))
                }
                .onEnded { _ in
                    dragStartMouse = nil
                    dragStartOrigin = nil
                }
        )
    }
}

#Preview { ContentView() }
