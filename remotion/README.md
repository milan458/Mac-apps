# FileCaddy videos (Remotion)

```bash
npm install
```

```bash
npm run dev
```

Opens Remotion Studio. **FileCaddyPromo** is the 26-second launch video (1920×1080, 30 fps, hard cuts on a 120 BPM grid).

```bash
npx remotion render FileCaddyPromo out/filecaddy-promo.mp4
```

## Where things go

| Folder | What |
|---|---|
| `public/app/` | Stills and clips cut from the app's screen recordings (personal files cropped out). |
| `public/brand/` | App icon (direction D) and glyphs, copied from `FileCaddy/brand/`. |
| `public/fonts/` | Inter, as on filecaddy.app. |
| `public/music/` | Put a music track here and set the `music` prop in Studio (e.g. `track.mp3`). |
| `src/FileCaddyPromo/scenes/` | One file per scene, in order: Limits, Answer, Pick, Done, Montage, Tools, Promises, End. |

New recordings: cut a clip or still into `public/app/` with ffmpeg and point a scene at it with `staticFile("app/…")`.
