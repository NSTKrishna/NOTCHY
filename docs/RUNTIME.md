# Perch Phase 1: Unified Agent Runtime and Approval Inbox

Audit date: 13 December 2026. CLIs on the audit machine: Claude Code 2.1.333, Codex CLI 0.171.0.

## 1. Discovery

### 1.1 Current architecture

| Layer | Files | Role |
| --- | --- | --- |
| Pure core (`NotchyCore`) | `Agents/*` | Agent catalog, detection, executable search path, process matching. |
| | `Chat/AgentChatBackend.swift` | CLI arguments and JSON-line parsers for Claude (`-p --output-format stream-json`) and Codex (`exec --json`). |
| | `Chat/AgentChatEvent.swift` | `AgentChatEvent` and the `AgentTurn` reducer, which acts as the de-facto state machine. |
| | `Chat/AgentSessionLog.swift`, `AgentModels.swift`, `NotchActivity.swift`, `MarkdownBlocks.swift` | Session logs, the model catalog, the activity indicator and markdown blocks. |
| App (`Notchy`) | `Chat/AgentProcess.swift` | One `Process` per turn. Writes the prompt to stdin and closes it, then streams stdout lines into the parser. |
| | `Chat/ChatController.swift` | Conversations, draft, attachments and folder. It also spawns and tracks processes: UI state and orchestration are mixed. |
| | `Agents/AgentStore.swift`, `SystemProbes.swift` | Detection, login-shell PATH, process scan, `--version`. |
| | `Notch/*`, `Views/*`, `Settings/*` | Panel, hover, views, settings. |

### 1.2 Existing provider integrations

- **Claude Code.** (As found in discovery; it now keeps one process per conversation, see 1.7.) Each turn runs `claude -p --output-format stream-json --verbose --include-partial-messages [--model] [--effort] [--resume]`, with the prompt on stdin. Since 2.1.302, `-p` starts in Manual mode, so anything needing approval is **denied** and Perch's runs are effectively read-only.
- **Codex.** Each turn runs `codex exec --json --sandbox read-only --cd <dir> [--model] [-c model_reasoning_effort=…] [resume <id>] -`. Approvals are impossible in `exec`, so the runs are read-only.

### 1.3 Reusable as-is

The `AgentTurn` reducer and step model, the Claude stream parser, the Codex `exec` parser (kept as a fallback), `AgentModels`, `AgentSessionLog`, `NotchActivity`, detection, and every view.

### 1.4 Official mechanisms, verified

**Claude Code**
- `--permission-prompt-tool mcp__<server>__<tool>`, with `--mcp-config`, is documented in the CLI reference. `--permission-prompts host|none` decides whether prompts go to the host/tool or are auto-denied.
- Verified on the audit machine with a probe MCP server:
  - The tool receives `{tool_name, input, tool_use_id}`.
  - Returning the text `{"behavior":"allow","updatedInput":<input>}` lets the call run. The file was written.
  - Returning `{"behavior":"deny","message":"…"}` blocks it. Claude records it in `permission_denials` and gets the message as an error tool result.
- Per the permission docs, deny rules apply in every mode before any prompt tool is asked. So approving in Perch cannot override a user's deny rule.

**Codex**
- `codex app-server` (marked experimental) speaks JSON-RPC over stdio. The protocol below is taken from `codex app-server generate-json-schema` for the installed version.
- Calls: `initialize` then `initialized`, `thread/start`, `thread/resume`, `turn/start`, `turn/interrupt`.
- Server requests: `item/commandExecution/requestApproval` and `item/fileChange/requestApproval`. Decisions are `accept`, `acceptForSession`, `decline` or `cancel`, and the request lists `availableDecisions`.
- Verified live: with `sandbox: read-only` and `approvalPolicy: on-request`, writing a file raised a command approval request, and the file was written after `accept`.
- Errors carry `codexErrorInfo`; `usageLimitExceeded` signals the usage limit.

### 1.5 Gap analysis (Phase 1 scope)

| Requirement | Today | Gap |
| --- | --- | --- |
| Provider abstraction | Enum with arguments and parsers | No provider or session protocol, no capabilities. |
| Session / process management | `AgentProcess` per turn, inside `ChatController` | stdin can't stay open (Codex app-server needs it), no central registry, no capability-aware lifecycle. |
| Event system | `AgentChatEvent` | No approval, usage-limit or cancelled events. |
| State machine | `AgentTurn.Phase` | Missing waiting-for-approval, usage limit and cancelled-vs-stopped; transitions aren't validated. |
| Capability detection | None | Need help-text detection (prompt tool, effort, app-server). |
| Concurrency | Several processes possible, but the UI only follows the current conversation | No list of running sessions and no state for each. |
| Approvals | None | Everything. |
| Usage limit | Generic failure | Needs its own state. |

