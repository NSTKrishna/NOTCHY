# NOTCHY

The MacBook notch as a launcher. Hover over the notch and it opens. The goal is to start and
switch between Claude Code and Codex sessions from there, without opening either app.

**Status:**
- Hover the notch and it opens into a chat with the coding agent **you're using**: one with a
  session running now (in a terminal or an editor), otherwise the one you used last. If several
  are available, click the logo to switch. Type, press Return, and the answer streams in.
- Supported now: Claude Code and Codex, through their own command-line tools. No API keys
  are needed: each agent uses its own sign-in.

## The notch

| State | What it shows |
| --- | --- |
| Idle | The camera housing, nothing more |
| Pointer touches it | The notch swells slightly at once, then springs open after a short hover. There's no shadow or backdrop: just the black shape morphing. |
| Open | The agent's logo (the switcher), model ⌄ and project folder ⌄; New chat, History, Folders and ⋯. An "Ask anything…" bar with dictation, attach and send. Colours follow the agent: terracotta, cream and serif replies for Claude; indigo for Codex. |
| History (⌥A) | Every saved session of the agent, from its own logs. Choose one to load it and continue. |
| Folders (⌥B) | Every folder the agent has worked in. Choose one to work there; its count shows that folder's sessions. |
| Answering | Your message, "Thinking…", each step the agent takes (reading files, running commands). The reply streams in as markdown, with code blocks you can copy. Afterwards the steps fold into "Thought process", with Copy and Regenerate. |
| Closed while working | A live activity indicator. Beside the camera: the agent's logo on the left, and on the right a flickering pixel grid with a shimmering label ("Thinking", "Reading files", "Running commands", "Failed", "Done"). Underneath is what's happening now ("Read Package.swift · 4 files", "> swift build · 12s"). Colours come from the agent's palette, the notch springs wider to fit, and "Done" stays until you look. |

Details:
- Click the input to type. While you type, the notch stays open. Click elsewhere or press Esc to put it away. Switching to another app or desktop closes it too.
- **Model ⌄** picks the model and effort, applied from the next message. Claude Code offers its family aliases (Fable, Opus, Sonnet, Haiku). Codex lists the models in its own `models_cache.json`, and its default comes from `config.toml`.
- **Logos** are read from software already installed: the Claude app or the Claude Code editor extension, and the Codex app. NOTCHY bundles no brand artwork; anything else falls back to a plain tile.
- **Project folder ⌄** sets the folder the agent runs in. Recent folders are one click away. A new folder starts a new conversation.
- **+** (or dropping files on the notch) attaches files. Their paths are added to your message.
- **⌥A / ⌥B** work while the notch is open, so they don't take over "å" and "∫" elsewhere. Pressing one again goes back to the chat.
- Follow-ups continue the agent's own session (`--resume` / `codex exec resume`), including sessions reopened from History.
- Agents run with their safe defaults. Claude Code's normal permission mode declines edits, because there's no one to approve them. Codex runs in its read-only sandbox. Approving actions from the notch comes later.

## Settings

Open from ⋯ › Settings in the notch. It's a dark sidebar window with search, grouped by category:

| Section | Page | What you can change |
| --- | --- | --- |
| | General | Launch at login. Haptics on or off, strength (Light, Medium, Strong, with a Try button), a tap when a reply finishes. Expand on hover (off: click to open), hover sensitivity (Instant, Balanced, Deliberate). Which display shows the notch. |
| Notch | Appearance | Match each agent's theme, or turn that off and pick one of nine presets (Graphite, Terracotta, Indigo, Midnight, Aurora, Forest, Ember, Rose, Lavender) or any accent colour. A whole theme is derived from the accent. Reply font (Theme, Sans, Serif, Rounded). Live notch previews. |
| | Motion | Animation style (Smooth, Snappy, Reduced), swell on hover, the closed activity indicator. |
| | Shortcuts | Turn ⌥A / ⌥B on or off; a list of every key the notch uses. |
| Agents | Coding Agents | Which agent the notch uses, and every detected agent with a switch to hide it. |
| NOTCHY | About | Version, source link, reset all settings, quit. |

Preferences are saved in the `dev.notchy.Notchy` defaults the moment they change, and the notch picks them up live. Haptics need a Force Touch trackpad; macOS doesn't expose intensity, so Strong is a double tap.

## Coding agents

NOTCHY looks for Claude Code, Codex, Gemini CLI, Cursor, Antigravity, OpenCode, GitHub Copilot
CLI, Windsurf, Amp, Qwen Code, Factory Droid, Aider and Goose. Each one is an entry in
[`AgentDefinition.catalog`](Sources/NotchyCore/Agents/AgentDefinition.swift).

There are two levels of access:

