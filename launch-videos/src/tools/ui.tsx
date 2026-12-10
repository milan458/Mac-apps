import React from 'react';
import {AbsoluteFill, interpolate, OffthreadVideo, spring, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {brand} from '../brand';

// Shared pieces for the "favourite file tools" film: a dark, playful stage that suits
// Milan's dark-mode recordings, white tool cards that pop on it, and one-line captions.

export const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;
export const ink = '#111418';
export const sub = '#5b6470';
export const line = 'rgba(17,20,24,.08)';
export const green = '#1fb56a';
export const gradGreen = 'linear-gradient(90deg,#43d483 0%,#2ad1c0 55%,#6aa8ff 100%)';
export const gradPink = 'linear-gradient(90deg,#ff7ac6 0%,#ffb35c 100%)';

export const useSp = (at: number, damping = 14, mass = 0.7) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: frame - at, fps, config: {damping, mass}});
};

export const ease = (t: number) => 1 - Math.pow(1 - Math.min(1, Math.max(0, t)), 3);
export const lerp = (frame: number, a: number, b: number) => ease((frame - a) / Math.max(1, b - a));

export const Stage: React.FC<{children?: React.ReactNode}> = ({children}) => {
  const frame = useCurrentFrame();
  const t = frame / 30;
  const blob = (x: string, y: string, w: string, c: string, dx: number, dy: number) => (
    <div
      style={{
        position: 'absolute',
        left: x,
        top: y,
        width: w,
        aspectRatio: '1',
        borderRadius: '50%',
        background: c,
        filter: 'blur(150px)',
        transform: `translate(${Math.sin(t * 0.35 + dx) * 60}px, ${Math.cos(t * 0.3 + dy) * 50}px)`,
      }}
    />
  );
  return (
    <AbsoluteFill style={{background: '#14101c', overflow: 'hidden', fontFamily: brand.font, color: '#fff'}}>
      {blob('-12%', '-30%', '55%', 'rgba(140,70,200,.45)', 0, 1)}
      {blob('60%', '-25%', '50%', 'rgba(40,180,120,.35)', 2, 0)}
      {blob('30%', '55%', '55%', 'rgba(70,110,255,.3)', 4, 3)}
      {children}
    </AbsoluteFill>
  );
};

// Fade in quickly and fade out over the last 8 frames, so cuts feel snappy but not jumpy.
export const Scene: React.FC<{dur: number; children: React.ReactNode}> = ({dur, children}) => {
  const frame = useCurrentFrame();
  const o = interpolate(frame, [0, 6, dur - 8, dur], [0, 1, 1, 0], clamp);
  return <AbsoluteFill style={{opacity: o}}>{children}</AbsoluteFill>;
};

// One caption line at the bottom: it fades in once and never re-flows.
export const Caption: React.FC<{text: string; at?: number; top?: number}> = ({text, at = 4, top = 960}) => {
  const frame = useCurrentFrame();
  const p = lerp(frame, at, at + 10);
  return (
    <div style={{position: 'absolute', top, left: 0, right: 0, display: 'flex', justifyContent: 'center', opacity: p, transform: `translateY(${(1 - p) * 14}px)`}}>
      <div style={{padding: '14px 30px', borderRadius: 999, background: 'rgba(0,0,0,.55)', border: '1.5px solid rgba(255,255,255,.14)', fontSize: 40, fontWeight: 700, letterSpacing: '-0.01em', whiteSpace: 'nowrap'}}>
        {text}
      </div>
    </div>
  );
};

// A screen recording in a soft macOS-style frame, with a slow push-in.
export const Recording: React.FC<{src: string; startFrom?: number; rate?: number; height?: number; zoom?: [number, number]; dur: number; origin?: string; aspect: number}> = ({
  src,
  startFrom = 0,
  rate = 1,
  height = 860,
  zoom = [1, 1.04],
  dur,
  origin = '50% 50%',
  aspect,
}) => {
  const frame = useCurrentFrame();
  const p = useSp(0, 18);
  const z = interpolate(frame, [0, dur], zoom, clamp);
  const w = height * aspect;
  return (
    <div style={{position: 'absolute', top: 50, left: (1920 - w) / 2, width: w, height, transform: `scale(${(0.94 + p * 0.06) * z})`, transformOrigin: origin}}>
      <div style={{width: '100%', height: '100%', borderRadius: 22, overflow: 'hidden', boxShadow: '0 50px 120px rgba(0,0,0,.55), 0 0 0 1.5px rgba(255,255,255,.12)'}}>
        <OffthreadVideo src={staticFile(src)} startFrom={startFrom} playbackRate={rate} muted style={{width: '100%', height: '100%', objectFit: 'cover'}} />
      </div>
    </div>
  );
};

export const Sticker: React.FC<{at: number; children: React.ReactNode; x: number; y: number; rot?: number; bg?: string; size?: number}> = ({at, children, x, y, rot = -6, bg = '#ff4d6d', size = 54}) => {
  const p = useSp(at, 9, 0.6);
  const frame = useCurrentFrame();
  if (frame < at) return null;
  return (
    <div
      style={{
        position: 'absolute',
        left: x,
        top: y,
        transform: `translate(-50%,-50%) rotate(${rot}deg) scale(${interpolate(p, [0, 1], [2.2, 1])})`,
        opacity: Math.min(1, p * 2),
        background: bg,
        color: '#fff',
        fontWeight: 900,
        fontSize: size,
        padding: `${size * 0.22}px ${size * 0.5}px`,
        borderRadius: size * 0.35,
        boxShadow: '0 20px 50px rgba(0,0,0,.4)',
        letterSpacing: '-0.02em',
        whiteSpace: 'nowrap',
      }}
    >
      {children}
    </div>
  );
};

