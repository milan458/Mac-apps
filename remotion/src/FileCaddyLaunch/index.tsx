import React from "react";
import { Html5Audio, Sequence, interpolate, staticFile } from "remotion";
import "../FileCaddyPromo/theme";
import {
  CUES,
  SCENES,
  SceneId,
  TOTAL,
  VoId,
  sec,
  voDur,
  wordAt,
} from "./timeline";
import { Limits } from "./scenes/Limits";
import { Reveal } from "./scenes/Reveal";
import { Top5 } from "./scenes/Top5";
import { VideoTool } from "./scenes/VideoTool";
import { PdfTool } from "./scenes/PdfTool";
import { HeicTool } from "./scenes/HeicTool";
import { BgTool } from "./scenes/BgTool";
import { TranscribeTool } from "./scenes/TranscribeTool";
import { Montage } from "./scenes/Montage";
import { Promises } from "./scenes/Promises";
import { Outro } from "./scenes/Outro";

export const LAUNCH_DURATION = TOTAL;

const VIEWS: Record<SceneId, React.FC> = {
  limits: Limits,
  reveal: Reveal,
  top5: Top5,
  video: VideoTool,
  pdf: PdfTool,
  heic: HeicTool,
  bg: BgTool,
  transcribe: TranscribeTool,
  montage: Montage,
  promises: Promises,
  outro: Outro,
};

const VOS = Object.keys(CUES) as VoId[];

// Sound effects, placed on the spoken word they belong to.
const SFX: { file: string; t: number; vol: number }[] = [
  { file: "sfx-error", t: wordAt("vo01", "File") - 0.05, vol: 0.7 },
  { file: "sfx-error", t: wordAt("vo01", "Attachment") - 0.05, vol: 0.7 },
  { file: "sfx-error", t: wordAt("vo01", "Upload") - 0.05, vol: 0.7 },
  { file: "sfx-whoosh", t: SCENES.reveal[0] - 0.2, vol: 0.8 },
  { file: "sfx-whoosh", t: SCENES.video[0] - 0.2, vol: 0.45 },
  { file: "sfx-error", t: wordAt("vo05", "Discord"), vol: 0.4 },
  { file: "sfx-chime", t: wordAt("vo05", "9"), vol: 0.55 },
  { file: "sfx-whoosh", t: SCENES.pdf[0] - 0.2, vol: 0.45 },
  { file: "sfx-chime", t: wordAt("vo06", "Done"), vol: 0.6 },
  { file: "sfx-whoosh", t: SCENES.heic[0] - 0.2, vol: 0.45 },
  { file: "sfx-error", t: wordAt("vo07", "refuses"), vol: 0.45 },
  { file: "sfx-chime", t: wordAt("vo07", "Dates"), vol: 0.45 },
  { file: "sfx-whoosh", t: SCENES.bg[0] - 0.2, vol: 0.45 },
  { file: "sfx-whoosh", t: wordAt("vo08", "Gone"), vol: 0.35 },
  { file: "sfx-whoosh", t: SCENES.transcribe[0] - 0.2, vol: 0.45 },
  { file: "sfx-whoosh", t: SCENES.montage[0] - 0.2, vol: 0.45 },
  { file: "sfx-whoosh", t: SCENES.promises[0] - 0.2, vol: 0.45 },
  { file: "sfx-whoosh", t: wordAt("vo11", "No", 2) + 0.9, vol: 0.5 },
  { file: "sfx-chime", t: wordAt("vo11", "$19"), vol: 0.5 },
  { file: "sfx-chime", t: CUES.vo12 - 0.1, vol: 0.6 },
];

// Music: full between lines, ducked under the voice.
const MUSIC_UP = 0.55;
const MUSIC_DUCK = 0.16;
const RAMP = 8;
const SPANS = VOS.map(
  (id) => [sec(CUES[id]) - 4, sec(CUES[id] + voDur(id)) + 2] as const,
);
const musicVolume = (f: number) => {
  let duck = 0;
  for (const [a, b] of SPANS) {
    const d = interpolate(f, [a - RAMP, a, b, b + RAMP * 2], [0, 1, 1, 0], {
      extrapolateLeft: "clamp",
      extrapolateRight: "clamp",
    });
    duck = Math.max(duck, d);
  }
  const fade = interpolate(f, [0, 10, TOTAL - 45, TOTAL], [0, 1, 1, 0], {
    extrapolateLeft: "clamp",
    extrapolateRight: "clamp",
  });
  return (MUSIC_UP - (MUSIC_UP - MUSIC_DUCK) * duck) * fade;
};

export const FileCaddyLaunch: React.FC = () => (
  <>
    {(Object.keys(SCENES) as SceneId[]).map((id) => {
      const View = VIEWS[id];
      const from = sec(SCENES[id][0]);
      return (
        <Sequence
          key={id}
          name={id}
          from={from}
          durationInFrames={sec(SCENES[id][1]) - from}
        >
          <View />
        </Sequence>
      );
    })}
    <Html5Audio src={staticFile("music/launch-bed.mp3")} volume={musicVolume} />
    {VOS.map((id) => (
      <Sequence key={id} name={id} from={sec(CUES[id])} layout="none">
        <Html5Audio src={staticFile(`audio/${id}.mp3`)} volume={1} />
      </Sequence>
    ))}
    {SFX.map((s, i) => (
      <Sequence
        key={i}
        name={s.file}
        from={Math.max(0, sec(s.t))}
        layout="none"
      >
        <Html5Audio src={staticFile(`audio/${s.file}.mp3`)} volume={s.vol} />
      </Sequence>
    ))}
  </>
);
