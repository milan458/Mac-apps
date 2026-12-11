import React from 'react';
import {AbsoluteFill, Img, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {brand} from '../brand';

// The Caddy film's look: a warm off-white stage with one soft green glow, clear glass cards tilted in 3D,
// chat bubbles that type in word by word, and a golf leaderboard sign under the app icon (the mascot).

export const ink = '#15191c';
export const sub = '#6b7176';
export const green = '#1f9d57';
export const greenLight = '#43d483';
export const greenDeep = '#0e7a3a';
export const paper = '#f3f1ec';
export const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;
export const font: React.CSSProperties = {fontFamily: brand.font, color: ink};

export const ease = (t: number) => 1 - Math.pow(1 - Math.min(1, Math.max(0, t)), 3);
export const easeInOut = (t: number) => {
  const x = Math.min(1, Math.max(0, t));
  return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2;
};
export const lerp = (frame: number, a: number, b: number) => ease((frame - a) / Math.max(1, b - a));

export const useSp = (at: number, damping = 16, mass = 0.7) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: frame - at, fps, config: {damping, mass}});
};

// Off-white stage with a soft green glow that breathes. `glow` scales its strength.
export const Stage: React.FC<{children?: React.ReactNode; glow?: number; gx?: number; gy?: number}> = ({children, glow = 1, gx = 50, gy = 52}) => {
  const frame = useCurrentFrame();
  const breathe = 1 + Math.sin(frame / 40) * 0.04;
  return (
    <AbsoluteFill style={{background: paper, overflow: 'hidden', ...font}}>
      <div
        style={{
          position: 'absolute',
          left: `${gx}%`,
          top: `${gy}%`,
          width: 1100 * breathe,
          height: 760 * breathe,
          transform: 'translate(-50%,-50%)',
          borderRadius: '50%',
          background: `radial-gradient(closest-side, rgba(67,212,131,${0.42 * glow}), rgba(67,212,131,${0.14 * glow}) 55%, rgba(67,212,131,0) 100%)`,
          filter: 'blur(30px)',
        }}
      />
      <AbsoluteFill style={{background: 'radial-gradient(ellipse at 50% 50%, transparent 55%, rgba(120,110,95,.10) 100%)'}} />
      {children}
    </AbsoluteFill>
  );
};

// Every beat enters by coming into focus and leaves by pushing past the camera, like one long camera move.
export const Beat: React.FC<{dur: number; children: React.ReactNode; inF?: number; outF?: number; out?: 'push' | 'fade' | 'none'}> = ({
  dur,
  children,
  inF = 10,
  outF = 9,
  out = 'push',
}) => {
  const frame = useCurrentFrame();
  const pin = ease(frame / inF);
  const pout = out === 'none' ? 0 : easeInOut((frame - (dur - outF)) / outF);
  const scale = interpolate(pin, [0, 1], [0.94, 1]) * (out === 'push' ? interpolate(pout, [0, 1], [1, 1.35]) : 1);
  const blur = (1 - pin) * 14 + pout * 18;
  const opacity = Math.min(pin * 1.4, 1 - pout);
  return <AbsoluteFill style={{transform: `scale(${scale})`, filter: blur > 0.3 ? `blur(${blur}px)` : undefined, opacity}}>{children}</AbsoluteFill>;
};

export const glass: React.CSSProperties = {
  background: 'rgba(255,255,255,.78)',
  border: '1.5px solid rgba(255,255,255,.95)',
  borderRadius: 30,
  boxShadow: '0 30px 70px rgba(40,50,45,.13), 0 2px 6px rgba(40,50,45,.06), inset 0 1px 0 #fff',
  backdropFilter: 'blur(18px)',
};

// Words wrapped in **double stars** turn green.
export const Rich: React.FC<{text: string; color?: string}> = ({text, color = green}) => (
  <>
    {text.split('**').map((s, i) => (
      <span key={i} style={i % 2 ? {color, fontWeight: 700} : undefined}>
        {s}
      </span>
    ))}
  </>
);

