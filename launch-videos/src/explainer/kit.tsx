import React from 'react';
import {AbsoluteFill, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {brand} from '../brand';

// Light, airy look for the explainer: white page, a soft mint-to-sky wash along the top,
// one bold headline per beat and a white UI card that animates underneath it.

export const ink = '#111418';
export const sub = '#5b6470';
export const line = 'rgba(17,20,24,.08)';
export const green = '#13a05a';
export const blue = '#3b6ff5';
export const red = '#e5484d';
export const orange = '#f0662b';

export const gradGreen = 'linear-gradient(90deg,#13a05a 0%,#1bb39b 55%,#3b8ff5 100%)';
export const gradWarm = 'linear-gradient(90deg,#f0662b 0%,#e5484d 100%)';
export const gradBlue = 'linear-gradient(90deg,#3b6ff5 0%,#7c5cf5 100%)';

export const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;
export const font: React.CSSProperties = {fontFamily: brand.font, color: ink};

export const useSp = (at: number, damping = 18, mass = 0.8) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: frame - at, fps, config: {damping, mass}});
};

export const ease = (t: number) => 1 - Math.pow(1 - Math.min(1, Math.max(0, t)), 3);
export const lerp = (frame: number, a: number, b: number) => ease((frame - a) / Math.max(1, b - a));

export const Page: React.FC<{children?: React.ReactNode}> = ({children}) => {
  const frame = useCurrentFrame();
  const t = frame / 30;
  return (
    <AbsoluteFill style={{background: '#fbfcfd', overflow: 'hidden', ...font}}>
      <div style={{position: 'absolute', left: `${-10 + Math.sin(t * 0.3) * 2}%`, top: '-50%', width: '58%', aspectRatio: '1', borderRadius: '50%', background: 'rgba(67,212,131,.24)', filter: 'blur(140px)'}} />
      <div style={{position: 'absolute', right: `${-12 + Math.cos(t * 0.25) * 2}%`, top: '-52%', width: '56%', aspectRatio: '1', borderRadius: '50%', background: 'rgba(110,150,255,.26)', filter: 'blur(140px)'}} />
      <div style={{position: 'absolute', left: '35%', top: '-30%', width: '35%', aspectRatio: '1', borderRadius: '50%', background: 'rgba(255,255,255,.7)', filter: 'blur(100px)'}} />
      {children}
    </AbsoluteFill>
  );
};

type Part = {t: string; g?: string};

// Words blur and rise in one after another, like the reference's headlines.
export const Headline: React.FC<{parts: Part[]; at?: number; size?: number; top?: number; style?: React.CSSProperties}> = ({parts, at = 0, size = 66, top = 92, style}) => {
  const frame = useCurrentFrame();
  const words: {w: string; g?: string}[] = [];
  parts.forEach((p) => p.t.split(' ').filter(Boolean).forEach((w) => words.push({w, g: p.g})));
  return (
    <div style={{position: 'absolute', top, left: 0, right: 0, textAlign: 'center', fontSize: size, fontWeight: 800, letterSpacing: '-0.035em', lineHeight: 1.12, ...style}}>
      {words.map((x, i) => {
        const p = lerp(frame, at + i * 3, at + i * 3 + 14);
        return (
          <span
            key={i}
            style={{
              display: 'inline-block',
              marginRight: size * 0.24,
              opacity: p,
              filter: `blur(${(1 - p) * 10}px)`,
              transform: `translateY(${(1 - p) * 24}px)`,
              ...(x.g ? {backgroundImage: x.g, WebkitBackgroundClip: 'text', backgroundClip: 'text', color: 'transparent', paddingBottom: 6} : {}),
            }}
          >
            {x.w}
          </span>
        );
      })}
    </div>
  );
};

export const card: React.CSSProperties = {
  background: '#fff',
  borderRadius: 26,
  border: `1.5px solid ${line}`,
  boxShadow: '0 40px 90px rgba(30,50,70,.13), 0 6px 18px rgba(30,50,70,.06)',
};

// Rises and fades in at `at`, fades and lifts out over the last 10 frames of the scene.
export const Enter: React.FC<{at?: number; dur: number; children: React.ReactNode; style?: React.CSSProperties}> = ({at = 4, dur, children, style}) => {
  const frame = useCurrentFrame();
  const p = useSp(at, 20);
  const out = interpolate(frame, [dur - 10, dur], [0, 1], clamp);
  return (
    <div
      style={{
        position: 'absolute',
        inset: 0,
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        opacity: Math.min(1, p * 1.3) * (1 - out),
        transform: `translateY(${(1 - p) * 60 - out * 30}px) scale(${0.96 + p * 0.04})`,
        ...style,
      }}
    >
      {children}
    </div>
  );
};

