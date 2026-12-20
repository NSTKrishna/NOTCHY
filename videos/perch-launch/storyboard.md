# Perch launch film: storyboard

60 seconds, 1920 × 1080, 60 fps, no voiceover. The story reads without sound: type, product, cursor.
120 BPM, so every scene change lands on the half-second grid.

Every shot of Perch is a recording of the app itself (see `asset-manifest.json`). The desktop behind
it, the Terminal window and the scene 1 windows are designed backdrops, not recordings.

| # | Time | Scene | What happens | On-screen type | Footage |
|---|------|-------|--------------|----------------|---------|
| 1 | 0:00–0:05 | The problem | From black, a desktop crowded with agent windows. The cursor hops between four of them, each one coming forward in turn. Fades to black. | More agents. / More windows. / More distractions. | Designed windows |
| 2 | 0:05–0:11 | The reveal | The top edge of a MacBook display. The camera closes in on the notch; at 0:06.8 it comes alive with the agent's pet and a status; the cursor arrives and at 0:08.4 it opens into the chat. | Meet Perch. / Your AI agents. Always within reach. | `notch-reveal` |
| 3 | 0:11–0:19 | Chat without switching windows | Over a code editor, the notch opens on hover. A prompt is typed and sent to Claude Code, the agent's steps stream in, and the notch retracts while the pet keeps working. | Stay in your flow. | `notch-chat-type` (1.5×), `notch-chat-steps`, `notch-chat-retract` |
| 4 | 0:19–0:28 | Your agents, connected | A Claude Code session starts in Terminal. The closed notch notices it. The side dock opens with the session under "Working now"; its page shows the live steps and Continue Here; choosing it opens the notch on that same session. | Start anywhere. / Continue here. | `notch-outside`, `dock-live-a/b/c`, `notch-continue` |
| 5 | 0:28–0:37 | Manage multiple agents | Two Perch sessions run at once (the closed notch counts 2). The dock lists both, then shows model and effort, then project folders; choosing the other working session opens it in the notch. | One space. / Multiple agents. | `notch-multi-a/b`, `dock-multi-a/b/c/d` |
| 6 | 0:37–0:44 | You're still in control | The agent asks to run `npm test`. The approval card appears in the notch; the cursor reviews it and allows it; the agent carries on. | Powerful agents. / You're still in control. | `notch-approval` |
| 7 | 0:44–0:51 | Make it feel alive | Three beats: an image dropped into the input; the dock switching from Claude Code to Codex (the theme and pet change); the notch retracting and the pet reporting Done. | Native. / Lightweight. / Alive. | `notch-attach`, `dock-switch`, `notch-done` |
| 8 | 0:51–1:00 | Brand finale | The desktop falls away to a dark screen with the notch still there. Screen and notch draw in to become the Perch mark. Wordmark, line, call to action, the pet, fade to black. | perch. / Your AI agents. / Always within reach. / Available for macOS. / Join the beta | App icon, pet from `notch-outside` |

## Sound

| Time | Music | Effects |
|------|-------|---------|
| 0:00–0:08 | Low drone and thin air, a swell rising into the reveal | A low hit and a tick on each of the three lines |
| 0:08.4 | Chord bloom | Deep bass impact and the notch-open sound, together |
| 0:11–0:51 | Chords every two bars, eighth-note plucks, soft pulse; a lift from 0:43 | Notch open and retract, clicks, a two-note chime on Continue Here and on Allow, a three-note chime on Done |
| 0:51–1:00 | F major opening out to D major, then a fade | A low bloom as the mark forms |

## Left out, and why

- **Voice input.** It needs a live microphone and speech; it could not be recorded unattended, so scene 7 has three beats, not four.
- **Codex at work.** The Codex CLI on the recording Mac was signed out, so Codex appears where it genuinely does there: in the agent switcher, with its own theme and pet. Both working sessions in scene 5 are Claude Code.
- **Approvals for sessions started elsewhere.** Not built, so not shown; the approval in scene 6 is for a session Perch runs.
- **A URL in the finale.** None was provided.
