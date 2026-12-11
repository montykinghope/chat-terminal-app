# Chat Terminal

A lightweight native macOS terminal app. It's a Swift + WebKit shell wrapping
[xterm.js](https://xtermjs.org/), so it spawns your login shell and runs anything
you'd run in Terminal (including `claude`). Optional push-to-talk voice input
transcribes locally with [Moonshine](https://github.com/moonshine-ai/moonshine).

The app itself is ~1.5MB and self-contained. The terminal needs no runtime to
run. Voice input is the one exception: it uses a small Python venv with the
Moonshine model (set up once, see below).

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

The mic button transcribes speech locally with the Moonshine model
(medium-streaming tier). To enable it, run the one-time setup:

```
./scripts/setup_moonshine.sh
```

That creates a Python venv at `~/.chat-terminal/moonshine-venv` and installs the
`moonshine-voice` package into it. The model weights (~245MB) download from
moonshine.ai on the first transcription and cache in a shared OS location
(`~/Library/Caches/moonshine_voice`), so they download only once even if other
apps use Moonshine too.

Requirements for voice input:

- macOS 15+ on Apple Silicon (the `moonshine-voice` wheel targets
  `macosx_15_0_arm64`).
- Python 3.10+. Homebrew Python is the easy route: `brew install python@3.13`.
  (3.9 fails — the package uses `str | Path` syntax at import time.)

To point the app at a different interpreter (e.g. an existing venv with
`moonshine-voice`), set the `MOONSHINE_PYTHON` env var to its `python3` path.

If the setup's `pip install` fails with connection errors or a "Web Page
Blocked" page, a corp filter (e.g. GlobalProtect) is probably blocking pypi.org.
Use an internal PyPI mirror, or `pip download moonshine-voice` on an unblocked
machine and install it offline.

The terminal works fine without any of this — only the voice button needs it.

## Project layout

- `src/main.swift` — the native app (window, PTY, mic/Moonshine bridge)
- `web/` — the xterm.js front end (HTML/CSS/JS) loaded into WebKit
- `scripts/setup_moonshine.sh` — sets up the voice-input venv (run once)
- `scripts/transcribe_moonshine.py` — the transcription script the app shells out to
- `build.sh` — compiles Swift, bundles web assets, ad-hoc signs the `.app`
- `install.sh` — runs the build and copies the app to `/Applications`
- `assets/icon-1024.png` — source icon (the `.icns`/iconset are generated)