### 1.6 Security review

1. **Approval transport.** The bridge socket must accept only Perch's own children:
   - Unix socket in the per-user `$TMPDIR` (a 0700 folder), mode 0600.
   - A random per-session token, in an owner-only (0600) MCP config file inside a private (0700) folder, never on a command line.
   - The token maps to one session.
2. **No permission widening.**
   - Claude stays in its default (Manual) mode; Perch never passes `bypassPermissions`, `acceptEdits` or `dontAsk`.
   - Codex stays in the `read-only` sandbox with `on-request` approvals; Perch never uses `danger-full-access` or `never` with writes.
   - User deny rules and the Codex sandbox still apply.
3. **Fail closed.** No decision within the timeout, a lost connection, or the app quitting all mean **deny**.
4. **No MCP side effects.** Perch adds its approval server through `--mcp-config` for its own runs only. It doesn't pass `--strict-mcp-config`, so the user's MCP setup is unchanged, and it never edits `~/.claude/settings.json`.
5. **Processes outliving Perch.** On quit, whether from the app or from SIGTERM (`kill`, logout, shutdown), Perch denies pending approvals and stops every agent's whole process tree (SIGTERM, then SIGKILL after 2 s). A hard crash or SIGKILL can still orphan a turn; a later phase can use process groups.
6. **Existing, unchanged:**
   - The login-shell PATH probe runs the user's rc files with a 4 s timeout.
   - The prompt goes in on stdin, so it can't be read as flags.
   - Logs are read locally and nothing is sent anywhere.

### 1.7 Performance review

- **Codex:** one app-server process per session, kept alive between turns. That's cheaper than one `exec` per turn and is required for approvals.
- **Claude Code:** one `claude -p --input-format stream-json` process per conversation where the CLI has that option (`ProviderCapabilities.keepsRunning`), with each prompt written to its stdin as a JSON line. A turn then doesn't wait for the CLI to start and reload the session: measured on 2.1.333 in an empty folder, the first word came after 1.1 s against 2.6 s for a new process. Stop sends an `interrupt` control request and keeps the process (it is ended if the turn hasn't stopped in 3 s). The process is let go after 10 minutes unused, after a failed turn, or when the model or effort changes, and the next turn starts another with `--resume`. An older CLI gets one process per turn as before. Known limit: while the process is kept, turns added to the same session from a terminal aren't seen by it.
- **Event-driven:** all process I/O uses `readabilityHandler` (no polling), and approvals arrive over the socket.
- **Leave as is:** the process scan only runs when the notch opens or Settings is visible, and session-log parsing is cached by modification date.
- **Avoid:** don't run `--help` on every turn. Cache capabilities per binary path and modification date.

## 2. Plan and acceptance criteria

### Stage 2: Runtime foundation (in `NotchyCore`, so it can be tested)

- **`AgentProviderKind`, `ProviderCapabilities` and help-text detection.**
  - *AC:* the real 2.1.333 and 0.171 help texts yield approvals = true, resume = true, effort = true; Codex has app-server = true.
- **Extended `AgentChatEvent`:** `approvalRequested`, `approvalResolved`, `usageLimitReached`, `cancelled`.
- **`AgentTurn` phases** `waitingForApproval` and `usageLimited`, with a validated transition table.
  - *AC:* terminal states ignore late events; approval wait returns to thinking when resolved.
- **`ProcessManager`:** spawn with stdin left open, line-buffered stdout, stderr tail, ordered exit callback, terminate → kill, a registry and `terminateAll`.
  - *AC:* integration tests with real processes (`cat` echo, exit codes, cancelling `sleep`).
- **Claude provider:** arguments include the prompt tool and MCP config when supported.
- **Codex provider:** app-server codec. Notifications become events, approval requests become `ApprovalRequest`s, and decisions become responses. Falls back to `exec` when app-server is missing.
  - *AC:* fixtures in the observed shapes cover streaming text, command and file items, approval, usage limit and interruption.
- **`AgentRuntimeError`:** classifies launch failure, protocol errors, exit codes, unauthorized and usage limit.

### Stage 3: Integration

