# The Wire

A 43-second film for Perch, 1920×1080 at 60 fps. The finished video is `renders/the-wire.mp4`;
`renders/the-wire-master.mp4` is the same film at full quality, for editing or uploading.
`renders/the-wire-v1.mp4` is the first cut, with voices only in the phone call.
The scene plan is in [STORYBOARD.md](STORYBOARD.md), with where its numbers come from.

## Making it again

```bash
node tools/make-audio.mjs     # writes assets/audio/{music,sfx,voice}.wav
npm run check
npx --yes hyperframes@0.10.63 render --fps 60 --quality high --workers 2 -o renders/the-wire-master.mp4
ffmpeg -i renders/the-wire-master.mp4 -c:v libx264 -crf 21 -maxrate 24M -bufsize 48M -pix_fmt yuv420p \
  -c:a copy -movflags +faststart renders/the-wire.mp4
```

| File | What it holds |
|------|---------------|
| `film/film.js` | All the choreography, on one GSAP timeline in film seconds |
| `film/print.js` | The PixiJS shader: halftone paper, rays, rings, torn edges |
| `film/film.css`, `index.html` | Type, layout, and the props drawn as SVG |
| `film/data.js` | The real waits, and the loudness of each spoken line |
| `tools/cut.mjs` | Cuts the figures out of the source pictures; makes the paper and grain |
| `tools/make-audio.mjs` | Synthesises the band and every sound effect, and places the voices |

Sound effects are placed at the times used in `film/film.js`. If you move something there, move its
sound in `tools/make-audio.mjs` too.

## Pictures

All are public domain or CC0. All but the moon come from Wikimedia Commons.

| Used for | Source |
|----------|--------|
| The man | "Man wearing Stetson hat talking on 'candlestick' telephone", public domain |
| The telephone | "Telephone, Model 3 G, Candlestick, Automatic Electric Company, Chicago, 1918-1919", Museum für Angewandte Kunst Köln, CC0 |
| The sparrows | Robert Havell after John James Audubon: Song Sparrow (1827), Swamp Sparrow (1829), Chipping Sparrow (1831), National Gallery of Art, CC0 |
| The swallows | John Gould, *The Birds of Europe*: Rufous Swallow, Chimney Swallow, public domain |
| The moon | NASA Goddard, GSFC_20171208_Archive_e000868 |

## Voices and type

| Who | Voice | Files in `assets/voice/` |
|-----|-------|--------------------------|
| The agent, and the bird "Claude Code" | Perch's own call voice, Kokoro `af_heart` | `agent-*`, `bird-claude` |
| The narrator | Kokoro `am_michael` | `narrator-*` |
| The other birds | Kokoro `am_puck` (Codex), `bf_emma` (Gemini), `af_bella` (Cursor) | `bird-*` |
| The person | ElevenLabs "Cole – Casual, Calm & Conversational" (`eleven_v4`) | `person-*` |

The Kokoro lines were made on this Mac with the model Perch uses. When each one starts is set in
`tools/make-audio.mjs`; the ones that move the cursor or the wire are also in `V` in `film/film.js`.
After changing one of those, run `node tools/make-data.mjs` first.

The question and answer are shortened from the real call recorded for `../perch-calls`, and the reply
on screen is that call's real result. The type is League Gothic, Fraunces and IBM Plex Mono.
