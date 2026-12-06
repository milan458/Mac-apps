# FileCaddy launch videos and posts

A [Remotion](https://www.remotion.dev) project (React → MP4/PNG) for FileCaddy launch videos and social posts.
It uses the real 1.0.4 window screenshots (`public/screens/`, dark and light), the app icon and Inter.

## Use it

```sh
cd launch-videos
npm install
npm run studio          # live preview + editing in the browser
npm run render:sample   # out/launch-sample.mp4 (12 s, 1920x1080, 30 fps)
npm run still:sample    # out/post-square.png
npm run render:all      # the video and all three post sizes
```

In a cloud container without internet to remotion.media, pass the preinstalled browser:
`--browser-executable=/opt/pw-browsers/chromium_headless_shell-1243/chrome-headless-shell-linux64/chrome-headless-shell`.

## What's here

| Id | Size | What |
|---|---|---|
| `Explainer` | 1920x1080, 64 s | Light, muted-friendly walkthrough modelled on a r/buildinpublic product video: problem → meet → Video/Audio/Images/PDF/Files tab-bar walkthrough with one running example → privacy → 101 tools → tagline → end card. Scenes in `src/explainer/`, lengths in `Explainer.tsx`. Music only. |
| `LaunchFilm` | 1920x1080, 77.5 s | The "Too big" launch film ([script](https://claude.ai/artifact/PAuBixBY2LDFrgRoRkvGrw)). Voice: ElevenLabs "Justin Case" (eleven_v4). Music: ElevenLabs Music (eleven_music_v2_5). |
| `LaunchSample` | 1920x1080, 12 s | Sample teaser: title card → Home → Tools → Files → end card. Copy is placeholder. |
| `PostSquare` | 1080x1080 | Instagram / LinkedIn post |
| `PostPortrait` | 1080x1350 | Instagram portrait post |
| `PostWide` | 1600x900 | X / link post |

- `src/brand.ts`: colours, version, price, site, screenshot paths, font loading.
- `src/components.tsx`: `Backdrop` (deep green wallpaper the glass sits on), `AppWindow`, `AppIcon`, `Pill`, enter animations.
- `src/scenes/`: reusable `TitleCard`, `ScreenScene` (headline + sliding app window), `EndCard`.
- Posts take props (`kicker`, `headline`, `screen`), so new posts are a new `<Still>` in `src/Root.tsx`
  or `npx remotion still PostSquare out/x.png --props='{"layout":"square","kicker":"…","headline":"…","screen":"tools"}'`.

New screenshots: export the window (2640x1680 with transparent corners) and save as webp in `public/screens/`.

## The launch film

`src/film/`: one component per scene (`scenes.tsx`), timed by `timing.json`. `scripts/build-film-timing.py <voice.mp3> <music.mp3>`
cuts the narration into one clip per scene (`public/audio/vo-N.mp3`) from its word timings and writes `timing.json`;
edit the plan in that script to retime scenes. Captions come from the same timings (`captions` prop).
Render: `npx remotion render LaunchFilm out/filecaddy-launch-film.mp4`.

## Agent skill

Remotion publishes an official agent skill with its best practices. Install it for Claude Code with
`npx skills add remotion-dev/skills` (see remotion.dev/docs/ai/skills).
