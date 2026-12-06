import React from 'react';
import {AbsoluteFill, Audio, interpolate, Sequence, staticFile, useCurrentFrame} from 'remotion';
import {clamp, Page} from './kit';
import {Count, End, Files, Images, MakeClips, Meet, Pdf, Private, SendOne, TabBar, Tagline, TakesTime, TooBig, Transcribe, VideoFit} from './scenes';

// "Explainer": a light, muted-friendly product walkthrough in the style of the r/buildinpublic
// reference Milan shared: problem → meet → tab-bar walkthrough with one running example → tagline → end card.

type Scene = {id: string; dur: number; C: React.FC<{dur: number}>; tab?: number};

export const explainerScenes: Scene[] = [
  {id: 'send', dur: 120, C: SendOne},
  {id: 'toobig', dur: 96, C: TooBig},
  {id: 'time', dur: 150, C: TakesTime},
  {id: 'meet', dur: 120, C: Meet},
  {id: 'video', dur: 165, C: VideoFit, tab: 0},
  {id: 'clips', dur: 150, C: MakeClips, tab: 0},
  {id: 'audio', dur: 160, C: Transcribe, tab: 1},
  {id: 'images', dur: 140, C: Images, tab: 2},
  {id: 'pdf', dur: 175, C: Pdf, tab: 3},
  {id: 'files', dur: 140, C: Files, tab: 4},
  {id: 'private', dur: 150, C: Private},
  {id: 'count', dur: 110, C: Count},
  {id: 'tagline', dur: 110, C: Tagline},
  {id: 'end', dur: 130, C: End},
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

export const Explainer: React.FC<{music?: boolean}> = ({music = true}) => {
  const frame = useCurrentFrame();
  const vol = interpolate(frame, [0, 20, EXPLAINER_FRAMES - 45, EXPLAINER_FRAMES], [0, 0.75, 0.75, 0], clamp);
  return (
    <Page>
      {music && <Audio src={staticFile('audio/music.mp3')} volume={vol} />}
      {explainerScenes.map((s, i) => (
        <Sequence key={s.id} from={starts[i]} durationInFrames={s.dur} name={s.id}>
          <s.C dur={s.dur} />
        </Sequence>
      ))}
      <AbsoluteFill>
        <Tabs />
      </AbsoluteFill>
    </Page>
  );
};
