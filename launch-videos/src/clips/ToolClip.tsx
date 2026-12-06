import React from 'react';
import {AbsoluteFill, Audio, interpolate, Sequence, staticFile, useCurrentFrame} from 'remotion';
import {brand} from '../brand';
import {AppIcon, Backdrop} from '../components';
import {Check, glassCard, pop, useSpringAt} from '../film/ui';

// A 12-second square clip for one job: the limit that blocks you, the file shrinking in FileCaddy, the end card.
// Made for X / LinkedIn / Instagram feeds. Music only, so it plays fine muted (all words are on screen).

export type ClipProps = {
  limitApp: string; // "Gmail"
  limitText: string; // "Attachments can be 25 MB max."
  file: {name: string; kind: 'video' | 'pdf' | 'image'};
  from: number;
  to: number;
  unit: 'MB' | 'KB';
  toUnit?: 'MB' | 'KB';
  tool: string; // "Compress Video"
  fits: string; // "Fits Gmail"
  note: string; // "4 seconds · nothing uploaded"
};

export const CLIP_FRAMES = 360;
const TOOL_COUNT = 101;
const font: React.CSSProperties = {fontFamily: brand.font, color: '#fff'};
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

const kindStyle = {
  video: {label: 'MOV', bg: 'linear-gradient(180deg,#f2876a,#d9482b)'},
  pdf: {label: 'PDF', bg: 'linear-gradient(180deg,#9a7cf6,#6a3fe0)'},
  image: {label: 'HEIC', bg: 'linear-gradient(180deg,#5cc8f0,#2a7fd4)'},
};

const fmt = (v: number) => (v >= 100 ? v.toFixed(0) : v.toFixed(1));

const FileIcon: React.FC<{kind: ClipProps['file']['kind']; size?: number}> = ({kind, size = 64}) => (
  <div style={{width: size, height: size, borderRadius: size * 0.24, background: kindStyle[kind].bg, display: 'grid', placeItems: 'center', fontSize: size * 0.3, fontWeight: 800}}>
    {kindStyle[kind].label}
  </div>
);

// 0-3.3 s: the app's own error, shaking, over black.
const Hook: React.FC<ClipProps> = (p) => {
  const frame = useCurrentFrame();
  const a = useSpringAt(4, 14);
  const toast = useSpringAt(22, 12);
  const mine = useSpringAt(52, 16);
  const shake = frame >= 22 && frame < 34 ? Math.sin((frame - 22) * 2.4) * (12 - (frame - 22)) * 2 : 0;
  const out = interpolate(frame, [88, 100], [1, 0], clamp);
  return (
    <AbsoluteFill style={{...font, background: '#050607', alignItems: 'center', justifyContent: 'center', opacity: out}}>
      <div style={{display: 'grid', gap: 40, width: 880, justifyItems: 'center'}}>
        <div style={{...pop(a), fontSize: 64, fontWeight: 800, letterSpacing: '-0.03em', textAlign: 'center'}}>
          {p.limitApp}: <span style={{color: '#ff7b7b'}}>{p.limitText}</span>
        </div>
        <div
          style={{
            ...glassCard,
            background: 'rgba(40,20,22,.92)',
            border: '1.5px solid rgba(255,90,90,.35)',
            display: 'flex',
            alignItems: 'center',
            gap: 24,
            padding: '26px 32px',
            width: 760,
            opacity: Math.min(1, toast * 1.5),
            transform: `translateY(${interpolate(toast, [0, 1], [-50, 0])}px) translateX(${shake}px)`,
          }}
        >
          <FileIcon kind={p.file.kind} />
          <div style={{display: 'grid', flex: 1}}>
            <b style={{fontSize: 34}}>{p.file.name}</b>
            <span style={{fontSize: 26, opacity: 0.65}}>
              {fmt(p.from)} {p.unit}
            </span>
          </div>
          <div style={{width: 52, height: 52, borderRadius: 26, background: '#e5484d', display: 'grid', placeItems: 'center', fontSize: 32, fontWeight: 900}}>!</div>
        </div>
        <div style={{...pop(mine), fontSize: 44, fontWeight: 700, opacity: Math.min(1, mine * 1.4) * 0.85}}>File too large.</div>
      </div>
    </AbsoluteFill>
  );
};

