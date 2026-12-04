import vo from "./vo.json";

export const FPS = 30;
export const sec = (s: number) => Math.round(s * FPS);

export type VoId =
  | "vo01"
  | "vo02"
  | "vo03"
  | "vo04"
  | "vo05"
  | "vo06"
  | "vo07"
  | "vo08"
  | "vo09"
  | "vo10"
  | "vo11"
  | "vo12";

type Line = {
  id: string;
  text: string;
  dur: number;
  words: { w: string; s: number; e: number }[];
};
const LINES = vo as Line[];
const line = (id: VoId) => LINES.find((l) => l.id === id)!;

/** When each voice-over line starts, in seconds from the top of the video. */
export const CUES: Record<VoId, number> = {
  vo01: 0.6,
  vo02: 6.3,
  vo03: 19.3,
  vo04: 30.1,
  vo05: 34.0,
  vo06: 43.4,
  vo07: 54.4,
  vo08: 64.6,
  vo09: 69.5,
  vo10: 75.5,
  vo11: 87.8,
  vo12: 102.0,
};

export const voDur = (id: VoId) => line(id).dur;

/** Scenes, back to back, in seconds. */
export const SCENES = {
  limits: [0, 18.9],
  reveal: [18.9, 29.9],
  top5: [29.9, 33.6],
  video: [33.6, 43.0],
  pdf: [43.0, 54.0],
  heic: [54.0, 64.2],
  bg: [64.2, 69.1],
  transcribe: [69.1, 75.2],
  montage: [75.2, 87.4],
  promises: [87.4, 101.5],
  outro: [101.5, 112.0],
} as const;
export type SceneId = keyof typeof SCENES;

export const TOTAL = sec(112);

/** Absolute second at which a word of a line is spoken (first match of its start, case-insensitive). */
export const wordAt = (id: VoId, word: string, nth = 0) => {
  const bare = (t: string) => t.toLowerCase().replace(/[^a-z0-9$%-]/g, "");
  const exact = line(id).words.filter((w) => bare(w.w) === bare(word));
  const hits =
    exact.length > nth
      ? exact
      : line(id).words.filter((w) => bare(w.w).startsWith(bare(word)));
  const hit = hits[nth];
  if (!hit) throw new Error(`No word "${word}" #${nth} in ${id}`);
  return CUES[id] + hit.s;
};

/** Frame, relative to the start of a scene, at which a word is spoken. */
export const wf = (scene: SceneId, id: VoId, word: string, nth = 0) =>
  sec(wordAt(id, word, nth) - SCENES[scene][0]);

/** Frame, relative to the start of a scene, at which a line starts. */
export const cueF = (scene: SceneId, id: VoId) =>
  sec(CUES[id] - SCENES[scene][0]);

export const sceneFrames = (scene: SceneId) =>
  [
    sec(SCENES[scene][0]),
    sec(SCENES[scene][1]) - sec(SCENES[scene][0]),
  ] as const;
