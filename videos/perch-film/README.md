# Perch: they live in the notch

A 58.5-second film for Perch, 1920×1080 at 60 fps. The finished video is `renders/perch-film.mp4`;
`renders/perch-film-master.mp4` is the same film at full quality, for editing or uploading.
The scene plan is in [STORYBOARD.md](STORYBOARD.md). [The Wire](../perch-wire/README.md) is the shorter
film about calls only, and the look comes from there.

## Making it again

```bash
node tools/make-audio.mjs     # writes assets/audio/{music,sfx,voice}.wav
npm run check
npx --yes hyperframes@0.10.63 render --fps 60 --quality high --workers 2 -o renders/perch-film-master.mp4
ffmpeg -i renders/perch-film-master.mp4 -c:v libx264 -crf 21 -maxrate 24M -bufsize 48M -pix_fmt yuv420p \
  -c:a copy -movflags +faststart renders/perch-film.mp4
```

| File | What it holds |
|------|---------------|
| `film/film.js` | All the choreography, on one GSAP timeline in film seconds |
| `film/print.js` | The PixiJS shader: halftone paper, rays, rings, torn edges |
| `film/film.css`, `index.html` | Type, layout, and when each recording plays |
| `film/data.js` | The real waits, and the loudness of the spoken lines that move the wire |
| `tools/make-audio.mjs` | Synthesises the band and every sound effect, and places the voices |

Sounds are placed at the times used in `film/film.js`. If you move something there, move its sound too.

## What is real

- **The app.** Everything that appears inside the notch, and the dock, is recorded from Perch with Claude Code
  working on demo projects. The recordings in `assets/app/` come from `../perch-launch`. They are cut
  together, so the work looks quicker than it was, and the typing plays 1.5 times faster.
- **The notch between recordings** is drawn, at the size the recordings have.
- **The graph** is 115 real waits, 30.4 hours. `../perch-wire/STORYBOARD.md` says how they were counted.
- **The call** is shortened from the one recorded for `../perch-calls`.
- The paper windows in the first scene are drawings.

## Voices

| Who | Voice | Files in `assets/voice/` |
|-----|-------|--------------------------|
| The agent, and the bird "Claude Code" | Perch's own call voice, Kokoro `af_heart` | `agent-*`, `bird-claude` |
| The narrator | Kokoro `am_michael` | `narrator-*` |
| The other birds | Kokoro `af_bella` (All done), `am_puck` (I'm stuck, Codex), `bf_emma` (Can I run this) | `bird-*` |
| The person | ElevenLabs "Cole – Casual, Calm & Conversational" (`eleven_v4`) | `person-*` |

The pictures were cut out by `../perch-wire/tools/cut.mjs`. They and the typefaces are credited in [The Wire's README](../perch-wire/README.md#pictures).