// Split "text with **green** words." into words; punctuation glued to a green word stays in the same word.
type Seg = {t: string; g: boolean};
export const toWords = (text: string): Seg[][] => {
  const words: Seg[][] = [];
  let glue = false;
  text.split('**').forEach((c, i) => {
    const g = i % 2 === 1;
    const parts = c.split(' ');
    parts.forEach((w, j) => {
      if (w === '') {
        glue = false;
        return;
      }
      if (j === 0 && glue && words.length) words[words.length - 1].push({t: w, g});
      else words.push([{t: w, g}]);
      glue = true;
    });
    if (c.endsWith(' ')) glue = false;
  });
  return words;
};

// Headline at the top: words fade up one after another, then stay put (no jumping).
export const Title: React.FC<{text: string; at?: number; top?: number; size?: number}> = ({text, at = 0, top = 110, size = 56}) => {
  const frame = useCurrentFrame();
  const words = toWords(text);
  return (
    <div style={{position: 'absolute', top, left: 0, right: 0, textAlign: 'center', fontSize: size, fontWeight: 700, letterSpacing: -1.4}}>
      {words.map((x, i) => {
        const p = ease((frame - at - i * 3) / 10);
        return (
          <span
            key={i}
            style={{
              display: 'inline-block',
              marginRight: size * 0.26,
              opacity: p,
              transform: `translateY(${(1 - p) * 14}px)`,
              filter: p < 1 ? `blur(${(1 - p) * 8}px)` : undefined,
            }}
          >
            {x.map((sg, k) => (
              <span key={k} style={{color: sg.g ? green : ink}}>
                {sg.t}
              </span>
            ))}
          </span>
        );
      })}
    </div>
  );
};

export const AppIcon: React.FC<{size: number; style?: React.CSSProperties}> = ({size, style}) => (
  <Img src={staticFile('brand/icon.svg')} style={{width: size, height: size, filter: 'drop-shadow(0 22px 34px rgba(14,80,40,.28))', ...style}} />
);

// Dot-matrix leaderboard sign. `texts` is a schedule: each entry shows from its frame on.
// Text longer than the panel scrolls once.
export const Leaderboard: React.FC<{texts: {at: number; text: string}[]; width?: number}> = ({texts, width = 300}) => {
  const frame = useCurrentFrame();
  let cur = texts[0];
  for (const t of texts) if (frame >= t.at) cur = t;
  const local = frame - cur.at;
  const h = width * 0.27;
  const size = h * 0.56;
  const charW = size * 0.62;
  const textW = cur.text.length * charW;
  const room = width - 36;
  const shift = textW > room ? interpolate(local, [8, 8 + cur.text.length * 2.2], [0, -(textW - room)], clamp) : 0;
  const flick = local < 4 ? (local % 2 === 0 ? 0.35 : 1) : 1;
  return (
    <div
      style={{
        width,
        height: h,
        borderRadius: h * 0.22,
        background: 'linear-gradient(180deg,#123a26,#0a2416)',
        border: '3px solid #d9d4c7',
        boxShadow: '0 16px 30px rgba(14,60,35,.25), inset 0 2px 10px rgba(0,0,0,.5)',
        position: 'relative',
        overflow: 'hidden',
      }}
    >
      <div
        style={{
          position: 'absolute',
          top: 0,
          bottom: 0,
          left: textW > room ? 18 + shift : (width - textW) / 2,
          display: 'flex',
          alignItems: 'center',
          fontFamily: '"SF Mono", Menlo, "DejaVu Sans Mono", monospace',
          fontWeight: 800,
          fontSize: size,
          letterSpacing: size * 0.02,
          color: '#ffe08a',
          textShadow: '0 0 6px rgba(255,210,90,1), 0 0 18px rgba(255,180,50,.8), 0 0 34px rgba(255,160,40,.5)',
          whiteSpace: 'nowrap',
          opacity: flick,
        }}
      >
        {cur.text}
      </div>
      {/* the dot grid that makes it read as LEDs */}
      <div
        style={{
          position: 'absolute',
          inset: 0,
          background: 'radial-gradient(circle, transparent 1.6px, rgba(8,30,18,.9) 2.1px)',
          backgroundSize: '6px 6px',
          opacity: 0.55,
        }}
      />
    </div>
  );
};