export const kinds = {
  pdf: {label: 'PDF', bg: 'linear-gradient(180deg,#a184f8,#6d44e4)'},
  doc: {label: 'DOCX', bg: 'linear-gradient(180deg,#6aa8ff,#2d6fe0)'},
  heic: {label: 'HEIC', bg: 'linear-gradient(180deg,#9aa6b4,#66717f)'},
  jpg: {label: 'JPG', bg: 'linear-gradient(180deg,#62c3f5,#2d7fe0)'},
  mp4: {label: 'MP4', bg: 'linear-gradient(180deg,#f58a6b,#e0502f)'},
  gif: {label: 'GIF', bg: 'linear-gradient(180deg,#ff7ac6,#e0458f)'},
  mp3: {label: 'MP3', bg: 'linear-gradient(180deg,#f7c24a,#ec9a1c)'},
  png: {label: 'PNG', bg: 'linear-gradient(180deg,#62c3f5,#2d7fe0)'},
} as const;
export type Kind = keyof typeof kinds;

export const FileTile: React.FC<{kind: Kind; size?: number; style?: React.CSSProperties}> = ({kind, size = 56, style}) => (
  <div
    style={{
      width: size,
      height: size * 1.22,
      borderRadius: size * 0.18,
      background: kinds[kind].bg,
      color: '#fff',
      display: 'grid',
      placeItems: 'center',
      fontSize: size * (kinds[kind].label.length > 3 ? 0.22 : 0.27),
      fontWeight: 800,
      flexShrink: 0,
      boxShadow: 'inset 0 1px 0 rgba(255,255,255,.35), 0 10px 24px rgba(0,0,0,.18)',
      ...style,
    }}
  >
    {kinds[kind].label}
  </div>
);

// The white FileCaddy tool window that every montage beat happens inside.
export const ToolCard: React.FC<{tool: string; cat: string; tint: [string, string]; children: React.ReactNode; dur: number}> = ({tool, cat, tint, children, dur}) => {
  const frame = useCurrentFrame();
  const p = useSp(0, 13);
  const out = interpolate(frame, [dur - 8, dur], [0, 1], clamp);
  return (
    <div
      style={{
        position: 'absolute',
        left: 360,
        top: 120,
        width: 1200,
        height: 720,
        background: '#fff',
        color: ink,
        borderRadius: 30,
        overflow: 'hidden',
        boxShadow: '0 60px 140px rgba(0,0,0,.5)',
        transform: `translateY(${(1 - p) * 90 - out * 40}px) rotate(${(1 - p) * 3}deg) scale(${0.9 + p * 0.1})`,
        opacity: Math.min(1, p * 1.4),
      }}
    >
      <div style={{display: 'flex', alignItems: 'center', gap: 16, padding: '20px 28px', borderBottom: `1.5px solid ${line}`}}>
        <div style={{display: 'flex', gap: 8, marginRight: 8}}>
          {['#ff5f57', '#febc2e', '#28c840'].map((c) => (
            <i key={c} style={{width: 14, height: 14, borderRadius: 7, background: c, display: 'block'}} />
          ))}
        </div>
        <div style={{width: 40, height: 40, borderRadius: 11, background: `linear-gradient(180deg,${tint[0]},${tint[1]})`}} />
        <div style={{display: 'grid'}}>
          <span style={{fontSize: 16, color: sub, fontWeight: 600}}>FileCaddy · {cat}</span>
          <b style={{fontSize: 26, letterSpacing: '-0.02em'}}>{tool}</b>
        </div>
        <div style={{flex: 1}} />
        <div style={{fontSize: 18, fontWeight: 700, color: '#0f8a4c', background: 'rgba(31,181,106,.12)', padding: '8px 16px', borderRadius: 999}}>On this Mac</div>
      </div>
      <div style={{position: 'relative', height: 640}}>{children}</div>
    </div>
  );
};

export const Bar: React.FC<{p: number; color?: string; w?: number}> = ({p, color = green, w = 520}) => (
  <div style={{width: w, height: 14, borderRadius: 7, background: 'rgba(17,20,24,.07)', overflow: 'hidden'}}>
    <div style={{width: `${Math.max(0, Math.min(1, p)) * 100}%`, height: '100%', background: color, borderRadius: 7}} />
  </div>
);

export const Done: React.FC<{p: number; text: string}> = ({p, text}) => (
  <div style={{display: 'flex', alignItems: 'center', gap: 12, opacity: p, transform: `scale(${0.7 + p * 0.3})`}}>
    <div style={{width: 40, height: 40, borderRadius: 20, background: green, display: 'grid', placeItems: 'center'}}>
      <svg width={24} height={24} viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth={3.2} strokeLinecap="round" strokeLinejoin="round">
        <path d="M5 12.5l4.5 4.5L19 7.5" />
      </svg>
    </div>
    <b style={{fontSize: 30, color: ink, fontVariantNumeric: 'tabular-nums'}}>{text}</b>
  </div>
);