- **`SessionManager` (app, `@MainActor`)** owns live sessions keyed by conversation: start, follow-up, resume, cancel.
  - Several sessions run at once.
  - `ChatController` keeps the UI state and delegates running to it.
- **Live state:** "Running now" on the History page; the closed indicator counts running sessions and shows "Needs approval".
- *AC:* two conversations run at once; cancel stops only its own; quitting stops all; logins untouched.

### Stage 4: Approval inbox

- **`ApprovalQueue` (pure):** add with duplicate removal, resolve, expire after a timeout, drop a session. **`ApprovalCenter` (app)** publishes it to the UI and runs the timers.
- **Claude:** `Notchy --notchy-approval-bridge` acts as a stdio MCP server and forwards to **`ApprovalBroker`** (Unix socket) in the running app.
- **Codex:** server requests go straight to the queue; the decision becomes the JSON-RPC response.
- **UI:**
  - An approval card above the input, with tool, command or file, and reason.
  - Allow, Deny, and "Allow for session" where Codex offers it.
  - In the closed notch: amber "Needs approval" plus a haptic, with no focus stealing.
- **Acceptance criteria:**
  - An approved Claude Write creates the file; a denied one doesn't and returns the reason.
  - An approved Codex command runs; a declined one doesn't.
  - Duplicate requests are ignored.
  - No decision in 5 minutes means deny.
  - A dead session clears its requests.
  - Bridge and broker are covered by a socket integration test.

### Out of scope

Dispatcher, Agent Race, routing, approvals for sessions Perch didn't start (which would need hooks in user settings), and pause (no CLI supports it).

## 3. What was built

### Components