// The mascot: the app icon (a golf buggy) floating with the leaderboard sign under it.
export const Caddy: React.FC<{texts: {at: number; text: string}[]; size?: number; style?: React.CSSProperties}> = ({texts, size = 230, style}) => {
  const frame = useCurrentFrame();
  const bob = Math.sin(frame / 18) * 6;
  const tilt = Math.sin(frame / 30) * 6;
  return (
    <div style={{display: 'flex', flexDirection: 'column', alignItems: 'center', gap: size * 0.06, ...style}}>
      <div style={{transform: `translateY(${bob}px) perspective(900px) rotateY(${tilt}deg)`}}>
        <AppIcon size={size} />
      </div>
      <Leaderboard texts={texts} width={size * 1.3} />
    </div>
  );
};

// One-line counter with fixed-width digits so nothing jumps.
export const Count: React.FC<{from: number; to: number; at: number; dur: number; decimals?: number; prefix?: string; suffix?: string; style?: React.CSSProperties}> = ({
  from,
  to,
  at,
  dur,
  decimals = 0,
  prefix = '',
  suffix = '',
  style,
}) => {
  const frame = useCurrentFrame();
  const v = interpolate(ease((frame - at) / dur), [0, 1], [from, to]);
  const s = v.toLocaleString('en-US', {minimumFractionDigits: decimals, maximumFractionDigits: decimals});
  return (
    <span style={{fontVariantNumeric: 'tabular-nums', whiteSpace: 'nowrap', ...style}}>
      {prefix}
      {s}
      {suffix}
    </span>
  );
};

// ---------- chat ----------

export type Line = {who: 'caddy' | 'maya'; text: string; at: number};

const Avatar: React.FC<{who: 'caddy' | 'maya'}> = ({who}) =>
  who === 'caddy' ? (
    <Img src={staticFile('brand/icon.svg')} style={{width: 46, height: 46, flexShrink: 0}} />
  ) : (
    <div style={{width: 46, height: 46, borderRadius: 23, background: 'linear-gradient(180deg,#ffb98a,#f0784a)', color: '#fff', display: 'grid', placeItems: 'center', fontWeight: 800, fontSize: 21, flexShrink: 0}}>
      M
    </div>
  );

// A chat bubble that pops in, then types its words in one at a time (the bubble is sized for the full
// text from the start, so nothing reflows).
export const Bubble: React.FC<{line: Line; size?: number; label?: boolean}> = ({line, size = 34, label = true}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const p = spring({frame: frame - line.at, fps, config: {damping: 15, mass: 0.6}});
  const words = toWords(line.text);
  const shown = Math.floor((frame - line.at - 4) / 2.2);
  const me = line.who === 'maya';
  if (frame < line.at) return null;
  return (
    <div style={{display: 'flex', flexDirection: me ? 'row-reverse' : 'row', alignItems: 'flex-end', gap: 14, opacity: Math.min(1, p * 1.5), transform: `translateY(${(1 - p) * 26}px) scale(${0.9 + p * 0.1})`, transformOrigin: me ? 'right bottom' : 'left bottom'}}>
      <Avatar who={line.who} />
      <div style={{display: 'flex', flexDirection: 'column', alignItems: me ? 'flex-end' : 'flex-start', gap: 6}}>
        {label && <div style={{fontSize: 19, color: sub, fontWeight: 600, padding: '0 10px'}}>{me ? 'Maya' : 'Caddy'}</div>}
        <div
          style={
            me
              ? {background: 'linear-gradient(180deg,#2bb468,#1a8f4d)', color: '#fff', borderRadius: 999, padding: `${size * 0.42}px ${size * 0.8}px`, fontSize: size, fontWeight: 700, boxShadow: '0 16px 34px rgba(31,157,87,.35)'}
              : {...glass, borderRadius: size * 0.9, padding: `${size * 0.45}px ${size * 0.8}px`, fontSize: size, fontWeight: 500, maxWidth: 1100}
          }
        >
          {words.map((x, i) => (
            <span key={i} style={{opacity: i <= shown ? 1 : 0}}>
              {x.map((sg, k) => (
                <span key={k} style={sg.g ? {color: me ? '#fff' : green, fontWeight: 700} : undefined}>
                  {sg.t}
                </span>
              ))}{' '}
            </span>
          ))}
        </div>
      </div>
    </div>
  );
};

