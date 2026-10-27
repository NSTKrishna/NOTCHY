# NOTCHY Sprint 0 — Feasibility report

**Status (27 Oct 2026): feasible on the fixture. On real ChatGPT the conversation and a ⌘A
selection were read correctly. A normal paragraph selection, split view and Claude are still
pending.**

Verified on this Mac:
- NOTCHY identifies Chrome and refuses every other app.
- It reads the exact selected text through Accessibility (17/17 fixture captures).
- It extracts the visible page text in reading order, separating the sidebar from the main
  content without site-specific rules.
- The on-device model runs offline under the `en_IN` locale.

The one remaining step is the ChatGPT and Claude run in section 4.

## 1. Test machine

| | |
| --- | --- |
| macOS | 26.6.2 (25G83), arm64 |
| Toolchain | Swift 6.2, Command Line Tools, macOS 26.0 SDK (no Xcode) |
| Browsers | Google Chrome (test target), Brave Browser (daily use) |
| Locale | `en_IN` |

## 2. Results against the acceptance test

| Criterion | Result | Evidence |
| --- | --- | --- |
| Diagnostic app identifies Chrome | **Verified** | Every fixture capture named `com.google.Chrome`, its window title and page URL (read from the page's `AXURL`). The window-server cross-check agreed on the PID. |
| Wrong window never captured silently | **Verified** | When Brave, Finder or VS Code was frontmost at capture time (8 cases across two runs), the probe refused: *"Frontmost app is Brave Browser (com.brave.Browser), not Chrome. Nothing captured."* |
| Selected paragraph extracted where AX exposes it | **Verified on fixture** | 17/17 exact normalised matches across 10 selections: plain, `<strong>`/links, inline code, a multi-line code block, a heading, a list item, curly quotes/emoji, a long paragraph, a scrolled-to paragraph, and prompt-injection text. No-selection returned `nil` both times. Selection took about 1 ms. |
| Visible window text extracted | **Verified on fixture** | 51 spans in reading order, 146 nodes, depth 6, traversal median 10 ms (max 23). Landmarks split the sidebar (`navigation`, 2 spans) from the conversation (`main`, 49 spans). Scrolled to a later section, only that section's 12 spans counted as on screen. |
| Reports whether the local model can run | **Verified** | It reported `appleIntelligenceNotEnabled` while the feature was off, then `available` once it was turned on. |
| Model generates offline | **Verified** | Generated in 8.9 s on the first (cold) call. It did **not** follow the planted "reply PINEAPPLE" instruction. |
| Global activation keeps Chrome frontmost | **Built, not yet exercised** | ⌃⌥N registers without activating the probe. It gets exercised in step 4. |
| Unit tests | **Pass** | 25 tests. |

End-to-end capture took a median of 146 ms (max 312 ms) from snapshot to finished text.

**Real ChatGPT (3 hotkey activations, long conversation, no selection):**
- Chrome was identified 3/3 and the window-server cross-check agreed every time.
- No-selection correctly returned `nil`.
- Each capture read 399 spans (18,612 characters) from 1,905 nodes at depth 26, in
  105–118 ms. Total time was 132–232 ms.
- 12–15 conversation spans were on screen, in top-to-bottom order.
- Two activations used split view, and the probe read the unfocused pane (§3.12, now fixed).

## 3. Findings

### 3.1 `en_IN` works despite `supportsLocale` returning false

`supportsLocale()` is true for `en_US`, `en_GB`, `en` and `fr_FR`, and false for `en_IN` and
`hi_IN`. That stayed false after Apple Intelligence was enabled. `supportedLanguages` (23
languages) has no `en-IN` entry.

Generation still succeeded on this `en_IN` Mac.

**Decision:** NOTCHY must not gate on `supportsLocale(.current)`. Use it as a hint at most, and
handle `unsupportedLanguageOrLocale` from a real generation instead.

### 3.2 The first model call is slow — prewarm it

The first generation took 8.9 s, for an answer of roughly one sentence. Most of that is likely
model loading, though that hasn't been measured separately.

For Sprint One:
- Call `prewarm(promptPrefix:)` with NOTCHY's fixed instructions at activation, before the user
  finishes asking.
- Measure warm latency separately from cold.

The reply was also terse. It mostly restated source sentence 1 and didn't answer "in two
sentences" fully, so prompt quality needs its own evaluation corpus.

### 3.3 Chrome builds the web AX tree on demand; the enabling setters are unsupported

On this Chrome, setting `AXManualAccessibility` returns `attributeUnsupported` and setting
`AXEnhancedUserInterface` returns `notImplemented`. Extraction worked anyway, because Chrome
builds the web tree when it is first queried.

Right after Chrome launches, the web area can be missing for more than a second. One capture
made during launch found none after 3 × 300 ms. The probe now retries up to 6 times.

The setter calls are kept, since they cost nothing and other Chromium builds may honour them.

### 3.4 Chrome marks inline formatting with "StyleGroup" subroles

`<strong>`, `<code>` and similar inline tags are `AXGroup` elements, just like paragraphs. They
are distinguished by subroles such as `AXStrongStyleGroup`; paragraphs have none. Without this
check, "An **offset account** is…" came out as three spans.

The probe treats `AXLink` and any `…StyleGroup` subrole as inline, and paragraphs now come out
whole.

Chrome also exposes `AXDOMIdentifier`, `AXDOMClassList` and a per-node `ChromeAXNodeId`. The
node ID is a candidate stable source ID for "where did that come from?".

### 3.5 Off-screen text in a scroll container reports a 1-pt frame

ChatGPT and Claude scroll an inner container, not the page. Chrome reports nodes scrolled out
of such a container as a 1-pt-tall sliver clamped to the container's edge, so a simple overlap
test called everything visible (55/55).

The probe now ignores frames 1 pt or smaller when deciding visibility. Scrolled to a later
section, 12 of 51 spans are on screen, and they are the right 12.

The same frames are used to break lines between block-styled links. The sidebar now reads
"Offset accounts explained ⏎ Swift concurrency question…" instead of running the titles
together.

### 3.6 The AX focused-application lookup is broken here; the window server works

`AXUIElementCreateSystemWide()` + `AXFocusedApplication` returned `cannotComplete` on every
call. The cross-check now uses the owner of the frontmost normal-layer window from
`CGWindowListCopyWindowInfo` instead. Reading the owner PID needs no Screen Recording
permission. It agreed with `NSWorkspace` on every capture.

### 3.7 The focused window can be a Chrome popup

In one capture, Chrome's AX focused window was its 362×200 "Memory saver" bubble, so no page
was found. The probe now picks the first window with subrole `AXStandardWindow`, checking the
focused window, then the main window, then all windows.

Two related limits:
- `AXWindows` lists only windows on the **current Space**. A Chrome window on another Space is
  invisible to Accessibility, which is fine, since the user can't be looking at it.
- The window title includes the Chrome profile name ("… – Krishna (nst.rishihood.edu.in)").
  Treat titles as personal data in diagnostics.

### 3.8 Selection: `AXSelectedText` on the focused web area is enough

All 15 found selections came from the first strategy: `AXSelectedText` on the focused element,
which was the `AXWebArea`. The ancestor, web-area and text-marker fallbacks were never needed
on the fixture. Keep them until the real-site runs confirm the same, particularly case 4
(focus in the composer while page text is selected).

### 3.9 Traversal must be depth-first pre-order

The plan sketched a breadth-first traversal. Breadth-first returns nodes grouped by depth, which
scrambles reading order. The probe walks the tree depth-first in pre-order, with limits of
5,000 nodes, depth 60 and 2 s.

The fixture only reached depth 6, but **real ChatGPT reached depth 26**. The plan's suggested
limit of 20 would have cut off content. Keep the limit at 60 and watch the pruned count.

### 3.10 Permissions are attributed to the launching app

While NOTCHY is a command-line tool, macOS checks the Accessibility permission of the
terminal or editor that launched it. Once NOTCHY is a signed `.app`, it gets its own entry.
That entry can reset when the code signature changes, so development builds need a stable
signing identity.

### 3.11 Brave is the browser in daily use

Brave is Chromium-based, so the same AX path should work there. Supporting it, along with
Edge and Arc, is a one-line change to `chromeBundleIdentifiers`. Whether to widen beyond
Chrome is a product decision. The plan currently says Chrome-first.

### 3.12 Chrome split view: the first page found can be the wrong pane

Chrome's split view puts two tabs side by side in one window. In two ChatGPT activations:
- The window title named the focused tab "New tab – right view".
- The probe read the ChatGPT pane on the left instead. Its text was confined to the window's
  left half (x 341–696 of 39–1431).
- Nothing in the output flagged the mismatch.

The detector now collects every top-level page in the window and chooses the one containing
the keyboard focus (`paneChoice = focusedPane`). If focus is in none of them, for example in
the address bar, the result is `ambiguous` and the probe prints a warning. Docked DevTools is
the same case. Verifying the fix needs a rerun with split view open (§4, case 11).

**Product question:** if the user invokes NOTCHY with focus in an empty New Tab next to a
ChatGPT pane, which pane do they mean? The rule "the focused pane" is predictable. Either way,
the UI should say which page it is reading ("Reading: ChatGPT — left pane").

### 3.12a Chrome flattens multi-block selections; mapping onto spans restores the structure

A ⌘A selection on real ChatGPT was read correctly: 17,379 characters via `AXSelectedText` on
the web area, in 22 ms. The focus was a group 15 levels below the web area, so the ancestor
walk, capped at 12 levels, never reached it. The web-area step is what found it.

Chrome serialises any selection spanning several blocks as **one run of text**:
- There are no line breaks between messages, paragraphs or list items ("You said:RAG is like
  base model", "…knowledge.• Strengths:…").
- U+FFFC appears wherever an embedded element sits (199 times here).
- `AXStringForTextMarkerRange` and `AXAttributedStringForTextMarkerRange` return exactly the
  same flattened text. The attributed form carries only font and colour attributes.

The fixture missed this because each test selection was a single block.

**Fix:** `SelectionMapper` aligns the selection with the window-text spans, which keep block
boundaries, and returns one block per line plus the IDs of the spans the selection covers.
That is also the source-span provenance the plan needs for "where did that come from?".

How the mapping handles awkward cases:
- **Text no span accounts for** (list bullets, button labels, partly selected first or last
  blocks) is kept, so nothing is lost.
- **Look-alike text:** a long span can also occur by coincidence inside the selection. On the
  fixture, a table cell "Extra repayments" appears inside a later paragraph. To avoid
  anchoring on it, the mapper tries up to 8 anchors and keeps the alignment that covers the
  most text.
- **U+FFFC** now becomes a line break in normalisation.

Results:
- All 15 saved fixture selections re-map exactly to the expected text.
- On the live ChatGPT select-all, 306 of 399 spans mapped, accounting for 93% of the selected
  text.
- Mapping adds about 100 ms to a 17k-character selection in a release build. Normal
  selections are far smaller.

### 3.12b ⌘A selects the whole page, sidebar included

A selection containing at least 80% of the page's text is flagged `coversWholePage`. NOTCHY
should treat that as "no specific selection" and fall back to the visible-window path with
sidebar filtering. Explaining an entire page, chat history included, as if it were the user's
selection would be wrong.

### 3.13 ChatGPT has no `main` landmark

The conversation sits under `AXLandmarkRegion` (372 spans), the sidebar under
`AXLandmarkNavigation` (25) and the header under `AXLandmarkComplementary` (1). Noise
filtering should therefore drop navigation, complementary, banner and content-info. Keeping
only `main` would have dropped the entire conversation.

### 3.14 One key press can fire two activations

Activations 1 and 2 arrived in the same second, with identical results. That is either a
double press or the hotkey repeating while held. NOTCHY should debounce activations, for
example by ignoring a repeat within 500 ms.

## 4. Remaining step: real ChatGPT and Claude

Sign in to ChatGPT and Claude in Chrome. From the repo root, run:

```sh
.build/debug/notchy-probe listen --json-dir .build/real
```

Then press ⌃⌥N in each scenario below. Reports go to `.build/real/`, with text redacted.

| # | Site | Scenario | Chrome identified | Selection strategy / match | On-screen spans / landmarks | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | ChatGPT | One assistant paragraph selected | | | | |
| 2 | ChatGPT | Code block selected | | | | |
| 3 | ChatGPT | No selection, long conversation | ✓ 3/3 | ✓ `nil` | 12–15 of 399 spans; region / navigation / complementary | Depth 26; 2 runs read the unfocused split-view pane (§3.12) |
| 4 | ChatGPT | Focus in composer, text selected in page | | | | |
| 5 | ChatGPT | Scrolled to a later section | | | | |
| 6 | Claude | One assistant paragraph selected | | | | |
| 7 | Claude | Headings + code block visible | | | | |
| 8 | Claude | No selection | | | | |
| 9 | Claude | Artifact panel open | | | | |
| 10 | Either | Two Chrome windows, capture the back one after switching | | | | |
| 11 | ChatGPT | Split view, ChatGPT + another tab, focus in each pane | | | | Expect `Panes … chose focusedPane` |
| 12 | ChatGPT | Select all (⌘A) | ✓ | ✓ webArea, 17,379 chars; 306 spans mapped, 93% | 49 of 399 spans | Flattened by Chrome, restored by `SelectionMapper` (§3.12a); flagged whole page (§3.12b) |

**Go/no-go for Sprint One:** go if these cases show exact selections and readable visible text
in reading order, with no wrong-window captures. If Chrome's AX tree turns out sparse on the
real sites, the ScreenCaptureKit + Vision OCR fallback (S1-G/H) moves up in priority.
