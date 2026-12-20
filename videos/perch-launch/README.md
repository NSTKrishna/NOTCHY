# Perch launch film

A 60-second launch film for Perch, built with [HyperFrames](https://hyperframes.heygen.com):
HTML, CSS and GSAP timelines rendered to video. Every shot of Perch is a recording of the app.

## What's here

| Path | What it is |
|------|------------|
| `index.html` | The root timeline: eight scene slots and two audio tracks. Generated. |
| `compositions/scene-*.html` | One file per scene. Generated. |
| `tools/build-scenes.mjs` | The source of the scenes: tokens, the macOS stage, the cursor, the type component and each scene's timeline. Edit this, then rebuild. |
| `tools/make-audio.mjs` | Synthesises the soundtrack and sound effects. |
| `tools/cut-clips.sh` | Cuts the film's clips from the raw window recordings. |
| `tools/make-voice.sh` | Lays the narration lines (`assets/voice/line-1.wav` … `line-8.wav`) on the timeline and makes the softer music bed that dips under them. Replace those files with your own recordings and run it again to change the voice. |
| `tools/make-cuts.sh` | Makes the 30-second cut and the thumbnail from the rendered master. |
| `tools/stage/desktop.html` | The designed desktop backdrop (rendered to `assets/stills/workspace.png`). |
| `styles/tokens.css` | The design tokens, for reference. |
| `assets/recordings/` | The clips, VP9 WebM with alpha. |
| `assets/stills/`, `assets/branding/`, `assets/audio/` | Stills, the app icon, music and effects. |
| `renders/` | Finished files. |
| `storyboard.md` | Scene-by-scene storyboard with timings. |
| `asset-manifest.json` | Every clip: which take, which seconds, what it shows, where it is used. |
| `QA.md` | What was checked on the final renders. |

## Render

Needs Node 22+ and FFmpeg.

```bash
# sound: not kept in git, so build it once after cloning
node tools/make-audio.mjs        # music and sound effects
tools/make-voice.sh              # narration track and the music bed under it

# 16:9 master, 60 fps
node tools/build-scenes.mjs wide
npx hyperframes check
npx hyperframes render -f 60 -q high -o renders/perch-launch-60s.mp4

# 30-second cut and thumbnail, from the master
tools/make-cuts.sh

# 9:16 vertical
node tools/build-scenes.mjs tall
npx hyperframes render -f 60 -q high -o renders/perch-launch-vertical.mp4
node tools/build-scenes.mjs wide      # leave the project on the 16:9 build
```

`node tools/make-audio.mjs` rebuilds the audio; it is seeded, so the files come out the same each run.

## Change something

- **Copy, timing, camera, cursor**: `tools/build-scenes.mjs`. Each scene is one block; times are seconds from the start of that scene. Rebuild, then `npx hyperframes check` and `npx hyperframes snapshot --at <seconds>` to look at frames.
- **Colours and type**: `TOKENS` at the top of `tools/build-scenes.mjs` (mirrored in `styles/tokens.css`).
- **A sound effect's timing**: the cue list near the end of `tools/make-audio.mjs`, in film seconds.
- **Preview**: `npx hyperframes preview`.

The scene files and `index.html` are generated, so edit the generator, not them; a rebuild overwrites hand edits.

## Re-recording footage

The raw recordings are not in the repository (they are several gigabytes). `asset-manifest.json`
describes how they were made: a ScreenCaptureKit recorder that captures only Perch's own windows
with a transparent background, and a copy of the app that plays a timed script of its own actions.
`tools/cut-clips.sh <folder>` turns a folder of raw takes into the clips.