// A column of bubbles; older ones drift up and fade as new ones arrive.
export const Chat: React.FC<{lines: Line[]; top?: number; width?: number; size?: number; keep?: number}> = ({lines, top = 300, width = 1300, size = 34, keep = 4}) => {
  const frame = useCurrentFrame();
  const arrived = lines.filter((l) => frame >= l.at).length;
  return (
    <div style={{position: 'absolute', top, left: (1920 - width) / 2, width, display: 'flex', flexDirection: 'column', gap: 26}}>
      {lines.map((l, i) => {
        const age = arrived - 1 - i;
        const fade = age >= keep ? 0 : age >= keep - 1 ? 0.35 : 1;
        return (
          <div key={i} style={{opacity: fade}}>
            <Bubble line={l} size={size} />
          </div>
        );
      })}
    </div>
  );
};

// ---------- file pieces ----------

export const kinds = {
  mov: {label: 'MOV', c: ['#f58a6b', '#e0502f']},
  mp4: {label: 'MP4', c: ['#f58a6b', '#e0502f']},
  heic: {label: 'HEIC', c: ['#62c3f5', '#2d7fe0']},
  jpg: {label: 'JPG', c: ['#62c3f5', '#2d7fe0']},
  png: {label: 'PNG', c: ['#62c3f5', '#2d7fe0']},
  pdf: {label: 'PDF', c: ['#a184f8', '#6d44e4']},
  zip: {label: 'ZIP', c: ['#4fd1b4', '#16a085']},
  docx: {label: 'DOCX', c: ['#6aa8ff', '#3366d6']},
  m4a: {label: 'M4A', c: ['#f7c24a', '#ec9a1c']},
  gif: {label: 'GIF', c: ['#ff8ac0', '#e2508f']},
} as const;
export type Kind = keyof typeof kinds;

// An illustrated document icon: folded corner, coloured label band and a little picture for its kind.
export const DocIcon: React.FC<{kind: Kind; size?: number; style?: React.CSSProperties}> = ({kind, size = 80, style}) => {
  const k = kinds[kind];
  const id = `g-${kind}`;
  const pic: Record<string, React.ReactNode> = {
    video: <path d="M27 30v16l13-8z" fill={k.c[1]} />,
    image: (
      <>
        <circle cx="24" cy="28" r="4" fill={k.c[0]} />
        <path d="M14 46l10-11 7 7 5-5 10 9z" fill={k.c[1]} />
      </>
    ),
    doc: (
      <g stroke={k.c[1]} strokeWidth="2.6" strokeLinecap="round">
        <path d="M16 26h28M16 33h28M16 40h20" />
      </g>
    ),
    zip: <path d="M30 18v4M30 25v4M30 32v4" stroke={k.c[1]} strokeWidth="4" strokeLinecap="round" />,
    audio: <path d="M18 36v-6M24 40v-14M30 44v-22M36 40v-14M42 36v-6" stroke={k.c[1]} strokeWidth="3" strokeLinecap="round" />,
  };
  const which = kind === 'mov' || kind === 'mp4' || kind === 'gif' ? 'video' : kind === 'heic' || kind === 'jpg' || kind === 'png' ? 'image' : kind === 'zip' ? 'zip' : kind === 'm4a' ? 'audio' : 'doc';
  return (
    <svg width={size} height={size * 1.22} viewBox="0 0 60 73" style={{filter: 'drop-shadow(0 8px 14px rgba(30,40,35,.18))', flexShrink: 0, ...style}}>
      <defs>
        <linearGradient id={id} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor={k.c[0]} />
          <stop offset="1" stopColor={k.c[1]} />
        </linearGradient>
      </defs>
      <path d="M6 3h34l15 15v49a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3V6a3 3 0 0 1 3-3z" fill="#fff" stroke="#e3e1dc" strokeWidth="1.2" />
      <path d="M40 3v12a3 3 0 0 0 3 3h12z" fill="#ecebe7" />
      {pic[which]}
      <rect x="3" y="52" width="52" height="15" rx="0" fill={`url(#${id})`} />
      <text x="29" y="63.5" textAnchor="middle" fontSize={kinds[kind].label.length > 3 ? 9 : 10.5} fontWeight="800" fill="#fff" fontFamily="Inter, sans-serif">
        {k.label}
      </text>
    </svg>
  );
};