// 3.3-8.6 s: drop it on FileCaddy, the size counts down, "Fits X".
const Fix: React.FC<ClipProps> = (p) => {
  const frame = useCurrentFrame();
  const panel = useSpringAt(0, 18);
  const drag = interpolate(frame, [10, 34], [0, 1], clamp);
  const e = 1 - Math.pow(1 - drag, 3);
  const dropped = frame >= 34;
  const glow = interpolate(frame, [30, 38, 70], [0, 1, 0.35], clamp);
  const t = interpolate(frame, [40, 84], [0, 1], clamp);
  const eased = 1 - Math.pow(1 - t, 3);
  const toUnit = p.toUnit ?? p.unit;
  const fromInTo = p.unit === toUnit ? p.from : p.unit === 'MB' ? p.from * 1024 : p.from / 1024;
  const v = fromInTo + (p.to - fromInTo) * eased;
  const fits = useSpringAt(88, 12);
  const note = useSpringAt(104, 18);
  const out = interpolate(frame, [148, 158], [1, 0], clamp);
  return (
    <AbsoluteFill style={{...font, opacity: out}}>
      <Backdrop />
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center'}}>
        <div
          style={{
            ...glassCard,
            width: 860,
            padding: '44px 48px',
            display: 'grid',
            gap: 30,
            opacity: panel,
            transform: `scale(${0.94 + panel * 0.06})`,
            boxShadow: `0 30px 70px rgba(0,0,0,.45), 0 0 0 ${3 * glow}px #43d483, 0 0 ${50 * glow}px rgba(67,212,131,.55)`,
          }}
        >
          <div style={{display: 'flex', alignItems: 'center', gap: 20}}>
            <AppIcon size={64} />
            <div style={{display: 'grid'}}>
              <span style={{fontSize: 24, opacity: 0.65, fontWeight: 600}}>FileCaddy</span>
              <b style={{fontSize: 40, letterSpacing: '-0.02em'}}>{p.tool}</b>
            </div>
          </div>
          <div style={{height: 2, background: 'rgba(255,255,255,.14)'}} />
          {dropped ? (
            <div style={{display: 'grid', gap: 26}}>
              <div style={{display: 'flex', alignItems: 'center', gap: 20}}>
                <FileIcon kind={p.file.kind} size={56} />
                <b style={{fontSize: 32}}>{p.file.name}</b>
              </div>
              <div style={{fontSize: 76, fontWeight: 800, letterSpacing: '-0.03em', display: 'flex', gap: 24, alignItems: 'baseline'}}>
                <span style={{opacity: 0.5}}>
                  {fmt(p.from)} {p.unit}
                </span>
                <span style={{opacity: 0.5}}>→</span>
                <span style={{color: t >= 1 ? '#7ee2ad' : '#fff'}}>
                  {fmt(v)} {toUnit}
                </span>
              </div>
              <div style={{display: 'flex', gap: 20, alignItems: 'center', flexWrap: 'wrap'}}>
                <div
                  style={{
                    ...pop(fits),
                    display: 'inline-flex',
                    alignItems: 'center',
                    gap: 12,
                    padding: '14px 30px',
                    borderRadius: 999,
                    background: 'rgba(52,211,153,.2)',
                    color: '#7ee2ad',
                    fontWeight: 800,
                    fontSize: 36,
                  }}
                >
                  <Check size={34} />
                  {p.fits}
                </div>
                <span style={{fontSize: 28, opacity: Math.min(1, note * 1.3) * 0.75, fontWeight: 600}}>{p.note}</span>
              </div>
            </div>
          ) : (
            <div style={{height: 250, borderRadius: 22, border: '3px dashed rgba(255,255,255,.3)', display: 'grid', placeItems: 'center', fontSize: 32, opacity: 0.7}}>
              Drop a file
            </div>
          )}
        </div>
      </AbsoluteFill>
      {!dropped && (
        <div
          style={{
            ...glassCard,
            position: 'absolute',
            left: interpolate(e, [0, 1], [90, 330]),
            top: interpolate(e, [0, 1], [900, 600]),
            display: 'flex',
            alignItems: 'center',
            gap: 18,
            padding: '18px 26px',
            borderRadius: 22,
            transform: `rotate(${(1 - e) * -6}deg) scale(${1 - e * 0.1})`,
          }}
        >
          <FileIcon kind={p.file.kind} size={56} />
          <div style={{display: 'grid'}}>
            <b style={{fontSize: 28}}>{p.file.name}</b>
            <span style={{fontSize: 22, opacity: 0.7}}>
              {fmt(p.from)} {p.unit}
            </span>
          </div>
        </div>
      )}
    </AbsoluteFill>
  );
};

