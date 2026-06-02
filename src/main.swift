import Cocoa
import WebKit
import Darwin
import AVFoundation

// MARK: - PTY (forkpty + ioctl wrapper)

@_silgen_name("forkpty")
func c_forkpty(_ amaster: UnsafeMutablePointer<Int32>,
               _ name: UnsafeMutablePointer<CChar>?,
               _ termp: UnsafeMutablePointer<termios>?,
               _ winp: UnsafeMutablePointer<winsize>?) -> pid_t

// _IOW('t', 103, struct winsize) — winsize is 8 bytes
let TIOCSWINSZ_VAL: UInt = 0x80087467

final class PTY {
    let id: String
    let masterFD: Int32
    let pid: pid_t
    private var readSource: DispatchSourceRead?
    // Serial queue so async writes from the bridge stay ordered and don't
    // block the main thread when the PTY's input buffer is full.
    let writeQueue: DispatchQueue
    var onData: ((Data) -> Void)?
    var onExit: ((Int32) -> Void)?
    private var exited = false

    init?(id: String, shell: String, args: [String], cwd: String,
          env: [String: String], cols: UInt16, rows: UInt16) {
        self.id = id
        self.writeQueue = DispatchQueue(label: "com.chatterminal.pty.write.\(id)")
        var ws = winsize(ws_row: rows, ws_col: cols, ws_xpixel: 0, ws_ypixel: 0)
        var master: Int32 = -1
        let pid = c_forkpty(&master, nil, nil, &ws)
        if pid == 0 {
            // child
            _ = chdir(cwd)
            for (k, v) in env {
                _ = setenv(k, v, 1)
            }
            var argv: [UnsafeMutablePointer<CChar>?] = ([shell] + args).map { strdup($0) }
            argv.append(nil)
            _ = argv.withUnsafeMutableBufferPointer { buf in
                execv(shell, buf.baseAddress!)
            }
            _exit(127)
        } else if pid > 0 {
            self.masterFD = master
            self.pid = pid
            startReading()
            watchExit()
        } else {
            return nil
        }
    }

    private func startReading() {
        let q = DispatchQueue.global(qos: .userInitiated)
        let src = DispatchSource.makeReadSource(fileDescriptor: masterFD, queue: q)
        src.setEventHandler { [weak self] in
            guard let self = self else { return }
            var buf = [UInt8](repeating: 0, count: 8192)
            let n = read(self.masterFD, &buf, buf.count)
            if n > 0 {
                let data = Data(bytes: buf, count: n)
                DispatchQueue.main.async { self.onData?(data) }
            } else if n == 0 {
                src.cancel()
            } else {
                if errno != EAGAIN && errno != EINTR {
                    src.cancel()
                }
            }
        }
        src.setCancelHandler { [weak self] in
            guard let self = self else { return }
            close(self.masterFD)
        }
        src.resume()
        readSource = src
    }

    private func watchExit() {
        let q = DispatchQueue.global(qos: .background)
        q.async { [weak self] in
            guard let self = self else { return }
            var status: Int32 = 0
            _ = waitpid(self.pid, &status, 0)
            DispatchQueue.main.async {
                self.exited = true
                let code = (status >> 8) & 0xff
                self.onExit?(code)
                self.readSource?.cancel()
            }
        }
    }

    func write(_ data: Data) {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            var remaining = data.count
            while remaining > 0 {
                let n = Darwin.write(masterFD, base.advanced(by: offset), remaining)
                if n > 0 {
                    offset += n
                    remaining -= n
                    continue
                }
                if n < 0 {
                    let err = errno
                    // Interrupted by a signal — retry. The original loop broke
                    // here and silently dropped the rest of the payload, which
                    // is one cause of long-input truncation when sending via
                    // Cmd+Enter.
                    if err == EINTR { continue }
                    // PTY input buffer full — give the slave time to drain.
                    if err == EAGAIN || err == EWOULDBLOCK {
                        usleep(2000)
                        continue
                    }
                }
                break
            }
        }
    }

    func resize(cols: UInt16, rows: UInt16) {
        var ws = winsize(ws_row: rows, ws_col: cols, ws_xpixel: 0, ws_ypixel: 0)
        _ = ioctl(masterFD, TIOCSWINSZ_VAL, &ws)
    }

    func kill() {
        if !exited {
            _ = Darwin.kill(pid, SIGHUP)
        }
    }
}

