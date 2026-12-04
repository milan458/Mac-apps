import React from 'react';
import {AbsoluteFill, Audio, interpolate, Sequence, staticFile, useCurrentFrame} from 'remotion';
import {brand} from '../brand';
import {Hook, MakeItFit, PayOnce, Private, Reveal, Tools, UsualFix, WithAI} from './scenes';
import {sceneStarts, scenes, sec, musicFile, totalSeconds} from './timing';

// "Too big": the FileCaddy launch film. Script: https://claude.ai/artifact/PAuBixBY2LDFrgRoRkvGrw
// Voice (Justin Case, eleven_v4) and music (eleven_music_v2_5) are from ElevenLabs.

const byId = Object.fromEntries(scenes.map((s, i) => [s.id, {...s, start: sceneStarts[i]}]));

// When a word is spoken inside scene 5, so each tool card lands on its line.
const toolCards = () => {
  const s = byId.tools;
  const find = (needle: string) => {
    const l = s.lines.find((x) => x.text.includes(needle));
    return l ? sec(s.voiceAt + l.start) : 0;
  };
  return {
    cards: [
      {img: 'tools/heic-to-jpg.webp', label: 'HEIC to JPG', at: find('iPhone')},
      {img: 'tools/sign-pdf.webp', label: 'Sign PDF', at: find('Sign')},
      {img: 'tools/transcribe.webp', label: 'Transcribe', at: find('meeting')},
      {img: 'tools/remove-background.webp', label: 'Remove Background', at: find('product')},
      {img: 'tools/merge-pdfs.webp', label: 'Merge PDFs', at: find('product') + 12},
      {img: 'tools/video-to-gif.webp', label: 'Video to GIF', at: find('product') + 22},
    ],
    countAt: find('Fifty'),
  };
};

const SceneFor: React.FC<{id: string}> = ({id}) => {
  switch (id) {
    case 'hook':
      return <Hook />;
    case 'usual':
      return <UsualFix />;
    case 'reveal':
      return <Reveal />;
    case 'fit':
      return <MakeItFit />;
    case 'tools':
      return <Tools {...toolCards()} />;
    case 'private':
      return <Private />;
    case 'ai':
      return <WithAI />;
    default:
      return <PayOnce />;
  }
};

const Captions: React.FC = () => {
  const frame = useCurrentFrame();
  const t = frame / 30;
  let current: string | null = null;
  scenes.forEach((s, i) => {
    for (const l of s.lines) {
      const a = sceneStarts[i] + s.voiceAt + l.start;
      const b = sceneStarts[i] + s.voiceAt + l.end + 0.25;
      if (t >= a && t < b) current = l.text;
    }
  });
  if (!current) return null;
  return (
    <AbsoluteFill style={{justifyContent: 'flex-end', alignItems: 'center', paddingBottom: 56, pointerEvents: 'none'}}>
      <div
        style={{
          fontFamily: brand.font,
          fontSize: 40,
          fontWeight: 600,
          color: '#fff',
          padding: '12px 26px',
          borderRadius: 16,
          background: 'rgba(0,0,0,.55)',
          backdropFilter: 'blur(12px)',
          maxWidth: 1500,
          textAlign: 'center',
        }}
      >
        {current}
      </div>
    </AbsoluteFill>
  );
};

export const FILM_FRAMES = sec(totalSeconds);

export const LaunchFilm: React.FC<{captions: boolean}> = ({captions}) => {
  const reveal = byId.reveal.start;
  const privateStart = byId.private.start;
  const privateEnd = privateStart + byId.private.duration;
  const end = totalSeconds;
  // Music: quiet under the hook, full from the reveal, dipped under "Private", fades at the end.
  const musicVolume = (f: number) => {
    const t = f / 30;
    const base = interpolate(t, [0, reveal - 0.3, reveal], [0.18, 0.22, 0.42], {extrapolateRight: 'clamp'});
    const dip = interpolate(t, [privateStart, privateStart + 0.8, privateEnd - 0.8, privateEnd], [1, 0.6, 0.6, 1], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
    const fade = interpolate(t, [end - 2.5, end], [1, 0], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
    return base * dip * fade;
  };
  return (
    <AbsoluteFill style={{background: '#000'}}>
      {scenes.map((s, i) => (
        <Sequence key={s.id} from={sec(sceneStarts[i])} durationInFrames={sec(s.duration)} name={s.id}>
          <SceneFor id={s.id} />
          {s.voiceLength > 0 && (
            <Sequence from={sec(s.voiceAt)} name={`vo-${s.id}`}>
              <Audio src={staticFile(`audio/vo-${i + 1}.mp3`)} />
            </Sequence>
          )}
        </Sequence>
      ))}
      <Audio src={staticFile(musicFile)} volume={musicVolume} />
      {captions && <Captions />}
    </AbsoluteFill>
  );
};
