import React from 'react';
import {AbsoluteFill, Easing, Img, interpolate, OffthreadVideo, spring, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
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

// A macOS desktop on a MacBook. The lid opens and the camera pushes in at the start,
// and pulls back out for the end card (from `outroAt`). Scene content keeps its
// 1920x1080 coordinates: it is drawn on the laptop's screen.
const SCREEN_W = 1920;
const SCREEN_H = 1080;
const ZOOM_IN = 0.9; // the screen nearly fills the frame, the bezel stays visible

export const Wallpaper: React.FC<{t: number}> = ({t}) => (
  <AbsoluteFill style={{background: 'linear-gradient(160deg,#0a1f3d 0%,#0d2f4f 40%,#123a4a 70%,#1b2a3a 100%)'}}>
    <svg width={SCREEN_W} height={SCREEN_H} viewBox="0 0 1920 1080" style={{position: 'absolute', inset: 0}}>
      <defs>
        <linearGradient id="wpA" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#ffb347" />
          <stop offset=".5" stopColor="#ff7a45" />
          <stop offset="1" stopColor="#e8475f" />
        </linearGradient>
        <linearGradient id="wpB" x1="0" y1="1" x2="1" y2="0">
          <stop offset="0" stopColor="#1fc8b0" />
          <stop offset="1" stopColor="#3a8dff" />
        </linearGradient>
        <linearGradient id="wpC" x1="0" y1="0" x2="1" y2="0">
          <stop offset="0" stopColor="#ffd27a" />
          <stop offset="1" stopColor="#ff9b5e" />
        </linearGradient>
        <filter id="wpBlur"><feGaussianBlur stdDeviation="28" /></filter>
        <filter id="wpSoft"><feGaussianBlur stdDeviation="6" /></filter>
      </defs>
      <g filter="url(#wpBlur)" opacity=".9" transform={`translate(${Math.sin(t * 0.2) * 20} ${Math.cos(t * 0.17) * 14})`}>
        <path d="M-100 760 C 300 560, 640 980, 1040 720 S 1700 420, 2050 640 L 2050 1200 L -100 1200 Z" fill="url(#wpB)" opacity=".75" />
        <path d="M-100 860 C 380 700, 760 1060, 1180 860 S 1760 620, 2050 800 L 2050 1200 L -100 1200 Z" fill="url(#wpA)" />
      </g>
      <g filter="url(#wpSoft)" transform={`translate(${Math.cos(t * 0.15) * 16} 0)`}>
        <path d="M-100 960 C 420 820, 820 1110, 1260 960 S 1800 800, 2050 920 L 2050 1200 L -100 1200 Z" fill="url(#wpC)" opacity=".9" />
      </g>
      <circle cx="1500" cy="260" r="260" fill="#ff8a4c" opacity=".16" filter="url(#wpBlur)" />
    </svg>
  </AbsoluteFill>
);

export const MenuBar: React.FC = () => (
  <div style={{position: 'absolute', top: 0, left: 0, right: 0, height: 34, background: 'rgba(10,20,35,.35)', backdropFilter: 'blur(20px)', display: 'flex', alignItems: 'center', gap: 26, padding: '0 20px', fontSize: 17, fontWeight: 600, color: 'rgba(255,255,255,.92)'}}>
    <svg width={18} height={20} viewBox="0 0 18 20"><circle cx="9" cy="11" r="7.5" fill="rgba(255,255,255,.92)" /><ellipse cx="11" cy="3" rx="2.4" ry="3.2" transform="rotate(30 11 3)" fill="rgba(255,255,255,.92)" /></svg>
    <b style={{fontWeight: 800}}>FileCaddy</b>
    <span>File</span>
    <span>Edit</span>
    <span>View</span>
    <span>Window</span>
    <span>Help</span>
    <div style={{flex: 1}} />
    <svg width={22} height={16} viewBox="0 0 22 16" fill="none" stroke="rgba(255,255,255,.92)" strokeWidth={2} strokeLinecap="round"><path d="M2 6a13 13 0 0118 0M5 9.5a8.5 8.5 0 0112 0M8 13a4 4 0 016 0" /></svg>
    <div style={{width: 30, height: 14, borderRadius: 4, border: '1.6px solid rgba(255,255,255,.8)', padding: 1.5}}><div style={{width: '78%', height: '100%', background: 'rgba(255,255,255,.9)', borderRadius: 2}} /></div>
    <span style={{fontVariantNumeric: 'tabular-nums'}}>Thu 10 Dec&nbsp;&nbsp;9:41</span>
  </div>
);

const Dock: React.FC<{show: number}> = ({show}) => {
  const icons: string[][] = [
    ['#4aa3ff', '#1f6fe0'],
    ['#ffffff', '#e8e8ee'],
    ['#ff6b5e', '#e8364c'],
    ['#55d06b', '#22a843'],
    ['#ffcf4a', '#f59e0b'],
    ['#8b95a5', '#5b6470'],
  ];
  return (
    <div style={{position: 'absolute', bottom: 12, left: 0, right: 0, display: 'flex', justifyContent: 'center', transform: `translateY(${(1 - show) * 130}px)`}}>
      <div style={{display: 'flex', gap: 14, padding: 12, borderRadius: 28, background: 'rgba(255,255,255,.18)', border: '1px solid rgba(255,255,255,.25)', backdropFilter: 'blur(24px)'}}>
        {icons.map(([a, b], i) => (
          <div key={i} style={{width: 72, height: 72, borderRadius: 17, background: `linear-gradient(180deg,${a},${b})`, boxShadow: '0 4px 10px rgba(0,0,0,.25)'}} />
        ))}
        <div style={{width: 1.5, background: 'rgba(255,255,255,.35)', margin: '6px 4px'}} />
        <div style={{position: 'relative'}}>
          <Img src={staticFile('brand/icon.svg')} style={{width: 72, height: 72, borderRadius: 17}} />
          <i style={{position: 'absolute', bottom: -9, left: 33, width: 6, height: 6, borderRadius: 3, background: 'rgba(255,255,255,.85)', display: 'block'}} />
        </div>
      </div>
    </div>
  );
};

export const Stage: React.FC<{children?: React.ReactNode; outroAt?: number}> = ({children, outroAt = Infinity}) => {
  const frame = useCurrentFrame();
  const t = frame / 30;
  // Lid opens (0-28), screen wakes (10-30), camera pushes in (26-58); pulls back for the outro.
  const lid = interpolate(frame, [0, 28], [84, 0], {...clamp, easing: Easing.out(Easing.cubic)});
  const wake = interpolate(frame, [10, 30], [0, 1], clamp);
  const pushIn = interpolate(frame, [26, 58], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const pullOut = interpolate(frame, [outroAt + 10, outroAt + 40], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const zoomed = pushIn * (1 - pullOut);
  const scale = 0.56 + (ZOOM_IN - 0.56) * zoomed;
  const lift = (1 - zoomed) * 70; // the laptop sits a little low when we see all of it
  const dock = Math.max(1 - interpolate(frame, [40, 62], [0, 1], clamp), pullOut);
  return (
    <AbsoluteFill style={{overflow: 'hidden', fontFamily: brand.font, color: '#fff', background: 'radial-gradient(120% 90% at 50% 30%,#f3ede4 0%,#e2d8ca 55%,#cbbfae 100%)'}}>
      {/* desk */}
      <div style={{position: 'absolute', left: 0, right: 0, top: '68%', bottom: 0, background: 'linear-gradient(180deg,#b89b7a 0%,#9c7f60 100%)', opacity: 1 - zoomed * 0.4}} />
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', transform: `translateY(${lift}px) scale(${scale})`}}>
        <div style={{position: 'relative', width: SCREEN_W + 72, perspective: 4000}}>
          {/* lid */}
          <div style={{transformOrigin: '50% 100%', transform: `rotateX(${lid}deg)`, background: '#0c0c0e', borderRadius: '44px 44px 10px 10px', padding: '40px 36px 46px', boxShadow: '0 0 0 3px #3a3b40, 0 40px 90px rgba(0,0,0,.35)'}}>
            <div style={{position: 'absolute', top: 15, left: '50%', width: 12, height: 12, marginLeft: -6, borderRadius: 6, background: '#1c2230'}} />
            <div style={{position: 'relative', width: SCREEN_W, height: SCREEN_H, borderRadius: 14, overflow: 'hidden', background: '#000'}}>
              <AbsoluteFill style={{opacity: wake}}>
                <Wallpaper t={t} />
                <AbsoluteFill>{children}</AbsoluteFill>
                <MenuBar />
                <Dock show={dock} />
              </AbsoluteFill>
            </div>
          </div>
          {/* base */}
          <div style={{position: 'relative', margin: '0 -150px', height: 46, background: 'linear-gradient(180deg,#d9dade 0%,#b9bbc1 60%,#8f9197 100%)', borderRadius: '6px 6px 40px 40px', boxShadow: '0 30px 60px rgba(0,0,0,.35)'}}>
            <div style={{position: 'absolute', top: 0, left: '50%', width: 340, marginLeft: -170, height: 16, background: 'linear-gradient(180deg,#a7a9ae,#c6c8cd)', borderRadius: '0 0 18px 18px'}} />
          </div>
        </div>
      </AbsoluteFill>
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
