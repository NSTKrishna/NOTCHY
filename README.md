# Perch

<img src="Resources/Perch.png" width="128" alt="Perch: an orb perched under the notch">

*Formerly NOTCHY.* Your coding agents, perched in the MacBook notch: chat with Claude Code or Codex, approve what they do, and follow every session on your Mac, without leaving the app you are in.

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
| Pointer touches it | The notch swells slightly at once, with a trackpad tap, then springs open after a short hover. There's no shadow or backdrop: just the black shape morphing. |
| Two-finger swipe | Swipe down on the closed notch: it stretches like rubber, then pops open. Swipe up on the open notch's header to put it away. |
| Open | Only the chat: the agent's logo and the chat's title, a loader with one word while it works, the conversation, and the input with auto-approve, voice, attach and send. Colours follow the agent: terracotta, cream and serif replies for Claude; indigo for Codex. |
| Answering | Your message, "Thinking…", each step the agent takes (reading files, running commands). The reply streams in as markdown, with code blocks you can copy. Afterwards the steps fold into "Thought process", with Copy and Regenerate. |
| Closed while working | The agent's logo on one side of the camera, a loader and one word on the other ("Thinking", "Running", "Needs you"), then "Done" for a moment. |

## The side dock

A small black tab in the middle of the screen's right edge, with the logo of the agent you're using (Claude's on Claude, Codex's on Codex) and a loader around it while anything works. Rest the pointer on it, click it, or drag it out to the left. It holds everything that isn't the chat:

- **Top:** the agent (click to switch), New chat, Settings, and the model and effort.
- **Chats, Folders, Live:** past sessions, the folders the agent has worked in (or any other, with Choose Folder…), and every session working now, each followed step by step.

Choosing a chat, or starting one, puts the dock away and opens the notch on it, ready to type.

