<div align="center">

<img src="Resources/Perch.png" width="140" alt="Perch: an orb perched under the notch">

# perch.

### Your AI agents live in the notch now.

**Hover. Ask. Get back to work.**<br>
Claude Code and Codex, one flick of the pointer away, in the one part of your Mac that was doing absolutely nothing.

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-000000?style=for-the-badge&logo=apple&logoColor=white)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?style=for-the-badge&logo=swift&logoColor=white)
![No Xcode needed](https://img.shields.io/badge/Xcode-not%20needed-1575F9?style=for-the-badge)
![API keys: zero](https://img.shields.io/badge/API%20keys-zero-2ea44f?style=for-the-badge)
![Network requests: zero](https://img.shields.io/badge/network%20requests-zero-2ea44f?style=for-the-badge)
![MIT](https://img.shields.io/badge/license-MIT-f5f5f7?style=for-the-badge)

<img src="docs/media/perch-notch.gif" width="760" alt="The notch opens into a chat; a prompt is typed and the agent starts working">

<sub>Real footage of the real app. <i>Formerly NOTCHY.</i></sub>

</div>

```
            ╭──────────────────────────────────────────╮
  ━━━━━━━━━━┥  ▟▙  Review my changes      ◐ Thinking   ┝━━━━━━━━━━
            │  ┌────────────────────────────────────┐  │
            │  │ Ask anything…            ⚡  🎙  ＋  ↑ │  │
            │  └────────────────────────────────────┘  │
            ╰──────────────────────────────────────────╯
        that black rectangle you paid for? it has a job now.
```

## The problem

More agents. More windows. More alt-tabbing to check whether the thing you asked for twenty minutes ago is done, stuck, or politely waiting for you to say "yes, you may run `npm test`".

## The fix

Perch turns the notch into the front desk for every coding agent on your Mac.

| | |
| --- | --- |
| 🖱️ **Hover to open** | Touch the notch and it springs open into a chat. Leave and it snaps shut. No window, no Dock icon, no ceremony. |
| 💬 **Talk to the agent you're already using** | It follows whichever agent has a session running, or the one you used last. Type, press Return, watch the answer stream in. |
| 🔭 **Sees sessions started anywhere** | Kicked off Claude Code in a terminal? Codex in VS Code? They show up in the notch, live, step by step. |
| ➡️ **Continue Here** | One click and that terminal session is now a chat in your notch. |
| ✋ **You stay in charge** | When an agent wants to write a file or run a command, a card asks first: Allow, Deny, or ⌘↩. Silence for five minutes means no. |
| 🗂️ **A side dock for everything else** | Every working session, every past chat, every project folder, the model and the effort, tucked into a tab on the left or right edge. |
| 🎙️ **Voice** | Press ⌃⌥V in any app, say it, stop talking, it's sent. Recognised on this Mac. |
| 📞 **Calls** | Press the phone button and talk it through. The agent works, says how it's going, asks its questions aloud, and you answer out loud. Talk over it whenever you like. |
| 📎 **Drop anything on it** | Files, screenshots, a picture dragged out of a browser. The notch opens to catch them. |
| 🐾 **Pets** | Each agent shows up as its own pet, busy when it works, asking when it needs you, pleased when it's done. |
| 🔒 **Stays on your Mac** | No API keys: each agent uses its own sign-in. Perch makes no network requests, and only reads the logs the agents already keep. |

## Get it running

Needs macOS 26+ on Apple silicon. Paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/NSTKrishna/perch./main/scripts/install.sh | sh
```

It downloads the latest release, puts Perch in Applications and opens it. Installed this way, macOS doesn't stop it on first launch. [Read the script](scripts/install.sh) first if you like; it's short.

Or build it yourself. You need Swift 6.2; the Command Line Tools are enough.

```sh
git clone https://github.com/NSTKrishna/perch..git perch && cd perch
scripts/bundle.sh --open     # build .build/Perch.app, quit any running copy, launch it
```

Then move your pointer to the top of the screen. That's the whole tutorial.

```sh
scripts/test.sh              # unit tests
scripts/make-dmg.sh          # release build packed as ~/Desktop/Perch-<version>.dmg
```

Perch has no Dock icon and no menu. Open the notch and click ⚙ for Settings, or ⏻ to quit. On a Mac without a notch, or with the lid closed, Perch draws its own notch at the top centre of the main display.

## Keys worth knowing

| Press | And |
| --- | --- |
| **⌃⌥V** | Talk to the notch from any app; press again to send at once |
| **⌘↩** | Allow what the agent is asking for |
| **⌥A** / **⌥B** | Open the side dock on Chats / Folders |
| **⌘V** | Paste files or a copied screenshot as attachments |
| **Esc** | Put the notch away |
| **Two-finger swipe down** on the closed notch | Stretch it like rubber until it pops open |

## Who's invited

**Chat works today with Claude Code and Codex**, through their own command-line tools.

Perch also *detects* Gemini CLI, Cursor, Antigravity, OpenCode, GitHub Copilot CLI, Windsurf, Amp, Qwen Code, Factory Droid, Aider and Goose, so it knows what's installed and running. Talking to those isn't built yet.

## The films

All built entirely in code, with the source and storyboard beside each one.

- [videos/perch-film](videos/perch-film/): what Perch is for, in 58 seconds of cut paper and big type.
- [videos/perch-wire](videos/perch-wire/): 43 seconds about calls.
- [videos/perch-launch](videos/perch-launch/): the launch film, cut from screen recordings of the app itself.

---

## The full manual

Everything above, in the detail you'd expect from people who animate a notch for fun.

<details>
<summary><b>The notch, state by state</b></summary>

| State | What it shows |
| --- | --- |
| Idle | The camera housing, nothing more |
| Pointer touches it | The notch swells slightly at once, with a trackpad tap, then springs open after a short hover. There's no shadow or backdrop: just the black shape morphing. |
| Two-finger swipe | Swipe down on the closed notch: it stretches like rubber, then pops open. Swipe up on the open notch's header to put it away. |
| Open | Only the chat: the agent's pet and the chat's title, a loader with one word while it works, the conversation, and the input with auto-approve, voice, attach and send. Colours follow the agent: terracotta, and cream for Claude; indigo for Codex. |
| Answering | Your message, then what the agent says and does in the order it happens: each file read, command run and edit (`+12 −3`, click for the diff or the whole command). Once it's done, the work folds into "Worked through 6 steps", leaving the answer, the files it changed, Copy and Regenerate. A session running in another app shows the same, live. |
| Closed while working | The agent's pet, busy at it, on one side of the camera, a loader and one word on the other ("Thinking", "Running", "Needs you"), then "Done" for a moment. |

</details>
<details>
<summary><b>The side dock</b></summary>

A small black tab in the middle of the screen's right or left edge, with the pet of the agent you're using, at work while the agent is. Rest the pointer on it, click it, or drag it out. It holds everything that isn't the chat:

- **Top:** the agent (click to switch), New chat, Settings, a button that moves the dock to the other side of the screen, and the model and effort.
- **Search** covers chat titles and folder names. Return opens the first chat found; Escape clears the search, then closes the dock.
- **Chats:** every session working now, each followed step by step, then past ones by day. Repeats of the same chat are stacked, and sessions other tools ran in temporary folders are folded away at the end.
- **Folders:** the ones the agent has worked in, or any other with Choose Folder…. Click one for its chats, or its + for a new chat there.

Choosing a chat, or starting one, puts the dock away and opens the notch on it, ready to type.

</details>
<details>
<summary><b>Every feature, in detail</b></summary>

- Click the input to type. While you type, the notch stays open. Click elsewhere or press Esc to put it away. Switching to another app or desktop closes it too.
- **Model ⌄** picks the model and effort, applied from the next message. Claude Code offers its family aliases (Fable, Opus, Sonnet, Haiku). Codex lists the models in its own `models_cache.json`, and its default comes from `config.toml`.
- **Replies** are set for reading code: headings, lists, quotes and tables; code blocks with their language, syntax colours and Copy (long ones show their first lines); diffs in red and green. A link to a file, or the arrow beside a changed one, opens it in VS Code, or shows it in the Finder without it.
- **Pets.** Each agent is shown as its own pet: Claude's from the Claude Code editor extension, Codex's from the Codex app (the one you picked there, or your own in `~/.codex/pets`). They act out the session: busy while it works, asking when it needs your approval, pleased or sorry when it ends, and now and then a blink or a wave when nothing's on. They are read from software already installed; Perch bundles no artwork, and an agent without a pet shows its logo. Reduce Motion keeps them still.
- **Folders** sets the folder a new chat works in: one the agent has used before, or any other with Choose Folder…. The input says which ("Ask anything in NOTCHY…").
- **The agent's name ⌄** opens the agent picker: Automatic (follow the agent you're using) or a specific agent, each with what it's doing on this Mac ("2 sessions in VS Code", "Not running").
- **+**, dropping files on the notch, or **⌘V** attaches files. Their paths are added to your message, and files can be sent without typing anything.
  - Attachments sit inside the input bar: pictures as previews, other files as cards with their kind and size.
  - Pictures with no file of their own (a screenshot's floating thumbnail, an image from a browser or Photos, a screenshot copied to the clipboard) are saved to `~/Library/Caches/NOTCHY/Attachments` first, so the agent can open them.
  - A green "“screenshot.png” attached" confirmation appears with a trackpad tap.
  - The notch stays open while the file picker is up, and for a moment after, so you see the result.
  - Dragging files or pictures toward the notch opens it at once (even with Expand on Hover off) and outlines a "Drop to attach" area. Drops are read straight from the drag, so files from Finder, pictures from Photos or a browser, and a screenshot's floating thumbnail all work, and a file dropped on the input is attached rather than typed in as a path.
- **Menu bar.** Perch lives in the menu bar as a small notch glyph (the orb fills while an agent works). Click it for a small glass panel: Open Notch, your coding agents (show or hide each), and three switches. With the menu bar hidden (a full-screen app), the same panel floats at the top right.
- **Working now.** Claude Code and Codex sessions started anywhere (a terminal, VS Code, their apps), in any project, show up in the notch as they work. The closed notch shows what the busiest one is doing, taps the trackpad when one finishes, and keeps "Done" until you look. The side dock's Chats list starts with everything working; choose one to follow its steps and reply live, open its editor or folder, or continue it in the notch. Sessions are followed through the logs the agents already keep on this Mac (`~/.claude/projects`, `~/.codex/sessions`); Perch only reads them, and nothing leaves the Mac. Turn it off in Settings › More (Follow sessions in other apps).
- **Auto-approve.** The ⚡ shield in the input bar (also in ⋯, on each approval card, and in the menu bar panel) lets agents run tools and edit files without asking, in sessions started from the notch. Off by default; turning it on also allows anything already waiting.
- **Feel.** The notch opens on hover and closes as soon as the pointer leaves, with a quick, bounce-free retract. The open view is built once and kept, the transcript shows the latest turns (earlier ones one click away), and looping effects run on Core Animation, so the notch costs almost no CPU while agents work. The closed notch stays plain while agents work; turn its activity off in Settings › More (Show work in the closed notch).
- **The notch stays on your session.** Whatever session is on screen when Perch quits or restarts (one you started in the notch, or opened from History) is reopened next time, with its transcript and any unsent prompt. Choose New chat and it starts on a new chat instead.
- **Voice.** Press **⌃⌥V** in any app: the notch opens and listens, your words stream into the message, and it's sent as soon as you stop talking (press ⌃⌥V again to send at once). The mic in the input bar does the same without sending, so you can edit first. It's Perch's own voice input, not the system's dictation, and speech is recognised on this Mac. (Claude Code's own voice mode only works inside its terminal, through its private sign-in, so Perch doesn't use it.)
- **Calls.** Press the phone button in the input bar and say what you want. The call listens, sends it when you stop talking, and speaks back while the agent works; everything said is also on screen as an ordinary chat. It works with every agent you can chat with.
  - A question from the agent is read out with its options, and you answer by saying one.
  - You're never left in silence: "On it." when your words are sent, the step it's on, "Still working on it." when a step takes a while.
  - Talk over it and it stops to listen. While the agent is still working, ask where it is and you get an answer, say "stop" and the turn stops, and anything else is noted and leads your next message.
  - **Approvals are announced but never answered aloud**, so a misheard word can't run a command. Use Allow or Deny on the card, as always.
  - With Claude Code, a small model (Haiku, through your own `claude`) sums up long replies and answers "where are you at?", which uses a little of your Claude usage.
  - The voice is the best one installed in macOS for your language. For a more natural one, run `scripts/get-voice.sh` from a clone of this repository: it downloads Kokoro (about 140 MB), which then runs on this Mac. `scripts/get-voice.sh --voices` adds 27 more to choose from.
- **Follows the session you're in.** When a session starts in VS Code, a terminal or the agents' apps while the notch is on an empty new chat, the notch switches to it, and the input says so: "Message this VS Code session…". **Continue Here** on a working session does the same. Messages sent from the notch join the session's history; the app it runs in shows them the next time it reopens the session. Choose New chat to leave it.
- **Unsent prompts are kept.** Start typing, switch to New chat or another session, and the prompt (and its attachments) is waiting when you come back, even after restarting Perch. History marks such sessions "Unsent draft".
- **⌥A / ⌥B** open the side dock on Chats or Folders. They work while the notch or the dock is open, so they don't take over "å" and "∫" elsewhere. Pressing one again puts the dock away.
- Follow-ups continue the agent's own session (`--resume` / `codex exec resume`), including sessions reopened from History.
- **Approvals:** when an agent needs permission (writing a file, running a command), an approval card appears above the input. It shows what the agent wants to do and why, with **Allow**, **Deny**, and **Allow for Session** where Codex offers it. ⌘↩ allows.
  - The closed notch turns amber with "Needs approval" and taps the trackpad.
  - No answer within 5 minutes means deny.
  - Agents keep their own safety settings: Claude Code's default permission mode and deny rules, and Codex's read-only sandbox with on-request approvals. Perch never widens them.
  - Details: [docs/RUNTIME.md](docs/RUNTIME.md).
- **Several conversations can run at once.** The side dock lists them under "Working now".

</details>
<details>
<summary><b>Settings</b></summary>

Open from the gear in the side dock, or the menu bar icon. One short panel:

- **Claude Code, Codex:** show or hide each.
- **Approve automatically:** agents work without asking you first. Off by default.
- **Open on hover:** off, click the notch or the side tab instead.
- **Side dock:** on the left or the right edge.
- **Open at login.**
- **More:** theme (match the agent, or one of nine), display, whether the closed notch shows work, whether to follow sessions in other apps, trackpad taps, the call voice (once Kokoro is installed; picking one plays a sample), and reset.

Preferences are saved in the `dev.notchy.Notchy` defaults the moment they change, and the notch picks them up live. Trackpad taps need a Force Touch trackpad.

</details>
<details>
<summary><b>Coding agents: what Perch looks at, and what it never touches</b></summary>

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

</details>
<details>
<summary><b>How it works: the code map, development aids, building without Xcode</b></summary>

| Path | What |
| --- | --- |
| `Sources/NotchyCore/NotchGeometry.swift` | Finds the notch from the screen's safe area and auxiliary top areas, and works out the closed, open, hover and panel rectangles. No AppKit, so it is unit-tested. |
| `Sources/Notchy/Notch/NotchPanel.swift` | Borderless, non-activating panel above the menu bar, shown on every Space including full-screen ones |
| `Sources/Notchy/Notch/NotchWindowController.swift` | Places the panel and follows the pointer with global and local mouse monitors (no Accessibility permission needed). Opens after a 120 ms hover and closes 300 ms after the pointer leaves. Re-places the panel when displays change. |
| `Sources/Notchy/Notch/NotchViewModel.swift` | Open/closed state shared with the views |
| `Sources/Notchy/SideDock/` | The side dock: its state, its panel on the left or right edge (hover, click, pull), its outline, and the picker cards |
| `Sources/NotchyCore/Pets/`, `Sources/Notchy/Pets/` | The agents' pets: finding and reading them, what each mood plays, and the animated view |
| `Sources/Notchy/Views/` | Notch shape, the spring animation between sizes, and the open notch's content |
| `Sources/NotchyCore/Agents/` | Agent catalog, detection, search-path building and process matching. Tested with a fake Mac. |
| `Sources/Notchy/Agents/SystemProbes.swift` | Real-system pieces: file checks, Launch Services, login-shell PATH, process list, `--version` |
| `Sources/Notchy/Agents/AgentStore.swift` | Detection results, the user's choices, live activity |
| `Sources/Notchy/Settings/` | `NotchSettings` (preferences, haptics, launch at login) and the menu bar panel: header, the few settings, More, card components |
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
NOTCHY_DOCK=chats .build/Perch.app/Contents/MacOS/Perch            # keep the side dock open (or folders, live, live-detail, agent, model)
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

</details>

## License

[MIT](LICENSE).

<div align="center">
<br>
<b>perch.</b><br>
<sub>Your AI agents. Always within reach.</sub>
</div>
