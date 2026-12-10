import React from 'react';
import {AbsoluteFill, Audio, interpolate, Sequence, staticFile, useCurrentFrame} from 'remotion';
import {Background, End, Gif, Heic, Karaoke, Merge, Offline, PdfDiet, Redact, Title, ToWord, Upscale} from './beats';
import {BrowseAnim, CompressAnim, HookAnim, SentAnim} from './animated';
import {Caption, clamp, Scene, Stage} from './ui';

// "The internet's favourite file tools, on your Mac": an animated Discord story, then animated beats for nine popular tools. Voice: vidIQ "Laura - Enthusiast, Quirky
// Attitude" (one file per line, public/audio/tools/vo-NN.mp3). Music: vidIQ Lyria, instrumental.

type Beat = {id: string; dur: number; C: React.FC<{dur: number}>; vo: number; voAt?: number; cap: string; sfx?: {src: string; at: number}[]};

export const beats: Beat[] = [
  {id: 'hook', dur: 222, C: HookAnim, vo: 1, voAt: 16, cap: 'Clip of the year → Discord says no', sfx: [{src: 'buzz', at: 172}]},
  {id: 'compress', dur: 162, C: CompressAnim, vo: 2, cap: 'Drop it on FileCaddy. Pick “Discord”.', sfx: [{src: 'whoosh', at: 0}]},
  {id: 'sent', dur: 162, C: SentAnim, vo: 3, cap: '50.6 MB → 17.6 MB. Sent.', sfx: [{src: 'ding', at: 34}, {src: 'pop', at: 93}]},
  {id: 'title', dur: 186, C: Title, vo: 4, voAt: 6, cap: '', sfx: [{src: 'whoosh', at: 132}]},
  {id: 'pdf', dur: 84, C: PdfDiet, vo: 5, cap: 'PDFs, on a diet', sfx: [{src: 'whoosh', at: 0}, {src: 'pop', at: 60}]},
  {id: 'word', dur: 138, C: ToWord, vo: 6, cap: 'PDF to Word. No retyping. No tears.', sfx: [{src: 'whoosh', at: 0}, {src: 'pop', at: 52}]},
  {id: 'merge', dur: 138, C: Merge, vo: 7, cap: 'Five PDFs walk into a bar. One walks out.', sfx: [{src: 'whoosh', at: 0}, {src: 'ding', at: 62}]},
  {id: 'bg', dur: 72, C: Background, vo: 8, cap: 'Background? Gone.', sfx: [{src: 'whoosh', at: 14}]},
  {id: 'heic', dur: 162, C: Heic, vo: 9, cap: 'HEIC to JPG, so your Windows friends stop asking', sfx: [{src: 'whoosh', at: 0}, {src: 'ding', at: 110}]},
  {id: 'karaoke', dur: 78, C: Karaoke, vo: 10, cap: 'Karaoke night, sorted', sfx: [{src: 'whoosh', at: 0}]},
  {id: 'upscale', dur: 90, C: Upscale, vo: 11, cap: 'Tiny photo? Big glow-up.', sfx: [{src: 'whoosh', at: 0}, {src: 'pop', at: 50}]},
  {id: 'gif', dur: 93, C: Gif, vo: 12, cap: 'Your video, but make it a meme', sfx: [{src: 'whoosh', at: 0}, {src: 'pop', at: 30}]},
  {id: 'redact', dur: 102, C: Redact, vo: 13, cap: 'Black out the bits your landlord shouldn’t see', sfx: [{src: 'whoosh', at: 0}]},
  {id: 'browse', dur: 144, C: BrowseAnim, vo: 14, cap: '', sfx: [{src: 'whoosh', at: 0}, {src: 'ding', at: 128}]},
  {id: 'offline', dur: 132, C: Offline, vo: 15, cap: '', sfx: [{src: 'whoosh', at: 0}, {src: 'buzz', at: 16}]},
  {id: 'end', dur: 150, C: End, vo: 16, voAt: 8, cap: '', sfx: [{src: 'ding', at: 6}]},
];

export const starts = beats.reduce<number[]>((acc, b, i) => [...acc, i === 0 ? 0 : acc[i - 1] + beats[i - 1].dur], []);
export const TOOLS_FILM_FRAMES = starts[starts.length - 1] + beats[beats.length - 1].dur;

const pad = (n: number) => String(n).padStart(2, '0');

export const ToolsFilm: React.FC<{captions?: boolean}> = ({captions = true}) => {
  const frame = useCurrentFrame();
  const bed = interpolate(frame, [0, 15, TOOLS_FILM_FRAMES - 40, TOOLS_FILM_FRAMES], [0, 0.2, 0.2, 0], clamp);
  return (
    <Stage outroAt={starts[starts.length - 1]}>
      <Audio src={staticFile('audio/tools/music.mp3')} volume={bed} />
      {beats.map((b, i) => (
        <Sequence key={b.id} from={starts[i]} durationInFrames={b.dur} name={b.id}>
          <Scene dur={b.dur}>
            <b.C dur={b.dur} />
            {captions && b.cap && <Caption text={b.cap} at={b.voAt ?? 4} />}
          </Scene>
          <Sequence from={b.voAt ?? 4} layout="none">
            <Audio src={staticFile(`audio/tools/vo-${pad(b.vo)}.mp3`)} />
          </Sequence>
          {(b.sfx ?? []).map((s, k) => (
            <Sequence key={k} from={s.at} layout="none">
              <Audio src={staticFile(`audio/tools/${s.src}.mp3`)} volume={s.src === 'whoosh' ? 0.35 : 0.5} />
            </Sequence>
          ))}
        </Sequence>
      ))}
    </Stage>
  );
};
