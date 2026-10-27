# NOTCHY — Sprint 0 feasibility probe

Proves, before any UI work, that NOTCHY can (1) identify the Chrome window the user is
looking at, (2) read selected and visible text from it through macOS Accessibility, and
(3) run Apple's on-device Foundation Model. Results: [docs/FEASIBILITY.md](docs/FEASIBILITY.md).

Requires macOS 26+ on Apple silicon and Swift 6.2 (Command Line Tools are enough; Xcode is not needed).

## Layout

| Path | What |
| --- | --- |
| `Sources/NotchyProbe/ChromeWindowDetector.swift` | Frontmost-app snapshot, Chrome window/title/URL, enabling Chrome's web AX tree |
| `Sources/NotchyProbe/AccessibilityProbe.swift` | Selected-text strategies and bounded visible-text traversal |
| `Sources/NotchyProbe/SelectionMapper.swift` | Restores block structure and span IDs for selections Chrome flattens |
| `Sources/NotchyProbe/LocalModelAvailability.swift` | Foundation Models availability, locale support, offline test generation |
| `Sources/NotchyProbe/CaptureModels.swift` | `CaptureTargetSnapshot`, `SourceSpan`, site classification, text normalisation |
| `Sources/notchy-probe/` | Diagnostic CLI, including a global-hotkey mode |
| `Fixtures/` | Local chat-like page plus expected selections for deterministic tests |
| `scripts/fixture-test.sh` | Drives Chrome through the fixture and checks every capture |

## Setup

1. **Accessibility:** System Settings › Privacy & Security › Accessibility → enable the app you run
   the probe from (Terminal, iTerm or Visual Studio Code), then restart that app. macOS attributes
   a command-line tool's permission to the app that launched it.
2. **Apple Intelligence:** System Settings › Apple Intelligence & Siri → turn on, then wait for the
   model download.

## Usage

```sh
swift build
.build/debug/notchy-probe check                 # permissions, Chrome, model status
.build/debug/notchy-probe model --generate      # one real on-device generation (works offline)
.build/debug/notchy-probe capture --delay 3     # switch to Chrome within 3 s
.build/debug/notchy-probe listen --json-dir .build/real   # press ⌃⌥N over Chrome, repeatedly
scripts/fixture-test.sh                         # 22 fixture captures; hands off keyboard/mouse while it runs
scripts/test.sh                                 # unit tests
```

`listen` is closest to the real product: the Carbon hotkey never activates the probe, so Chrome
remains frontmost while it is snapshotted. Each activation prints a running tally of how many
captures identified Chrome.

Captured text is printed to the terminal for checking but **redacted from JSON reports** unless
`--include-text` is passed.

Exit codes for `capture`: `0` got text · `1` Chrome found but no text · `2` frontmost app is not
Chrome (nothing captured) · `3` Accessibility not granted · `4` selection differs from
`--expect-selection-file`.
