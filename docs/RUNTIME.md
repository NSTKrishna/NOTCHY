# NOTCHY Phase 1: Unified Agent Runtime and Approval Inbox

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

- **Claude Code.** Each turn runs `claude -p --output-format stream-json --verbose --include-partial-messages [--model] [--effort] [--resume]`, with the prompt on stdin. Since 2.1.302, `-p` starts in Manual mode, so anything needing approval is **denied** and NOTCHY's runs are effectively read-only.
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
- Per the permission docs, deny rules apply in every mode before any prompt tool is asked. So approving in NOTCHY cannot override a user's deny rule.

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

1. **Approval transport.** The bridge socket must accept only NOTCHY's own children:
   - Unix socket in the per-user `$TMPDIR` (a 0700 folder), mode 0600.
   - A random per-session token, in an owner-only (0600) MCP config file inside a private (0700) folder, never on a command line.
   - The token maps to one session.
2. **No permission widening.**
   - Claude stays in its default (Manual) mode; NOTCHY never passes `bypassPermissions`, `acceptEdits` or `dontAsk`.
   - Codex stays in the `read-only` sandbox with `on-request` approvals; NOTCHY never uses `danger-full-access` or `never` with writes.
   - User deny rules and the Codex sandbox still apply.
3. **Fail closed.** No decision within the timeout, a lost connection, or the app quitting all mean **deny**.
4. **No MCP side effects.** NOTCHY adds its approval server through `--mcp-config` for its own runs only. It doesn't pass `--strict-mcp-config`, so the user's MCP setup is unchanged, and it never edits `~/.claude/settings.json`.
5. **Processes outliving NOTCHY.** On quit, whether from the app or from SIGTERM (`kill`, logout, shutdown), NOTCHY denies pending approvals and stops every agent's whole process tree (SIGTERM, then SIGKILL after 2 s). A hard crash or SIGKILL can still orphan a turn; a later phase can use process groups.
6. **Existing, unchanged:**
   - The login-shell PATH probe runs the user's rc files with a 4 s timeout.
   - The prompt goes in on stdin, so it can't be read as flags.
   - Logs are read locally and nothing is sent anywhere.

### 1.7 Performance review

- **Codex:** one app-server process per session, kept alive between turns. That's cheaper than one `exec` per turn and is required for approvals.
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

Dispatcher, Agent Race, routing, approvals for sessions NOTCHY didn't start (which would need hooks in user settings), and pause (no CLI supports it).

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
| 4 | Claude approve writes the file, deny doesn't | ✅ `LiveAgentTests` (real Claude, NOTCHY helper binary, broker). Also done once by hand from the notch's approval card. |
| 4 | Codex approve runs, decline doesn't | ✅ `LiveAgentTests` (real `codex app-server`) |
| 4 | Duplicates ignored; one decision per request | ✅ queue tests; Codex session test (a second answer is ignored) |
| 4 | Timeout denies; a dead session clears its requests; NOTCHY quitting denies | ✅ queue expiry tests; bridge tests (broker gone → deny; helper gone → withdrawn) |
| 4 | Provider restrictions kept | ✅ Claude stays in its default mode (no `--permission-mode`, no bypass); Codex stays `read-only` with `on-request`; NOTCHY's MCP server is added for its own runs only. |

### Running the live tests

These spend a little usage on each account:

```sh
swift build
NOTCHY_LIVE_AGENT_TESTS=1 NOTCHY_HELPER=$PWD/.build/debug/Notchy scripts/test.sh --filter LiveAgentTests
```

### Known limits (deliberately out of scope)

- **Sessions started outside NOTCHY:** approvals for them would need hooks in the user's Claude settings, so they aren't covered.
- **Claude "Allow for session":** not offered. The prompt-tool result can carry permission updates, but that isn't verified against the docs.
- **Codex `item/permissions/requestApproval`** (permission profiles), questions and elicitations: declined explicitly with a JSON-RPC error rather than left hanging.
- **App-server stability:** Codex marks it experimental. If it's missing, NOTCHY falls back to read-only `codex exec`.
- **A crash of NOTCHY itself** can still leave a running turn behind. Cancel and quit stop the whole process tree.