export const FolderIcon: React.FC<{size?: number; tint?: [string, string]; style?: React.CSSProperties}> = ({size = 90, tint = ['#7cc4ff', '#3b8ff0'], style}) => (
  <svg width={size} height={size * 0.8} viewBox="0 0 100 80" style={{filter: 'drop-shadow(0 10px 16px rgba(30,60,110,.22))', flexShrink: 0, ...style}}>
    <defs>
      <linearGradient id={`f${tint[0]}`} x1="0" y1="0" x2="0" y2="1">
        <stop offset="0" stopColor={tint[0]} />
        <stop offset="1" stopColor={tint[1]} />
      </linearGradient>
    </defs>
    <path d="M6 10a6 6 0 0 1 6-6h24l8 8h44a6 6 0 0 1 6 6v6H6z" fill={tint[1]} />
    <rect x="4" y="18" width="92" height="58" rx="7" fill={`url(#f${tint[0]})`} />
    <rect x="4" y="18" width="92" height="3" fill="rgba(255,255,255,.45)" />
  </svg>
);

export const Pill: React.FC<{children: React.ReactNode; dot?: string; style?: React.CSSProperties}> = ({children, dot = green, style}) => (
  <div style={{...glass, display: 'inline-flex', alignItems: 'center', gap: 12, borderRadius: 999, padding: '12px 24px', fontSize: 24, fontWeight: 650, ...style}}>
    <span style={{width: 12, height: 12, borderRadius: 6, background: dot, boxShadow: `0 0 0 4px ${dot}33`}} />
    {children}
  </div>
);

// Small label between two cards ("Same 4K look").
export const Tag: React.FC<{children: React.ReactNode; style?: React.CSSProperties}> = ({children, style}) => (
  <div style={{...glass, borderRadius: 999, padding: '10px 22px', fontSize: 22, fontWeight: 650, whiteSpace: 'nowrap', ...style}}>{children}</div>
);

export const Check: React.FC<{size?: number; p?: number}> = ({size = 34, p = 1}) => (
  <div style={{width: size, height: size, borderRadius: size / 2, background: green, display: 'grid', placeItems: 'center', transform: `scale(${0.4 + 0.6 * p})`, opacity: p, boxShadow: '0 6px 14px rgba(31,157,87,.35)', flexShrink: 0}}>
    <svg width={size * 0.6} height={size * 0.6} viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth={3.4} strokeLinecap="round" strokeLinejoin="round">
      <path d="M5 12.5l4.5 4.5L19 7.5" />
    </svg>
  </div>
);

// Cursor arrow.
export const Cursor: React.FC<{x: number; y: number; press?: number}> = ({x, y, press = 0}) => (
  <svg width="44" height="54" viewBox="0 0 22 27" style={{position: 'absolute', left: x, top: y, transform: `scale(${1 - press * 0.12})`, filter: 'drop-shadow(0 4px 6px rgba(0,0,0,.3))'}}>
    <path d="M2 2l17 15h-9l-5 8z" fill="#111" stroke="#fff" strokeWidth="1.6" strokeLinejoin="round" />
  </svg>
);
