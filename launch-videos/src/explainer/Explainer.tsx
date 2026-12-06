import React from 'react';
import {AbsoluteFill, Audio, interpolate, Sequence, staticFile, useCurrentFrame} from 'remotion';
import {clamp, Page} from './kit';
import {Thumbnail} from './Thumbnail';
import {Count, End, Files, Images, MakeClips, Meet, Pdf, Private, SendOne, TabBar, Tagline, TakesTime, TooBig, Transcribe, VideoFit} from './scenes';

// "Explainer": a light, muted-friendly product walkthrough in the style of the r/buildinpublic
// reference Milan shared: problem → meet → tab-bar walkthrough with one running example → tagline → end card.

type Scene = {id: string; dur: number; C: React.FC<{dur: number}>; tab?: number; silent?: boolean};

// Opens on the thumbnail (1280x720, scaled up) so the first frame and any autoplay preview show it.
const Cover: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const out = interpolate(frame, [dur - 10, dur], [1, 0], clamp);
  return (
    <AbsoluteFill style={{opacity: out, filter: `blur(${(1 - out) * 12}px)`}}>
      <div style={{width: 1280, height: 720, transform: 'scale(1.5)', transformOrigin: '0 0', position: 'relative'}}>
        <Thumbnail variant="hook" />
      </div>
    </AbsoluteFill>
  );
};

export const explainerScenes: Scene[] = [
  {id: 'cover', dur: 45, C: Cover, silent: true},
  {id: 'send', dur: 126, C: SendOne},
  {id: 'toobig', dur: 145, C: TooBig},
  {id: 'time', dur: 231, C: TakesTime},
  {id: 'meet', dur: 176, C: Meet},
  {id: 'video', dur: 165, C: VideoFit, tab: 0},
  {id: 'clips', dur: 150, C: MakeClips, tab: 0},
  {id: 'audio', dur: 160, C: Transcribe, tab: 1},
  {id: 'images', dur: 140, C: Images, tab: 2},
  {id: 'pdf', dur: 175, C: Pdf, tab: 3},
  {id: 'files', dur: 142, C: Files, tab: 4},
  {id: 'private', dur: 156, C: Private},
  {id: 'count', dur: 123, C: Count},
  {id: 'tagline', dur: 125, C: Tagline},
  {id: 'end', dur: 185, C: End},
];

export const starts = explainerScenes.reduce<number[]>((acc, s, i) => [...acc, i === 0 ? 0 : acc[i - 1] + explainerScenes[i - 1].dur], []);
export const EXPLAINER_FRAMES = starts[starts.length - 1] + explainerScenes[explainerScenes.length - 1].dur;
export const sceneStart = (id: string) => starts[explainerScenes.findIndex((s) => s.id === id)];

// The tab bar stays put across the walkthrough and only its green pill slides.
const Tabs: React.FC = () => {
  const frame = useCurrentFrame();
  const first = explainerScenes.findIndex((s) => s.tab !== undefined);
  const last = explainerScenes.map((s) => s.tab !== undefined).lastIndexOf(true);
  const a = starts[first];
  const b = starts[last] + explainerScenes[last].dur;
  if (frame < a || frame >= b) return null;
  const idx = explainerScenes.findIndex((s, i) => frame >= starts[i] && frame < starts[i] + s.dur);
  const active = explainerScenes[idx].tab ?? 0;
  const prev = explainerScenes[idx - 1]?.tab ?? active;
  const p = interpolate(frame, [a, a + 12, b - 10, b], [0, 1, 1, 0], clamp);
  return (
    <Sequence from={starts[idx]} layout="none">
      <TabBar active={active} from={prev} p={p} />
    </Sequence>
  );
};

// Each scene's line of narration (ElevenLabs, voice "Emma - Youthful, Upbeat Commercial" (American), eleven_v4, one generation per line) starts this many frames into the scene.
const VOICE_AT = 8;

export const Explainer: React.FC<{music?: boolean; voice?: boolean}> = ({music = true, voice = true}) => {
  const frame = useCurrentFrame();
  const bed = voice ? 0.22 : 0.75;
  const vol = interpolate(frame, [0, 20, EXPLAINER_FRAMES - 45, EXPLAINER_FRAMES], [0, bed, bed, 0], clamp);
  return (
    <Page>
      {music && <Audio src={staticFile('audio/music.mp3')} volume={vol} />}
      {explainerScenes.map((s, i) => (
        <Sequence key={s.id} from={starts[i]} durationInFrames={s.dur} name={s.id}>
          <s.C dur={s.dur} />
          {voice && !s.silent && (
            <Sequence from={VOICE_AT} layout="none">
              <Audio src={staticFile(`audio/explainer/vo-${s.id}.mp3`)} />
            </Sequence>
          )}
        </Sequence>
      ))}
      <AbsoluteFill>
        <Tabs />
      </AbsoluteFill>
    </Page>
  );
};
