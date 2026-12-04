// Scene lengths (seconds) and where each voice line starts inside its scene.
// Voice lines are the ElevenLabs narration split at its pauses (public/audio/vo-N.mp3).
// Regenerate with `node scripts/timing.mjs` after replacing the audio.
import data from './timing.json';

export type Line = {text: string; start: number; end: number};
export type SceneTiming = {id: string; duration: number; voiceAt: number; voiceLength: number; lines: Line[]};

export const FPS = 30;
export const scenes: SceneTiming[] = data.scenes;
export const musicFile: string = data.music;

export const sceneStarts = scenes.reduce<number[]>((acc, s, i) => {
  acc.push(i === 0 ? 0 : acc[i - 1] + scenes[i - 1].duration);
  return acc;
}, []);
export const totalSeconds = scenes.reduce((a, s) => a + s.duration, 0);
export const sec = (s: number) => Math.round(s * FPS);