| | Every agent (detection) | Agents you turn on in Settings |
| --- | --- | --- |
| CLI on your PATH, app via Launch Services, data folder exists | ✓ (existence checks only) | ✓ |
| Runs `<cli> --version` | | ✓ |
| Checks running processes and open apps | | ✓, only while the notch is open, and when apps launch or quit |
| Reads sessions or conversations, changes agent settings, installs hooks | | Not yet. Each will be its own opt-in. |

NOTCHY makes no network requests. Your choices are saved in the `dev.notchy.Notchy` defaults.

How it finds things:
- **CLIs:** NOTCHY searches your login shell's PATH (read once by running `$SHELL -ilc`). It
  adds the usual install folders (Homebrew, `~/.local/bin`, bun, volta, cargo, nvm and so on),
  because apps opened from Finder get a minimal PATH.
- **Apps:** found by bundle ID, so an app renamed on disk is still found. The Codex app, for
  example, may be installed as `ChatGPT.app`.
- **Sessions:** NOTCHY lists processes from the kernel, which needs no permission. A CLI started
  through `node` or a wrapper counts once. A binary inside the agent's own app counts as the
  app. A CLI bundled in an editor extension is labelled with that editor ("1 session in VS Code").

Requires macOS 26+ and Swift 6.2. The Command Line Tools are enough; Xcode is not needed.

## Run

```sh
scripts/bundle.sh --open     # build .build/Notchy.app, quit any running copy, launch it
scripts/test.sh              # unit tests
scripts/make-dmg.sh          # release build packed as ~/Desktop/NOTCHY-<version>.dmg
```

NOTCHY has no Dock icon and no menu. Open the notch and click ⚙ for Settings, or ⏻ to quit.

On a Mac without a notch, or with the lid closed, NOTCHY draws its own notch at the top centre
of the main display.

## How it works

| Path | What |
| --- | --- |
| `Sources/NotchyCore/NotchGeometry.swift` | Finds the notch from the screen's safe area and auxiliary top areas, and works out the closed, open, hover and panel rectangles. No AppKit, so it is unit-tested. |
| `Sources/Notchy/Notch/NotchPanel.swift` | Borderless, non-activating panel above the menu bar, shown on every Space including full-screen ones |
| `Sources/Notchy/Notch/NotchWindowController.swift` | Places the panel and follows the pointer with global and local mouse monitors (no Accessibility permission needed). Opens after a 120 ms hover and closes 300 ms after the pointer leaves. Re-places the panel when displays change. |
| `Sources/Notchy/Notch/NotchViewModel.swift` | Open/closed state shared with the views |
| `Sources/Notchy/Views/` | Notch shape, the spring animation between sizes, and the open notch's content |
| `Sources/NotchyCore/Agents/` | Agent catalog, detection, search-path building and process matching. Tested with a fake Mac. |
| `Sources/Notchy/Agents/SystemProbes.swift` | Real-system pieces: file checks, Launch Services, login-shell PATH, process list, `--version` |
| `Sources/Notchy/Agents/AgentStore.swift` | Detection results, the user's choices, live activity |
| `Sources/Notchy/Settings/` | `NotchSettings` (preferences, haptics, launch at login) and the Settings window: sidebar shell, pages, card components |
| `Sources/NotchyCore/Chat/` | Per-agent CLI arguments, stream parsers (Claude Code `stream-json`, Codex `exec --json`), the turn reducer, markdown blocks, session logs, and `NotchActivity` (a turn → the indicator's text). All tested. |
| `Sources/Notchy/Chat/` | `AgentProcess` runs one turn of the CLI; `ChatController` holds conversations, draft, attachments and project folder |
| `Sources/Notchy/Views/Chat/` | The open notch (header, transcript, composer) and the closed preview |

### Development aids

```sh
NOTCHY_PIN_OPEN=1 .build/Notchy.app/Contents/MacOS/Notchy           # keep the notch open
NOTCHY_SEND="Explain this repo" .build/Notchy.app/Contents/MacOS/Notchy   # send one prompt at launch
NOTCHY_PIN_OPEN=1 NOTCHY_PAGE=history .build/Notchy.app/Contents/MacOS/Notchy  # open on History (or folders)
NOTCHY_SETTINGS=appearance .build/Notchy.app/Contents/MacOS/Notchy               # open Settings on a page
```

The panel is always sized to the notch it shows, plus room for the shadow. It grows at once and
shrinks after the animation, so empty corners never block clicks meant for the windows
underneath. While closed, the panel ignores the mouse, so clicks go through to the menu bar.

### Building without Xcode

Starting with the macOS 27 SDK, SwiftUI's `@State` (and `#Preview`) are macros, and their
plugin ships only with Xcode. Use `@StateObject` with an `ObservableObject`, or keep state in an
`@Observable` model owned outside the view. `scripts/test.sh` adds the Swift Testing macro
plugin path that the Command Line Tools leave out.