export const SceneOut: React.FC<{dur: number; children: React.ReactNode}> = ({dur, children}) => {
  const frame = useCurrentFrame();
  const out = interpolate(frame, [dur - 10, dur], [1, 0], clamp);
  return <AbsoluteFill style={{opacity: out}}>{children}</AbsoluteFill>;
};

export const kinds = {
  video: {label: 'MOV', bg: 'linear-gradient(180deg,#f58a6b,#e0502f)'},
  mp4: {label: 'MP4', bg: 'linear-gradient(180deg,#f58a6b,#e0502f)'},
  audio: {label: 'M4A', bg: 'linear-gradient(180deg,#f7c24a,#ec9a1c)'},
  image: {label: 'HEIC', bg: 'linear-gradient(180deg,#62c3f5,#2d7fe0)'},
  jpg: {label: 'JPG', bg: 'linear-gradient(180deg,#62c3f5,#2d7fe0)'},
  pdf: {label: 'PDF', bg: 'linear-gradient(180deg,#a184f8,#6d44e4)'},
  zip: {label: 'ZIP', bg: 'linear-gradient(180deg,#4fd1b4,#16a085)'},
  srt: {label: 'SRT', bg: 'linear-gradient(180deg,#9aa6b4,#66717f)'},
} as const;
export type Kind = keyof typeof kinds;

export const FileTile: React.FC<{kind: Kind; size?: number; style?: React.CSSProperties}> = ({kind, size = 56, style}) => (
  <div
    style={{
      width: size,
      height: size,
      borderRadius: size * 0.26,
      background: kinds[kind].bg,
      color: '#fff',
      display: 'grid',
      placeItems: 'center',
      fontSize: size * 0.28,
      fontWeight: 800,
      flexShrink: 0,
      boxShadow: 'inset 0 1px 0 rgba(255,255,255,.35)',
      ...style,
    }}
  >
    {kinds[kind].label}
  </div>
);

export const CheckIcon: React.FC<{size?: number; color?: string}> = ({size = 24, color = 'currentColor'}) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke={color} strokeWidth={3.2} strokeLinecap="round" strokeLinejoin="round">
    <path d="M5 12.5l4.5 4.5L19 7.5" />
  </svg>
);

export const Tick: React.FC<{p: number; size?: number}> = ({p, size = 34}) => (
  <div
    style={{
      width: size,
      height: size,
      borderRadius: size / 2,
      background: '#1fb56a',
      display: 'grid',
      placeItems: 'center',
      color: '#fff',
      opacity: Math.min(1, p * 1.5),
      transform: `scale(${interpolate(p, [0, 1], [0.3, 1])})`,
      boxShadow: '0 6px 14px rgba(31,181,106,.35)',
    }}
  >
    <CheckIcon size={size * 0.62} />
  </div>
);

export const Chip: React.FC<{children: React.ReactNode; tone?: 'green' | 'red' | 'grey' | 'blue'; style?: React.CSSProperties}> = ({children, tone = 'grey', style}) => {
  const t = {
    green: {bg: 'rgba(31,181,106,.12)', fg: '#0f8a4c'},
    red: {bg: 'rgba(229,72,77,.1)', fg: '#c8333a'},
    grey: {bg: 'rgba(17,20,24,.05)', fg: sub},
    blue: {bg: 'rgba(59,111,245,.1)', fg: '#2f5ed8'},
  }[tone];
  return (
    <div style={{display: 'inline-flex', alignItems: 'center', gap: 8, padding: '8px 18px', borderRadius: 999, background: t.bg, color: t.fg, fontWeight: 700, fontSize: 22, ...style}}>
      {children}
    </div>
  );
};

// The small FileCaddy tool header that sits on top of each tool card.
export const ToolHeader: React.FC<{tool: string; kind: Kind; icon?: React.ReactNode; right?: React.ReactNode}> = ({tool, kind, icon, right}) => (
  <div style={{display: 'flex', alignItems: 'center', gap: 16, padding: '22px 30px', borderBottom: `1.5px solid ${line}`}}>
    <div style={{display: 'flex', gap: 8, marginRight: 10}}>
      {['#ff5f57', '#febc2e', '#28c840'].map((c) => (
        <i key={c} style={{width: 14, height: 14, borderRadius: 7, background: c, display: 'block'}} />
      ))}
    </div>
    {icon ?? <FileTile kind={kind} size={40} />}
    <div style={{display: 'grid'}}>
      <span style={{fontSize: 17, color: sub, fontWeight: 600}}>FileCaddy</span>
      <b style={{fontSize: 26, letterSpacing: '-0.02em'}}>{tool}</b>
    </div>
    <div style={{flex: 1}} />
    {right}
  </div>
);