// 8.6-12 s: the end card with the price and the launch code.
const End: React.FC = () => {
  const a = useSpringAt(0, 14);
  const b = useSpringAt(14, 16);
  const c = useSpringAt(28, 18);
  const d = useSpringAt(40, 18);
  return (
    <AbsoluteFill style={font}>
      <Backdrop />
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', gap: 30}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 24, ...pop(a)}}>
          <AppIcon size={120} />
          <div style={{fontSize: 96, fontWeight: 800, letterSpacing: '-0.04em'}}>FileCaddy</div>
        </div>
        <div style={{...pop(b), fontSize: 52, fontWeight: 800, letterSpacing: '-0.02em', textAlign: 'center'}}>
          {TOOL_COUNT} Mac file tools. <span style={{color: brand.greenLight}}>Pay once.</span>
        </div>
        <div style={{...pop(c), fontSize: 30, color: 'rgba(255,255,255,.8)', fontWeight: 500}}>Nothing uploaded · No subscription · 7-day refund</div>
        <div style={{...pop(d), display: 'flex', gap: 18, alignItems: 'center', marginTop: 8}}>
          <div style={{padding: '16px 36px', borderRadius: 999, background: '#fff', color: '#15181c', fontSize: 38, fontWeight: 800}}>{brand.site}</div>
          <div style={{padding: '16px 28px', borderRadius: 999, border: '2px solid rgba(126,226,173,.6)', color: '#7ee2ad', fontSize: 30, fontWeight: 700}}>
            Code LAUNCH · 20% off
          </div>
        </div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

export const ToolClip: React.FC<ClipProps> = (p) => {
  const frame = useCurrentFrame();
  const vol = interpolate(frame, [0, 15, CLIP_FRAMES - 30, CLIP_FRAMES], [0, 0.8, 0.8, 0], clamp);
  return (
    <AbsoluteFill style={{background: '#050607'}}>
      <Audio src={staticFile('audio/music.mp3')} startFrom={40 * 30} volume={vol} />
      <Sequence durationInFrames={100}>
        <Hook {...p} />
      </Sequence>
      <Sequence from={100} durationInFrames={158}>
        <Fix {...p} />
      </Sequence>
      <Sequence from={258}>
        <End />
      </Sequence>
    </AbsoluteFill>
  );
};

// The four clips the X plan uses (see the "FileCaddy on X after launch" doc).
export const clips: {id: string; props: ClipProps}[] = [
  {
    id: 'ClipGmail',
    props: {
      limitApp: 'Gmail',
      limitText: '25 MB max.',
      file: {name: 'Product demo.mov', kind: 'video'},
      from: 175,
      to: 21.4,
      unit: 'MB',
      tool: 'Compress Video',
      fits: 'Fits Gmail',
      note: 'On your Mac. Nothing uploaded.',
    },
  },
  {
    id: 'ClipDiscord',
    props: {
      limitApp: 'Discord',
      limitText: '20 MB max.',
      file: {name: 'clutch-ace.mp4', kind: 'video'},
      from: 412,
      to: 18.6,
      unit: 'MB',
      tool: 'Compress Video',
      fits: 'Fits Discord',
      note: 'No Nitro needed.',
    },
  },
  {
    id: 'ClipPortal',
    props: {
      limitApp: 'Visa portal',
      limitText: 'PDF under 2 MB.',
      file: {name: 'passport-scan.pdf', kind: 'pdf'},
      from: 14.2,
      to: 1.6,
      unit: 'MB',
      tool: 'Compress PDF',
      fits: 'Fits 2 MB',
      note: 'Still sharp. Still yours.',
    },
  },
  {
    id: 'ClipPhoto',
    props: {
      limitApp: 'Job form',
      limitText: 'Photo under 500 KB.',
      file: {name: 'IMG_4821.HEIC', kind: 'image'},
      from: 3.1,
      to: 480,
      unit: 'MB',
      toUnit: 'KB',
      tool: 'Compress Images',
      fits: 'Fits 500 KB',
      note: 'A whole folder at once.',
    },
  },
];