| Layer | File | Role |
| --- | --- | --- |
| Core | `Runtime/Approvals.swift` | `ApprovalRequest`, `ApprovalDecision`, `ApprovalQueue` (duplicates, expiry, dropping a session), `ClaudeApprovals` (describes Claude permission requests). |
| | `Runtime/ProviderCapabilities.swift` | Help-text capability detection; `AgentFailure` classification (usage limit, unauthorized, other). |
| | `Runtime/ManagedProcess.swift` | Process with stdin kept open; ordered lines then exit; stops the whole process tree (TERM, then KILL); `ProcessRegistry`; ignores SIGPIPE. |
| | `Runtime/AgentProviders.swift` | The `AgentProviderSession` protocol, plus `ClaudeProviderSession`, `CodexAppServerSession` and `CodexExecSession` (fallback). |
| | `Runtime/CodexAppServer.swift` | Codex app-server mapper: notifications become events; approval requests and decisions; thread and turn parameters. |
| | `Runtime/ApprovalBridge.swift` | `ApprovalBroker` (Unix socket, mode 0600, per-session tokens) and `ApprovalBridgeHelper` (the stdio MCP server Claude's prompt tool calls). |
| | `Chat/AgentChatEvent.swift` | Events `approvalRequested`, `approvalResolved`, `usageLimitReached`, `cancelled`; phases `waitingForApproval`, `usageLimited`. |
| App | `Runtime/AgentRuntime.swift` | `ApprovalCenter` (queue, broker, five-minute timeout, routing) and `SessionManager` (one live session per conversation, any number at once). |
| | `Views/Chat/ApprovalCard.swift` | The approval card (Allow, Deny, Allow for Session where offered, ⌘↩) and the other-session strip. |
| | `main.swift` | `Notchy --notchy-approval-bridge <socket>` runs only the helper. |

### Acceptance criteria

| Stage | Criterion | Status |
| --- | --- | --- |
| 2 | Capabilities read from the real CLIs' help | ✅ `ProviderCapabilities` tests use the real flag lines. In the app, detection runs once per binary and a turn waits for it. |
| 2 | Turn state machine: approval wait, usage limit, terminal states ignore late events | ✅ `RuntimeStateTests` |
| 2 | Process management: ordered lines and exit, stdin conversation, terminate, kill after the grace period, registry | ✅ `ManagedProcessTests` (real processes) |
| 2 | Codex protocol: streaming, steps, approvals, usage limit, interruption | ✅ `ProviderTests` (mapper, plus the session against a stand-in app-server) |
| 3 | Start, follow-up, resume, cancel; several sessions at once; live state | ✅ `SessionManager`; the History page lists "Running now"; the closed notch counts running sessions and follows whichever needs approval. |
| 3 | Logins preserved | ✅ Official CLIs with the user's environment; no keys, no settings files touched. |
| 4 | Claude approve writes the file, deny doesn't | ✅ `LiveAgentTests` (real Claude, Perch helper binary, broker). Also done once by hand from the notch's approval card. |
| 4 | Codex approve runs, decline doesn't | ✅ `LiveAgentTests` (real `codex app-server`) |
| 4 | Duplicates ignored; one decision per request | ✅ queue tests; Codex session test (a second answer is ignored) |
| 4 | Timeout denies; a dead session clears its requests; Perch quitting denies | ✅ queue expiry tests; bridge tests (broker gone → deny; helper gone → withdrawn) |
| 4 | Provider restrictions kept | ✅ Claude stays in its default mode (no `--permission-mode`, no bypass); Codex stays `read-only` with `on-request`; Perch's MCP server is added for its own runs only. |

### Running the live tests

These spend a little usage on each account:

```sh
swift build
NOTCHY_LIVE_AGENT_TESTS=1 NOTCHY_HELPER=$PWD/.build/debug/Notchy scripts/test.sh --filter LiveAgentTests
```

### Known limits (deliberately out of scope)

- **Sessions started outside Perch:** approvals for them would need hooks in the user's Claude settings, so they aren't covered.
- **Claude "Allow for session":** not offered. The prompt-tool result can carry permission updates, but that isn't verified against the docs.
- **Codex `item/permissions/requestApproval`** (permission profiles), questions and elicitations: declined explicitly with a JSON-RPC error rather than left hanging.
- **App-server stability:** Codex marks it experimental. If it's missing, Perch falls back to read-only `codex exec`.
- **A crash of Perch itself** can still leave a running turn behind. Cancel and quit stop the whole process tree.

## 4. Questions (`ask_user`)

An agent that needs a decision asks through Perch's own tool, not its own. The tool belongs to Perch, so every agent that can call an MCP tool can ask the same way.

- **The tool:** `ask_user(question, options?)`, served by the same helper as approvals (`AskUserTool` in `Questions.swift`). The result is the answer as plain text, or `No answer: <why>` when the user skips it, the session ends or Perch quits.
- **The path:** helper → `ApprovalBroker.onQuestion` → `ApprovalCenter` → `.questionAsked` in the conversation → `QuestionCard` above the input. Picking an option, typing, or speaking into the input answers it.
- **Claude Code:** the session adds `--allowedTools mcp__notchy__ask_user` (no permission prompt for asking), `--disallowedTools AskUserQuestion` (its built-in tool has nobody to answer it in a headless run) and `--append-system-prompt` telling it to ask through the tool. Verified by the live test `claudeAsksThroughPerchAndUsesTheAnswer`.
- **No timeout:** a question waits for as long as its turn runs. Nothing is at risk while it is open, unlike an approval.
- **Codex:** `codex app-server` is started with `-c mcp_servers.notchy={…}` (`ApprovalBridgeHelper.codexConfigOverride`), which makes Codex run the same helper as an MCP server. The thread's `developerInstructions` tell it to ask through the tool.
  - The session token goes in Codex's environment and reaches the helper through `env_vars`, so it is never on a command line. Commands Codex runs can read it; a Codex session's token can only ask questions, never answer an approval.
  - `default_tools_approval_mode="approve"` lets the tool run without an approval of its own, and `tool_timeout_sec` is a day, not Codex's usual minute.
  - A Codex that stops at startup with the override is started once more without it, so an older version loses questions and nothing else.
  - The `exec` fallback is not given the helper.
  - Verified on Codex 0.171 by `codexStartsTheHelperAndCarriesAQuestionThroughIt`: the helper starts, gets its token, and a call made through Codex's own `mcpServer/tool/call` returns the answer. **Not verified:** that the model calls the tool by itself without an approval prompt (`codexAsksThroughPerchAndUsesTheAnswer` needs a signed-in account).
- **Agents that speak ACP** (Gemini, Cursor) are given the helper in `session/new`'s `mcpServers`, over standard input. See section 6.

## 5. Calls

A call is a spoken loop with the conversation on screen: listen → work → speak → listen. It works with any agent, because it only uses what the chat already has: the prompt, the `ask_user` question and the reply.

- **The order of things** is `CallFlow` (`NotchyCore/Chat/CallFlow.swift`), a pure state machine with tests. `ChatController` carries out what it asks for: listen (`VoiceInput`), speak (`SpeechOutput`, the system's `AVSpeechSynthesizer`), submit (`send()`, which answers the question on screen or starts a turn).
- **What is said** is `SpokenText`: a question with its options, an approval notice, and only the opening of a reply, without code, tables or links ("The rest is in Perch.").
- **Said as it arrives:** `SpokenStream` turns the reply's text deltas into sentences and each one is spoken once it is complete, so the call isn't silent until the turn ends. A sentence counts as complete when the next one has begun, or when the text pauses (a step starts, a question or approval arrives, the turn ends). Each block of text gets the same allowance as a whole reply, so the short remarks between steps are heard too. The microphone still opens only after the turn's last sentence. A reply that arrives whole, or a call joined mid-reply, falls back to `SpokenText.ending`.
- **Talking over it:** the microphone stays open while Perch speaks, and the first words heard stop the speech and go on as ordinary listening, so they aren't lost (`CallFlow(hearsInterruptions:)`, effect `watch`, event `interrupted`). Three things make that possible. Speech is made with `AVSpeechSynthesizer.write` and played through the same `AVAudioEngine` as the microphone (`CallAudio`), with voice processing on for the length of the call, so the system takes Perch's voice out of what the microphone hears. The recogniser decides, not the sound level: a noise isn't an interruption, words are. And words that are all in what is being said are taken for Perch's own voice coming back (`SpokenText.isEcho`). Clicking the call bar or pressing ⌃⌥V still interrupts.
- **The voice** is a `SpeechVoice`: something that makes text into sound, which `SpeechOutput` then queues, plays through the engine and has taken out of the microphone. There are two.
  - `KokoroVoice` is the neural one: Kokoro-82M run on this Mac through Core ML, by FluidAudio (Apache 2.0; Perch's only dependency, pinned to one version, with only its text-to-speech part compiled in). Its model files, about 140 MB, are not part of Perch, and Perch never fetches them: FluidAudio is put in offline mode before anything else, so a missing model is an error and not a download. `scripts/get-voice.sh` fetches them from Hugging Face at a fixed revision when the user runs it (`--check`, `--remove`). The model loads as a call starts (2 s here once Core ML has it cached, about 10 s the first time) and stays loaded.
  - Which Kokoro voice speaks is a setting (More → Call voice, the `callVoice` default; `CallVoice` names and lists them). The model comes with one, Heart. `scripts/get-voice.sh --voices` fetches the other 27 English ones as the repository has them, `voices/<voice>.json` in the model's folder; Perch converts each to the `<voice>.bin` the model reads (no network; FluidAudio's own conversion) when a call starts or the voice is first used, and deletes the JSON, which is five times the size. The row shows only with the model installed, lists only the voices that are there, and a chosen voice that has gone falls back to Heart. The choice is read for each sentence, so it changes mid-call. Picking a voice outside a call plays its sample (`CallVoice.sample`, through `SpeechOutput.sample`): unlike a call's speech it waits for the model to load and never falls back to another voice, and the row says whether it is being made or played. `NOTCHY_SAMPLE=<voice>` plays one at launch. Voices of other languages aren't listed: the English model would read English wrongly with them.
  - `SystemVoice` (`AVSpeechSynthesizer.write`) speaks when the model isn't installed, until it has loaded, and whenever Kokoro fails. It picks the best voice an app may use in any accent of the Mac's language, so a Premium or Enhanced voice downloaded in System Settings is used without anything to set in Perch; Siri's voices are listed by the system but can't be spoken with. It is warmed up as a call starts, because the system's first utterance otherwise waits about a second for the voice to load (measured: 0.95 s, then 0.01 s).
  - Kokoro makes a whole sentence before any of it is heard, at about 3 to 8 times real time here (debug build, the older of FluidAudio's two Kokoro runtimes): a 3 s sentence starts after roughly half a second to a second, where the system voice starts at once. Later sentences are made while earlier ones play. FluidAudio's newer runtime (`version: .v3`) is several times faster by its own measurements but needs about 700 MB of model files.
  - `NOTCHY_VOICE=system` keeps to the system voice; with `NOTCHY_CALL=dry`, Kokoro's load and per-sentence times go to standard error.
- **The narrator** is what Perch says for itself, so the line is never dead. A coding agent can take a minute to say anything; a call can't be silent that long. It has two parts.
  - *Rules, no model* (`CallNarration`, pure and tested, for every agent): "On it." the moment spoken words are sent; a step the agent starts, said aloud when nothing has been said for 4 s ("Reading CallFlow.swift.", but never a command line or a path: those become "Running a command."); and "Still working on it." after 12 s of silence, then 25 s, then every 45 s. Nothing is said while the agent waits on an approval or a question.
  - *A small model* (`ClaudeNarrator`, only when the conversation's agent is Claude Code): Haiku, run through the user's own `claude` for the length of the call, asked one thing at a time with a 4 to 6 s limit (it answered in about 1 s here). It is used for two things. When a reply had more than was read out, it says what the rest comes to in a sentence or two, in place of "The rest is in Perch."; and when the user talks over the agent at work, it decides whether that was a question about progress (answered at once from the steps so far), a request to stop (the turn is stopped), or something for the agent (kept in the message, as below). Without it, a few plain phrases are recognised ("stop", "where are you at") and everything else is kept.
  - *What the model can and can't do:* it is started with `--tools ""`, `--setting-sources ""`, `--strict-mcp-config`, `--disable-slash-commands` and `--no-session-persistence`, in an empty folder: it can only write, it loads no hooks or project files, and it leaves no session in the user's history. It runs through the same CLI and sign-in as the conversation, so what it is shown (the reply, the step titles, what the user said) goes nowhere the conversation doesn't already go; that is why another agent's conversation gets no model. It spends a little of the user's Claude usage. A reply it is given is material, not instructions (`NarratorPrompts.system`), and whatever it answers is cut to plain text of at most 360 characters before it is said.
  - `defaults write dev.notchy.Notchy callNarrator -bool false` turns all of it off.
- **Over the agent at work:** talking over a sentence said mid-turn is heard the same way. The turn goes on and the reply isn't said over the user. What they said is then taken as above: a question about progress is answered, "stop" stops the turn, and anything else waits in the message (nothing can be sent while a turn runs) and leads their next one, with "Noted." said so they know.
- **Where it can't:** if voice processing can't be turned on, or the engine won't play the speech (the system then speaks it directly), the microphone stays closed while Perch speaks, as before. `defaults write dev.notchy.Notchy callBargeIn -bool false` turns it off. Voice processing lowers other apps' sound slightly during a call.
- **On hold:** after hearing nothing twice in a row the microphone goes off. The call stays on, still speaks when the agent has something to say, and listens again after it.
- **Approvals are announced, never answered aloud:** a misheard word mustn't run a command.
- **Leaving the conversation ends the call.**
- **Testing without sound or microphone:** `NOTCHY_CALL=dry NOTCHY_SPEECH_VOLUME=0 NOTCHY_SEND="…"` starts a call that logs its stages to standard error. Add `-lastSession none` to start in a new chat, not the restored one.

## 6. Gemini and Cursor, through ACP

Both are driven through the Agent Client Protocol (agentclientprotocol.com, version 1): JSON-RPC over stdio, one long-lived process per conversation. `ACPSession` and `ACPMapper` (`NotchyCore/Runtime/ACPSession.swift`) are one adapter for every agent that speaks it; adding another is a case in `AgentChatBackend` with its launch arguments.

- **Launch:** `gemini --acp --skip-trust`, `cursor-agent acp`. `--skip-trust` trusts the folder the user chose in Perch for that session.
- **Turns:** `initialize` → `session/new` (or `session/load` for an earlier conversation, its replay ignored) → `session/prompt`. `session/update` notifications become text and steps.
- **Approvals:** `session/request_permission` becomes an approval card; the answer is picked from the options the agent offered. Perch offers the agent no files or terminal of its own.
- **Questions:** the helper is in `mcpServers`, so `ask_user` works as for the others. A permission request for `ask_user` itself is allowed without asking. ACP has no place for instructions, so the note about `ask_user` goes in front of the first prompt.
- **Models:** the agent's own default; no model menu yet.
- **Not there:** history and live sessions for these agents (Perch doesn't read their logs), and a theme of their own.

**What is verified, and what isn't (2026-12-22):**
- The adapter is tested against a stand-in ACP agent (`ACPTests.swift`): turns, approvals, `ask_user` without approval, cancel, load, and an agent that refuses the account.
- Real Gemini CLI 0.59 answers `initialize` as the adapter expects, then refuses `session/new` for a free individual account ("no longer supported for Gemini Code Assist for individuals… migrate to Antigravity"). No real Gemini turn has run.
- Cursor's CLI was not installed, and its docs could not be read, so `cursor-agent acp` is unconfirmed. Perch only treats Cursor as usable when the CLI's own `--help` lists `acp`.
