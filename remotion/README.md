# FileCaddy videos (Remotion)

```bash
npm install
```

```bash
npm run dev
```

Opens Remotion Studio. Two compositions:

- **FileCaddyLaunch**: the 1:52 launch video for the website and YouTube, with voice-over, music and sound effects (1920×1080, 30 fps).
- **FileCaddyPromo**: the 26-second silent cut (hard cuts on a 120 BPM grid).

```bash
npx remotion render FileCaddyLaunch out/filecaddy-launch.mp4
```

```bash
npx remotion render FileCaddyPromo out/filecaddy-promo.mp4
```

YouTube captions for the launch video: `captions/filecaddy-launch.en.srt`.

## Launch video

Intro (upload limits, the midnight "free" website) → reveal → the top 5 tools (Compress Video, Compress PDF, HEIC to JPG, Remove Background, Transcribe) → montage of the rest → promises and price → light end card.

Timing is driven by the voice-over. `src/FileCaddyLaunch/timeline.ts` sets when each line starts (`CUES`) and where each scene begins and ends (`SCENES`). Scenes put their text on the spoken word with `wf(scene, line, word)`, using the word timings in `src/FileCaddyLaunch/vo.json`. To move a line, change its cue and the scene edges around it; everything inside follows.

Audio, made with ElevenLabs (flow "FileCaddy launch video"):

| File | What |
|---|---|
| `public/audio/vo01.mp3` … `vo12.mp3` | Voice-over, one file per line (voice: Christian, model eleven_v4). The script is in `vo.json`. |
| `public/audio/sfx-*.mp3` | Error pop, whoosh, chime. |
| `public/music/launch-bed.mp3` | 112-second instrumental bed. It is ducked under the voice in `src/FileCaddyLaunch/index.tsx`. |

## Where things go

| Folder | What |
|---|---|
| `public/app/` | Stills and clips cut from the app's screen recordings (personal files cropped out). |
| `public/app/tiles/` | Tool tiles cropped from the app's own tool grid. |
| `public/app/bg/` | Sample photos and their cut-outs for the Remove Background scene (generated with ElevenLabs). |
| `public/brand/` | App icon (direction D) and glyphs, copied from `FileCaddy/brand/`. |
| `public/fonts/` | Inter, as on filecaddy.app. |
| `src/FileCaddyLaunch/scenes/` | One file per launch-video scene. |
| `src/FileCaddyPromo/scenes/` | One file per scene of the 26-second cut. |

New recordings: cut a clip or still into `public/app/` with ffmpeg and point a scene at it with `staticFile("app/…")`. The HEIC to JPG and Transcribe scenes are animated stand-ins; real screen recordings of those two tools would make them stronger.
