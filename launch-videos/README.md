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

## Agent skill

Remotion publishes an official agent skill with its best practices. Install it for Claude Code with
`npx skills add remotion-dev/skills` (see remotion.dev/docs/ai/skills).