Details:
- Click the input to type. While you type, the notch stays open. Click elsewhere or press Esc to put it away. Switching to another app or desktop closes it too.
- **Model ⌄** picks the model and effort, applied from the next message. Claude Code offers its family aliases (Fable, Opus, Sonnet, Haiku). Codex lists the models in its own `models_cache.json`, and its default comes from `config.toml`.
- **Logos** are read from software already installed: the Claude app or the Claude Code editor extension, and the Codex app. Perch bundles no brand artwork; anything else falls back to a plain tile.
- **Folders** sets the folder a new chat works in: one the agent has used before, or any other with Choose Folder…. The input says which ("Ask anything in NOTCHY…").
- **The agent logo ⌄** opens the agent picker: Automatic (follow the agent you're using) or a specific agent, each with what it's doing on this Mac ("2 sessions in VS Code", "Not running").
- **+**, dropping files on the notch, or **⌘V** attaches files. Their paths are added to your message, and files can be sent without typing anything.
  - Attachments sit inside the input bar: pictures as previews, other files as cards with their kind and size.
  - Pictures with no file of their own (a screenshot's floating thumbnail, an image from a browser or Photos, a screenshot copied to the clipboard) are saved to `~/Library/Caches/NOTCHY/Attachments` first, so the agent can open them.
  - A green "“screenshot.png” attached" confirmation appears with a trackpad tap.
  - The notch stays open while the file picker is up, and for a moment after, so you see the result.
  - Dragging files or pictures toward the notch opens it at once (even with Expand on Hover off) and outlines a "Drop to attach" area. Drops are read straight from the drag, so files from Finder, pictures from Photos or a browser, and a screenshot's floating thumbnail all work, and a file dropped on the input is attached rather than typed in as a path.
- **Menu bar.** Perch lives in the menu bar as a small notch glyph (the orb fills while an agent works). Click it for a glass panel: what the notch is following, Open Notch, four one-click switches (Auto-approve, Haptics, Activity in notch, Follow everywhere), then one short list: Launch at Login, Open on Hover, Theme, Display, the voice shortcut, and your coding agents (show or hide each). Nothing personal is shown. With the menu bar hidden (a full-screen app), the same panel floats at the top right.
- **Live sessions (⌥L).** Claude Code and Codex sessions started anywhere (a terminal, VS Code, their apps), in any project, show up in the notch as they work. The closed notch shows what the busiest one is doing (with its project), taps the trackpad when one finishes, and keeps "Done" until you look. The header's live button (with a count) opens a list of everything working and what just finished; choose one to follow its steps and reply live, open its editor or folder, or continue it in the notch once it's done. Sessions are followed through the logs the agents already keep on this Mac (`~/.claude/projects`, `~/.codex/sessions`); Perch only reads them, and nothing leaves the Mac. Turn it off in the menu bar panel (Follow everywhere).
- **Auto-approve.** The ⚡ shield in the input bar (also in ⋯, on each approval card, and in the menu bar panel) lets agents run tools and edit files without asking, in sessions started from the notch. Off by default; turning it on also allows anything already waiting.
- **Feel.** The notch opens on hover and closes as soon as the pointer leaves, with a quick, bounce-free retract. The open view is built once and kept, the transcript shows the latest turns (earlier ones one click away), and looping effects run on Core Animation, so the notch costs almost no CPU while agents work. The closed notch stays plain while agents work; the activity bar is in the menu bar panel (Activity in notch).
- **The notch stays on your session.** Whatever session is on screen when Perch quits or restarts (one you started in the notch, or opened from History) is reopened next time, with its transcript and any unsent prompt. Choose New chat and it starts on a new chat instead.
- **Voice.** Press **⌃⌥V** in any app: the notch opens and listens, your words stream into the message, and it's sent as soon as you stop talking (press ⌃⌥V again to send at once). The mic in the input bar does the same without sending, so you can edit first. It's Perch's own voice input, not the system's dictation, and speech is recognised on this Mac. (Claude Code's own voice mode only works inside its terminal, through its private sign-in, so Perch doesn't use it.)
- **Follows the session you're in.** When a session starts in VS Code, a terminal or the agents' apps while the notch is on an empty new chat, the notch switches to it: "Live in VS Code · your message joins this session". **Continue Here** on the Live page works on running sessions too. Messages sent from the notch join the session's history; the app it runs in shows them the next time it reopens the session. Choose New chat to leave it.
- **Unsent prompts are kept.** Start typing, switch to New chat or another session, and the prompt (and its attachments) is waiting when you come back, even after restarting Perch. History marks such sessions "Unsent draft".
- **⌥A / ⌥B / ⌥L** open the side dock on Chats, Folders or Live. They work while the notch or the dock is open, so they don't take over "å" and "∫" elsewhere. Pressing one again puts the dock away.
- Follow-ups continue the agent's own session (`--resume` / `codex exec resume`), including sessions reopened from History.
- **Approvals:** when an agent needs permission (writing a file, running a command), an approval card appears above the input. It shows what the agent wants to do and why, with **Allow**, **Deny**, and **Allow for Session** where Codex offers it. ⌘↩ allows.
  - The closed notch turns amber with "Needs approval" and taps the trackpad.
  - No answer within 5 minutes means deny.
  - Agents keep their own safety settings: Claude Code's default permission mode and deny rules, and Codex's read-only sandbox with on-request approvals. Perch never widens them.
  - Details: [docs/RUNTIME.md](docs/RUNTIME.md).
- **Several conversations can run at once.** The History page lists them under "Running now".

## Settings

Open from ⋯ › Settings in the notch. It's a dark sidebar window with search, grouped by category:

| Section | Page | What you can change |
| --- | --- | --- |
| | General | Launch at login. Haptics on or off, strength (Light, Medium, Strong, with a Try button), a tap when a reply finishes. Expand on hover (off: click to open), hover sensitivity (Instant, Balanced, Deliberate). Which display shows the notch. |
| Notch | Appearance | Match each agent's theme, or turn that off and pick one of nine presets (Graphite, Terracotta, Indigo, Midnight, Aurora, Forest, Ember, Rose, Lavender) or any accent colour. A whole theme is derived from the accent. Reply font (Theme, Sans, Serif, Rounded). Live notch previews. |
| | Motion | Animation style (Smooth, Snappy, Reduced), swell on hover, the closed activity indicator. |
| | Shortcuts | Turn ⌥A / ⌥B on or off; a list of every key the notch uses. |
| Agents | Coding Agents | Which agent the notch uses, and every detected agent with a switch to hide it. |
| Perch | About | Version, source link, reset all settings, quit. |

Preferences are saved in the `dev.notchy.Notchy` defaults the moment they change, and the notch picks them up live. Haptics need a Force Touch trackpad; macOS doesn't expose intensity, so Strong is a double tap.

## Coding agents

Perch looks for Claude Code, Codex, Gemini CLI, Cursor, Antigravity, OpenCode, GitHub Copilot
CLI, Windsurf, Amp, Qwen Code, Factory Droid, Aider and Goose. Each one is an entry in
[`AgentDefinition.catalog`](Sources/NotchyCore/Agents/AgentDefinition.swift).

There are two levels of access:

| | Every agent (detection) | Agents you turn on in Settings |
| --- | --- | --- |
| CLI on your PATH, app via Launch Services, data folder exists | ✓ (existence checks only) | ✓ |
| Runs `<cli> --version` | | ✓ |
| Checks running processes and open apps | | ✓, only while the notch is open, and when apps launch or quit |
| Reads sessions or conversations, changes agent settings, installs hooks | | Not yet. Each will be its own opt-in. |

Perch makes no network requests. Your choices are saved in the `dev.notchy.Notchy` defaults.

How it finds things:
- **CLIs:** Perch searches your login shell's PATH (read once by running `$SHELL -ilc`). It
  adds the usual install folders (Homebrew, `~/.local/bin`, bun, volta, cargo, nvm and so on),
  because apps opened from Finder get a minimal PATH.
- **Apps:** found by bundle ID, so an app renamed on disk is still found. The Codex app, for
  example, may be installed as `ChatGPT.app`.
- **Sessions:** Perch lists processes from the kernel, which needs no permission. A CLI started
  through `node` or a wrapper counts once. A binary inside the agent's own app counts as the
  app. A CLI bundled in an editor extension is labelled with that editor ("1 session in VS Code").

Requires macOS 26+ and Swift 6.2. The Command Line Tools are enough; Xcode is not needed.

## Run

```sh
scripts/bundle.sh --open     # build .build/Perch.app, quit any running copy, launch it
scripts/test.sh              # unit tests
scripts/make-dmg.sh          # release build packed as ~/Desktop/Perch-<version>.dmg
```

Perch has no Dock icon and no menu. Open the notch and click ⚙ for Settings, or ⏻ to quit.

On a Mac without a notch, or with the lid closed, Perch draws its own notch at the top centre
of the main display.

## How it works

| Path | What |
| --- | --- |
| `Sources/NotchyCore/NotchGeometry.swift` | Finds the notch from the screen's safe area and auxiliary top areas, and works out the closed, open, hover and panel rectangles. No AppKit, so it is unit-tested. |
| `Sources/Notchy/Notch/NotchPanel.swift` | Borderless, non-activating panel above the menu bar, shown on every Space including full-screen ones |
| `Sources/Notchy/Notch/NotchWindowController.swift` | Places the panel and follows the pointer with global and local mouse monitors (no Accessibility permission needed). Opens after a 120 ms hover and closes 300 ms after the pointer leaves. Re-places the panel when displays change. |
| `Sources/Notchy/Notch/NotchViewModel.swift` | Open/closed state shared with the views |
| `Sources/Notchy/SideDock/` | The side dock: its state, its panel on the right edge (hover, click, pull), its outline, and the picker cards |
| `Sources/Notchy/Views/` | Notch shape, the spring animation between sizes, and the open notch's content |
| `Sources/NotchyCore/Agents/` | Agent catalog, detection, search-path building and process matching. Tested with a fake Mac. |
| `Sources/Notchy/Agents/SystemProbes.swift` | Real-system pieces: file checks, Launch Services, login-shell PATH, process list, `--version` |
| `Sources/Notchy/Agents/AgentStore.swift` | Detection results, the user's choices, live activity |
| `Sources/Notchy/Settings/` | `NotchSettings` (preferences, haptics, launch at login) and the menu bar panel: header, quick switches, section tabs, pages, card components |
| `Sources/Notchy/App/MenuBarController.swift` | The menu bar icon and its glass panel (a popover, or a floating glass panel when the menu bar is hidden) |
| `Sources/NotchyCore/Chat/` | Per-agent CLI arguments, stream parsers (Claude Code `stream-json`, Codex `exec --json`), the turn reducer, markdown blocks, session logs, and `NotchActivity` (a turn → the indicator's text). All tested. |
| `Sources/NotchyCore/Runtime/` | Unified agent runtime: provider sessions (Claude Code, Codex app-server, Codex exec fallback), process manager, capability detection, approval queue, broker and helper. See [docs/RUNTIME.md](docs/RUNTIME.md). |
| `Sources/Notchy/Runtime/` | `SessionManager` (live sessions, any number at once) and `ApprovalCenter` (approvals, timeouts, routing) |
| `Sources/Notchy/Chat/` | `ChatController` holds conversations, draft, attachments and project folder, and delegates running to `SessionManager` |
| `Sources/Notchy/Views/Chat/` | The open notch (header, transcript, composer) and the closed preview |

### Development aids

```sh
NOTCHY_PIN_OPEN=1 .build/Perch.app/Contents/MacOS/Perch           # keep the notch open
NOTCHY_SEND="Explain this repo" .build/Perch.app/Contents/MacOS/Perch   # send one prompt at launch
NOTCHY_DOCK=history .build/Perch.app/Contents/MacOS/Perch            # keep the side dock open (or folders, live, live-detail, agent, model)
NOTCHY_SETTINGS=appearance .build/Perch.app/Contents/MacOS/Perch               # open the menu bar panel on a section
NOTCHY_DEMO_CYCLE=1 .build/Perch.app/Contents/MacOS/Perch                      # open/close on a loop, to record the animation
NOTCHY_ATTACH="/a.png:/b.txt" .build/Perch.app/Contents/MacOS/Perch            # attach files at launch, as a drop would
```

The panel is sized once, to the largest the notch can be, and never resized: resizing a window
mid-animation is what makes notches stutter. Only the black shape inside it animates, with
interactive springs for hover and swipes, a light settle on open, and no bounce on close. The
panel takes the mouse only while the pointer is over the notch as drawn. Everywhere else, and
whenever the notch is closed, clicks and scrolls go straight through to the apps underneath.

### Building without Xcode

Starting with the macOS 27 SDK, SwiftUI's `@State` (and `#Preview`) are macros, and their
plugin ships only with Xcode. Use `@StateObject` with an `ObservableObject`, or keep state in an
`@Observable` model owned outside the view. `scripts/test.sh` adds the Swift Testing macro
plugin path that the Command Line Tools leave out.