// MARK: - JSON helpers

func jsString(_ s: String) -> String {
    let data = (try? JSONSerialization.data(withJSONObject: [s], options: [.fragmentsAllowed])) ?? Data("[\"\"]".utf8)
    let str = String(data: data, encoding: .utf8) ?? "[\"\"]"
    return String(str.dropFirst().dropLast())
}

func jsonEncode(_ v: Any) -> String {
    if v is NSNull { return "null" }
    if let s = v as? String { return jsString(s) }
    if let n = v as? Int { return String(n) }
    if let n = v as? Int32 { return String(n) }
    if let n = v as? Double { return String(n) }
    if let b = v as? Bool { return b ? "true" : "false" }
    let data = (try? JSONSerialization.data(withJSONObject: [v], options: [.fragmentsAllowed])) ?? Data("[null]".utf8)
    let str = String(data: data, encoding: .utf8) ?? "[null]"
    return String(str.dropFirst().dropLast())
}

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    var ptys: [String: PTY] = [:]
    var audioRecorder: AVAudioRecorder?
    var audioRecordingURL: URL?
    var lastTranscribedAudioURL: URL?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Build menu bar (so cmd+q, cmd+c, cmd+v work)
        buildMenu()

        let frame = NSRect(x: 0, y: 0, width: 1200, height: 800)
        window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Chat Terminal"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = false
        window.backgroundColor = NSColor(srgbRed: 0.04, green: 0.04, blue: 0.04, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = NSSize(width: 700, height: 400)
        window.center()
        NSApp.appearance = NSAppearance(named: .darkAqua)

        let cfg = WKWebViewConfiguration()
        let userContent = WKUserContentController()

        // Inject home dir + bridge shim before page loads
        let home = NSHomeDirectory()
        let bootJS = """
        window.__nativeHome = \(jsString(home));
        \(bridgeShimJS)
        """
        let bootScript = WKUserScript(source: bootJS, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        userContent.addUserScript(bootScript)
        userContent.add(self, name: "term")

        cfg.userContentController = userContent
        cfg.preferences.setValue(true, forKey: "developerExtrasEnabled")

        webView = WKWebView(frame: frame, configuration: cfg)
        webView.autoresizingMask = [.width, .height]
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")

        window.contentView = webView

        // Load index.html from bundle
        if let resourceURL = Bundle.main.resourceURL {
            let indexURL = resourceURL.appendingPathComponent("web/index.html")
            webView.loadFileURL(indexURL, allowingReadAccessTo: resourceURL)
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func buildMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Chat Terminal", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Hide Chat Terminal", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit Chat Terminal", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        let toggleFs = NSMenuItem(title: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        toggleFs.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(toggleFs)
        viewMenuItem.submenu = viewMenu

        NSApp.mainMenu = mainMenu
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        for (_, p) in ptys { p.kill() }
        if let url = lastTranscribedAudioURL {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        let method = body["method"] as? String ?? ""
        let reqId = body["reqId"] as? String
        let args = body["args"] as? [Any] ?? []

        switch method {
        case "spawn":
            handleSpawn(reqId: reqId, opts: (args.first as? [String: Any]) ?? [:])
        case "write":
            if args.count >= 2, let id = args[0] as? String, let s = args[1] as? String {
                let data = s.data(using: .utf8) ?? Data()
                if let pty = ptys[id] {
                    // Run the write off the main thread so a backpressure stall
                    // on a long payload can't freeze the UI. The serial queue
                    // preserves write order from the renderer.
                    pty.writeQueue.async { pty.write(data) }
                }
            }
        case "resize":
            if args.count >= 3, let id = args[0] as? String,
               let cols = args[1] as? Int, let rows = args[2] as? Int {
                ptys[id]?.resize(cols: UInt16(max(1, cols)), rows: UInt16(max(1, rows)))
            }
        case "kill":
            if let id = args.first as? String {
                ptys[id]?.kill()
                ptys.removeValue(forKey: id)
            }
        case "startWindowDrag":
            if let event = NSApp.currentEvent {
                window.performDrag(with: event)
            }
        case "titleBarDoubleClick":
            let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
            switch action {
            case "Minimize":
                window.performMiniaturize(nil)
            case "None":
                break
            default:
                window.zoom(nil)
            }
        case "chooseDirectory":
            chooseDirectory(reqId: reqId)
        case "startRecording":
            startRecording(reqId: reqId)
        case "stopRecordingAndTranscribe":
            stopRecordingAndTranscribe(reqId: reqId)
        case "retryLastTranscription":
            let temp = (args.first as? Double) ?? 0.4
            retryLastTranscription(reqId: reqId, temperature: temp)
        case "cancelRecording":
            cancelRecording(reqId: reqId)
        default:
            if let r = reqId { rejectInvoke(reqId: r, error: "unknown method: \(method)") }
        }
    }

    func handleSpawn(reqId: String?, opts: [String: Any]) {
        let cwd = (opts["cwd"] as? String) ?? NSHomeDirectory()
        let cols = UInt16((opts["cols"] as? Int) ?? 80)
        let rows = UInt16((opts["rows"] as? Int) ?? 24)
        let id = "s_\(Int(Date().timeIntervalSince1970 * 1000))_\(Int.random(in: 0..<999_999))"
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["TERM_PROGRAM"] = "Apple_Terminal"
        env["COLORTERM"] = "truecolor"
        if env["LANG"] == nil { env["LANG"] = "en_US.UTF-8" }

        guard let pty = PTY(id: id, shell: shell, args: ["-l"], cwd: cwd,
                            env: env, cols: cols, rows: rows) else {
            rejectInvoke(reqId: reqId, error: "Failed to spawn shell")
            return
        }
        pty.onData = { [weak self] data in
            let b64 = data.base64EncodedString()
            self?.dispatchEvent("data", id: id, payload: b64)
        }
        pty.onExit = { [weak self] code in
            self?.dispatchEvent("exit", id: id, payload: Int(code))
            self?.ptys.removeValue(forKey: id)
        }
        ptys[id] = pty
        resolveInvoke(reqId: reqId, value: id)
    }

    func chooseDirectory(reqId: String?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        panel.beginSheetModal(for: window) { result in
            if result == .OK, let url = panel.url {
                self.resolveInvoke(reqId: reqId, value: url.path)
            } else {
                self.resolveInvoke(reqId: reqId, value: NSNull())
            }
        }
    }

    // MARK: - Recording / Transcription

    func startRecording(reqId: String?) {
        // Request mic permission, then start. macOS triggers the system prompt
        // the first time. After grant, subsequent calls return immediately.
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !granted {
                    self.rejectInvoke(reqId: reqId, error: "Microphone permission denied")
                    return
                }
                self.beginRecording(reqId: reqId)
            }
        }
    }

    private func beginRecording(reqId: String?) {
        if let r = audioRecorder, r.isRecording {
            r.stop()
        }
        let tmpDir = NSTemporaryDirectory()
        let url = URL(fileURLWithPath: tmpDir).appendingPathComponent("chat-terminal-recording-\(Int(Date().timeIntervalSince1970)).wav")
        audioRecordingURL = url

        // 16kHz mono PCM WAV — what whisper-cli expects, no conversion needed.
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]

        do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.prepareToRecord()
            if !recorder.record() {
                rejectInvoke(reqId: reqId, error: "Failed to start audio recorder")
                return
            }
            audioRecorder = recorder
            resolveInvoke(reqId: reqId, value: url.path)
        } catch {
            rejectInvoke(reqId: reqId, error: "Recorder init failed: \(error.localizedDescription)")
        }
    }

    func stopRecordingAndTranscribe(reqId: String?) {
        guard let recorder = audioRecorder else {
            rejectInvoke(reqId: reqId, error: "No active recording")
            return
        }
        recorder.stop()
        let url = recorder.url
        audioRecorder = nil

        // Clean up the prior retry-eligible recording, then keep this one
        // around so the user can re-run whisper at higher temperature if the
        // first decode loops.
        if let prev = lastTranscribedAudioURL, prev != url {
            try? FileManager.default.removeItem(at: prev)
        }
        lastTranscribedAudioURL = url

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = self?.transcribeWithWhisper(audioURL: url, temperature: 0.0) ?? .failure("App went away")
            DispatchQueue.main.async {
                switch result {
                case .success(let text):
                    self?.resolveInvoke(reqId: reqId, value: text)
                case .failure(let msg):
                    self?.rejectInvoke(reqId: reqId, error: msg)
                }
            }
        }
    }

    func retryLastTranscription(reqId: String?, temperature: Double) {
        guard let url = lastTranscribedAudioURL, FileManager.default.fileExists(atPath: url.path) else {
            rejectInvoke(reqId: reqId, error: "No previous recording available to retry")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = self?.transcribeWithWhisper(audioURL: url, temperature: temperature) ?? .failure("App went away")
            DispatchQueue.main.async {
                switch result {
                case .success(let text):
                    self?.resolveInvoke(reqId: reqId, value: text)
                case .failure(let msg):
                    self?.rejectInvoke(reqId: reqId, error: msg)
                }
            }
        }
    }

    func cancelRecording(reqId: String?) {
        if let recorder = audioRecorder {
            recorder.stop()
            try? FileManager.default.removeItem(at: recorder.url)
            audioRecorder = nil
        }
        resolveInvoke(reqId: reqId, value: NSNull())
    }

    enum TranscribeResult {
        case success(String)
        case failure(String)
    }

    private func transcribeWithWhisper(audioURL: URL, temperature: Double) -> TranscribeResult {
        let fm = FileManager.default

        // Locate whisper-cli. Homebrew Apple Silicon install puts it here.
        let candidatesCLI = [
            "/opt/homebrew/bin/whisper-cli",
            "/usr/local/bin/whisper-cli",
        ]
        guard let whisperBin = candidatesCLI.first(where: { fm.isExecutableFile(atPath: $0) }) else {
            return .failure("whisper-cli not found (looked in /opt/homebrew/bin and /usr/local/bin)")
        }

        // Locate the model. User has it under Wispr at Home; honor an env override.
        let home = NSHomeDirectory()
        let candidatesModel = [
            ProcessInfo.processInfo.environment["WHISPER_MODEL"] ?? "",
            "\(home)/Documents/Wispr at Home/models/ggml-large-v3-turbo-q5_0.bin",
            "\(home)/Documents/Demos and Apps/Wispr at Home/models/ggml-large-v3-turbo-q5_0.bin",
        ].filter { !$0.isEmpty }
        guard let model = candidatesModel.first(where: { fm.fileExists(atPath: $0) }) else {
            return .failure("Whisper model not found. Set WHISPER_MODEL env var to a ggml model path.")
        }

        // Anti-loop flags:
        //   --max-context 0   stops prior-segment text from priming the next segment
        //   --suppress-nst    suppress non-speech tokens that often trigger loops in quiet patches
        //   --no-prints       quiet the model-load log so stdout is just the transcript
        // The temperature is parameterized so the JS layer can request a higher
        // value on retry when the first decode loops anyway.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: whisperBin)
        process.arguments = [
            "--model", model,
            "--language", "en",
            "--no-timestamps",
            "--max-context", "0",
            "--suppress-nst",
            "--no-prints",
            "--temperature", String(format: "%.2f", temperature),
            "--file", audioURL.path,
        ]
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            return .failure("Failed to run whisper-cli: \(error.localizedDescription)")
        }
        process.waitUntilExit()

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        let stdout = String(data: outData, encoding: .utf8) ?? ""

        if process.terminationStatus != 0 {
            let stderr = String(data: errData, encoding: .utf8) ?? ""
            return .failure("whisper-cli exited \(process.terminationStatus): \(stderr.prefix(300))")
        }

        let text = stdout
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("[") }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)

        return .success(text)
    }

    func resolveInvoke(reqId: String?, value: Any) {
        guard let r = reqId else { return }
        let js = "window.__term && window.__term._resolve(\(jsString(r)), \(jsonEncode(value)))"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func rejectInvoke(reqId: String?, error: String) {
        guard let r = reqId else { return }
        let js = "window.__term && window.__term._reject(\(jsString(r)), \(jsString(error)))"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func dispatchEvent(_ type: String, id: String, payload: Any) {
        let js = "window.__term && window.__term._event(\(jsString(type)), \(jsString(id)), \(jsonEncode(payload)))"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
}

// JS bridge shim — injected at document start so `window.term` is ready before renderer.js runs
let bridgeShimJS = """
(function() {
  var handler = (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.term) || null;
  if (!handler) { console.error('Native bridge missing'); return; }
  var pending = new Map();
  var listeners = new Map();
  var nextReq = 0;

  function invoke(method, args) {
    var reqId = 'r_' + (++nextReq);
    return new Promise(function (resolve, reject) {
      pending.set(reqId, { resolve: resolve, reject: reject });
      handler.postMessage({ action: 'invoke', reqId: reqId, method: method, args: args || [] });
    });
  }
  function send(method, args) {
    handler.postMessage({ action: 'send', method: method, args: args || [] });
  }
  function decodeB64(b64) {
    var bin = atob(b64);
    var arr = new Uint8Array(bin.length);
    for (var i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
    return arr;
  }

  window.__term = {
    _resolve: function (reqId, val) {
      var p = pending.get(reqId);
      if (p) { pending.delete(reqId); p.resolve(val); }
    },
    _reject: function (reqId, err) {
      var p = pending.get(reqId);
      if (p) { pending.delete(reqId); p.reject(new Error(err)); }
    },
    _event: function (type, id, payload) {
      var cb = listeners.get(type + ':' + id);
      if (cb) cb(payload);
    },
  };

  window.term = {
    spawn: function (opts) { return invoke('spawn', [opts || {}]); },
    write: function (id, data) { send('write', [id, data]); },
    resize: function (id, cols, rows) { send('resize', [id, cols, rows]); },
    kill: function (id) { send('kill', [id]); },
    onData: function (id, cb) {
      var key = 'data:' + id;
      listeners.set(key, function (b64) { cb(decodeB64(b64)); });
      return function () { listeners.delete(key); };
    },
    onExit: function (id, cb) {
      var key = 'exit:' + id;
      listeners.set(key, function (code) { cb(code); });
      return function () { listeners.delete(key); };
    },
    chooseDirectory: function () { return invoke('chooseDirectory', []); },
    startRecording: function () { return invoke('startRecording', []); },
    stopRecordingAndTranscribe: function () { return invoke('stopRecordingAndTranscribe', []); },
    retryLastTranscription: function (temperature) { return invoke('retryLastTranscription', [typeof temperature === 'number' ? temperature : 0.4]); },
    cancelRecording: function () { return invoke('cancelRecording', []); },
    homedir: window.__nativeHome || '/',
    platform: 'darwin',
  };
})();
"""

// MARK: - Entry point
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
