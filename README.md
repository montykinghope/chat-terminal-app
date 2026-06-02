# Chat Terminal

A lightweight native macOS terminal app. It's a Swift + WebKit shell wrapping
[xterm.js](https://xtermjs.org/), so it spawns your login shell and runs anything
you'd run in Terminal (including `claude`). Optional push-to-talk voice input
transcribes locally with Whisper.

The whole app is ~1.5MB and self-contained. No Node, Python, or other runtime
needed to run it.

## Requirements

- macOS 11+ on Apple Silicon
- Xcode Command Line Tools (for building). If you don't have them:
  ```
  xcode-select --install
  ```

## Install

Clone the repo, then run the installer. It builds the app and drops it into
`/Applications`:

```
git clone <repo-url>
cd chat-terminal
./install.sh
```

Then open it from Launchpad / Applications, or `open "/Applications/Chat Terminal.app"`.

Because you're building it yourself, macOS won't quarantine it, so there's no
Gatekeeper "unidentified developer" prompt to deal with.

### Build only (no install)

```
./build.sh
```

Produces `dist/Chat Terminal.app` — drag it wherever you like.

## Optional: voice input

The mic button transcribes speech locally with Whisper. To enable it:

1. Install whisper.cpp:
   ```
   brew install whisper-cpp
   ```
2. Download a ggml model (the small English model is a good default):
   ```
   curl -L -o ~/ggml-base.en.bin \
     https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin
   ```
3. Point the app at the model with the `WHISPER_MODEL` env var, e.g. add to
   your `~/.zshrc`:
   ```
   export WHISPER_MODEL="$HOME/ggml-base.en.bin"
   ```

The terminal works fine without this — only the voice button needs it.

## Project layout

- `src/main.swift` — the native app (window, PTY, mic/Whisper bridge)
- `web/` — the xterm.js front end (HTML/CSS/JS) loaded into WebKit
- `build.sh` — compiles Swift, bundles web assets, ad-hoc signs the `.app`
- `install.sh` — runs the build and copies the app to `/Applications`
- `assets/icon-1024.png` — source icon (the `.icns`/iconset are generated)
