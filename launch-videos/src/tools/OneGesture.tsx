import React from 'react';
import {AbsoluteFill, Audio, Img, interpolate, Sequence, staticFile, useCurrentFrame, useVideoConfig, spring} from 'remotion';
import {brand} from '../brand';
import {clamp, FileTile, green, ink, Kind, MenuBar, sub, Wallpaper} from './ui';
import {Cursor} from './mocks';

// A Tangerine-style one-gesture clip: an uncut-looking Mac screen, no voice. Three files are
// dragged onto FileCaddy in the Dock, one tool is picked from the pop-up, the result lands in
// Finder. Three gestures in about 15 s, then a small sign-off.

export const ONE_GESTURE_FRAMES = 500;

const DOCK_ICON = {x: 1230, y: 1020}; // centre of FileCaddy's Dock icon
const FINDER = {left: 330, top: 150, w: 1260, h: 620};
const slot = (i: number, row = 0) => ({x: FINDER.left + 300 + i * 260, y: FINDER.top + 120 + row * 230});

type G = {
  at: number;
  kind: Kind;
  name: string;
  size: string;
  out: {kind: Kind; name: string; size: string};
  tools: string[];
  pick: number;
  i: number;
};

const gestures: G[] = [
  {at: 0, i: 0, kind: 'mp4', name: 'clutch-ace.mp4', size: '50.6 MB', out: {kind: 'mp4', name: 'clutch-ace-discord.mp4', size: '17.6 MB'}, tools: ['Fit under 20 MB · Discord', 'Make a GIF', 'Extract audio', 'Trim video'], pick: 0},
  {at: 145, i: 1, kind: 'heic', name: 'IMG_4821.HEIC', size: '3.1 MB', out: {kind: 'jpg', name: 'IMG_4821.jpg', size: '1.2 MB'}, tools: ['Convert to JPG', 'Remove background', 'Upscale 4x', 'Remove location'], pick: 0},
  {at: 290, i: 2, kind: 'pdf', name: 'lease-scan.pdf', size: '24.3 MB', out: {kind: 'pdf', name: 'lease-scan-small.pdf', size: '2.4 MB'}, tools: ['PDF to Word', 'Compress PDF', 'Redact', 'Merge PDFs'], pick: 1},
];

// Timing inside one gesture (frames from its start).
const T = {grab: 14, drop: 52, menu: 56, click: 84, done: 112};

const useSpring = (at: number, damping = 13) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: frame - at, fps, config: {damping, mass: 0.6}});
};

const FileIcon: React.FC<{kind: Kind; name: string; size: string; x: number; y: number; dim?: number; badge?: number; scale?: number}> = ({kind, name, size, x, y, dim = 1, badge = 0, scale = 1}) => (
  <div style={{position: 'absolute', left: x - 90, top: y - 70, width: 180, display: 'grid', justifyItems: 'center', gap: 10, opacity: dim, transform: `scale(${scale})`}}>
    <div style={{position: 'relative'}}>
      <FileTile kind={kind} size={96} />
      {badge > 0 && (
        <div style={{position: 'absolute', right: -14, top: -12, width: 36, height: 36, borderRadius: 18, background: green, display: 'grid', placeItems: 'center', transform: `scale(${badge})`, boxShadow: '0 4px 10px rgba(0,0,0,.2)'}}>
          <svg width={20} height={20} viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth={3.4} strokeLinecap="round" strokeLinejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5" /></svg>
        </div>
      )}
    </div>
    <span style={{fontSize: 19, fontWeight: 600, color: ink, whiteSpace: 'nowrap'}}>{name}</span>
    <span style={{fontSize: 16, color: sub, marginTop: -6, fontVariantNumeric: 'tabular-nums'}}>{size}</span>
  </div>
);

const Finder: React.FC = () => {
  const frame = useCurrentFrame();
  return (
    <div style={{position: 'absolute', left: FINDER.left, top: FINDER.top, width: FINDER.w, height: FINDER.h, borderRadius: 18, overflow: 'hidden', background: 'rgba(255,255,255,.96)', boxShadow: '0 40px 100px rgba(0,0,0,.45), 0 0 0 1px rgba(0,0,0,.12)'}}>
      <div style={{position: 'absolute', left: 0, top: 0, bottom: 0, width: 220, background: 'rgba(236,238,242,.95)', padding: '62px 18px', boxSizing: 'border-box', display: 'grid', alignContent: 'start', gap: 14, fontSize: 18, color: '#3b4350', fontWeight: 500}}>
        <span style={{fontSize: 14, fontWeight: 700, color: '#8a93a0'}}>Favourites</span>
        {['Recents', 'Desktop', 'Downloads', 'Documents'].map((s) => (
          <span key={s} style={{padding: '6px 10px', borderRadius: 8, background: s === 'Downloads' ? 'rgba(17,20,24,.08)' : 'transparent'}}>{s}</span>
        ))}
      </div>
      <div style={{position: 'absolute', left: 18, top: 20, display: 'flex', gap: 9}}>
        {['#ff5f57', '#febc2e', '#28c840'].map((c) => <i key={c} style={{width: 14, height: 14, borderRadius: 7, background: c, display: 'block'}} />)}
      </div>
      <div style={{position: 'absolute', left: 220, right: 0, top: 0, height: 60, borderBottom: '1px solid rgba(17,20,24,.08)', display: 'flex', alignItems: 'center', padding: '0 26px', fontSize: 22, fontWeight: 700, color: ink}}>
        Downloads
        <span style={{marginLeft: 'auto', fontSize: 16, color: sub, fontWeight: 500, fontVariantNumeric: 'tabular-nums'}}>{3 + gestures.filter((g) => frame >= g.at + T.done).length} items</span>
      </div>
    </div>
  );
};

const Popover: React.FC<{g: G}> = ({g}) => {
  const frame = useCurrentFrame() - g.at;
  const open = useSpring(g.at + T.menu, 14);
  const close = interpolate(frame, [T.done + 4, T.done + 12], [1, 0], clamp);
  const working = interpolate(frame, [T.click + 2, T.done], [0, 1], clamp);
  if (frame < T.menu || close <= 0) return null;
  const W = 440;
  return (
    <div style={{position: 'absolute', left: DOCK_ICON.x - W / 2, bottom: 1080 - (DOCK_ICON.y - 62), width: W, transformOrigin: '50% 100%', transform: `scale(${0.6 + open * 0.4})`, opacity: Math.min(open * 1.5, close)}}>
      <div style={{background: 'rgba(250,250,252,.97)', borderRadius: 20, padding: 12, boxShadow: '0 30px 80px rgba(0,0,0,.4), 0 0 0 1px rgba(0,0,0,.1)', color: ink}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 12, padding: '6px 10px 12px'}}>
          <FileTile kind={g.kind} size={30} />
          <div style={{display: 'grid'}}>
            <b style={{fontSize: 18}}>{g.name}</b>
            <span style={{fontSize: 14, color: sub, fontVariantNumeric: 'tabular-nums'}}>{g.size}</span>
          </div>
        </div>
        {g.tools.map((t, k) => {
          const hot = k === g.pick && frame >= T.click - 14;
          const pressed = k === g.pick && frame >= T.click;
          return (
            <div key={t} style={{position: 'relative', overflow: 'hidden', display: 'flex', alignItems: 'center', height: 52, padding: '0 14px', borderRadius: 12, fontSize: 20, fontWeight: 600, background: hot ? '#1f6fe0' : 'transparent', color: hot ? '#fff' : ink}}>
              {pressed && <div style={{position: 'absolute', left: 0, top: 0, bottom: 0, width: `${working * 100}%`, background: 'rgba(255,255,255,.22)'}} />}
              <span style={{position: 'relative'}}>{t}</span>
              {pressed && <span style={{position: 'relative', marginLeft: 'auto', fontSize: 16, fontVariantNumeric: 'tabular-nums'}}>{working < 1 ? `${Math.round(working * 100)}%` : 'Done'}</span>}
            </div>
          );
        })}
      </div>
      <div style={{width: 24, height: 24, background: 'rgba(250,250,252,.97)', transform: 'rotate(45deg)', margin: '-13px auto 0'}} />
    </div>
  );
};

const Dock: React.FC<{hover: number; bounce: number}> = ({hover, bounce}) => {
  const icons: string[][] = [
    ['#4aa3ff', '#1f6fe0'],
    ['#ffffff', '#e8e8ee'],
    ['#ff6b5e', '#e8364c'],
    ['#55d06b', '#22a843'],
    ['#ffcf4a', '#f59e0b'],
    ['#8b95a5', '#5b6470'],
  ];
  const s = 1 + hover * 0.35;
  return (
    <div style={{position: 'absolute', bottom: 12, left: 0, right: 0, display: 'flex', justifyContent: 'center'}}>
      <div style={{display: 'flex', alignItems: 'flex-end', gap: 14, padding: 12, borderRadius: 28, background: 'rgba(255,255,255,.2)', border: '1px solid rgba(255,255,255,.28)', backdropFilter: 'blur(24px)'}}>
        {icons.map(([a, b], i) => (
          <div key={i} style={{width: 72, height: 72, borderRadius: 17, background: `linear-gradient(180deg,${a},${b})`, boxShadow: '0 4px 10px rgba(0,0,0,.25)'}} />
        ))}
        <div style={{width: 1.5, height: 60, background: 'rgba(255,255,255,.35)', margin: '6px 4px'}} />
        <div style={{position: 'relative', width: 72, height: 72}}>
          <Img src={staticFile('brand/icon.svg')} style={{position: 'absolute', left: 0, bottom: 0, width: 72, height: 72, borderRadius: 17, transformOrigin: '50% 100%', transform: `translateY(${-bounce * 26}px) scale(${s})`, filter: hover > 0.3 ? 'brightness(1.08)' : undefined}} />
          <i style={{position: 'absolute', bottom: -9, left: 33, width: 6, height: 6, borderRadius: 3, background: 'rgba(255,255,255,.85)', display: 'block'}} />
        </div>
      </div>
    </div>
  );
};

export const OneGesture: React.FC = () => {
  const frame = useCurrentFrame();
  const t = frame / 30;

  // Where each file sits and whether it is being dragged.
  const grabbed = gestures.find((g) => frame >= g.at + T.grab && frame < g.at + T.drop);
  const hover = gestures.reduce((m, g) => Math.max(m, interpolate(frame - g.at, [T.drop - 14, T.drop - 4, T.drop + 2, T.drop + 8], [0, 1, 1, 0], clamp)), 0);
  const bounce = gestures.reduce((m, g) => Math.max(m, Math.sin(Math.PI * interpolate(frame - g.at, [T.done, T.done + 12], [0, 1], clamp))), 0);

  // Cursor path through all three gestures.
  const keys: [number, number, number][] = [[0, 1700, 640]];
  const clicks: number[] = [];
  gestures.forEach((g) => {
    const f = slot(g.i);
    const pick = {x: DOCK_ICON.x - 120, y: DOCK_ICON.y - 62 - 12 - 52 * (g.tools.length - g.pick) + 6};
    keys.push([g.at + T.grab - 10, f.x + 8, f.y - 10], [g.at + T.grab, f.x + 8, f.y - 10], [g.at + T.drop, DOCK_ICON.x, DOCK_ICON.y - 6], [g.at + T.click - 16, pick.x, pick.y], [g.at + T.click, pick.x, pick.y]);
    clicks.push(g.at + T.grab, g.at + T.click);
  });
  keys.push([gestures[2].at + T.done + 30, 1560, 600]);
  const cx = interpolate(frame, keys.map((k) => k[0]), keys.map((k) => k[1]), clamp);
  const cy = interpolate(frame, keys.map((k) => k[0]), keys.map((k) => k[2]), clamp);

  const outro = useSpring(gestures[2].at + T.done + 26, 15);

  return (
    <AbsoluteFill style={{fontFamily: brand.font, overflow: 'hidden'}}>
      <Audio src={staticFile('audio/tools/music.mp3')} volume={(f) => interpolate(f, [0, 10, ONE_GESTURE_FRAMES - 30, ONE_GESTURE_FRAMES], [0, 0.22, 0.22, 0], clamp)} />
      {gestures.map((g) => (
        <React.Fragment key={g.name}>
          <Sequence from={g.at + T.drop} layout="none"><Audio src={staticFile('audio/tools/pop.mp3')} volume={0.45} /></Sequence>
          <Sequence from={g.at + T.done} layout="none"><Audio src={staticFile('audio/tools/ding.mp3')} volume={0.5} /></Sequence>
        </React.Fragment>
      ))}
      <Wallpaper t={t} />
      <MenuBar />
      <Finder />
      {gestures.map((g) => {
        const s = slot(g.i);
        const out = slot(g.i, 1);
        const lands = interpolate(frame - g.at, [T.done, T.done + 10], [0, 1], clamp);
        const badge = interpolate(frame - g.at, [T.done + 4, T.done + 12], [0, 1], clamp);
        return (
          <React.Fragment key={g.name}>
            <FileIcon kind={g.kind} name={g.name} size={g.size} x={s.x} y={s.y} dim={grabbed === g ? 0.4 : 1} />
            {lands > 0 && <FileIcon kind={g.out.kind} name={g.out.name} size={g.out.size} x={out.x} y={out.y} dim={lands} scale={0.7 + lands * 0.3} badge={badge} />}
          </React.Fragment>
        );
      })}
      <Dock hover={hover} bounce={bounce} />
      {gestures.map((g) => <Popover key={g.name} g={g} />)}
      {grabbed && (
        <div style={{position: 'absolute', left: cx - 40, top: cy - 30, opacity: 0.85, transform: `scale(${interpolate(frame - grabbed.at, [T.drop - 12, T.drop], [1, 0.6], clamp)})`}}>
          <FileTile kind={grabbed.kind} size={80} />
        </div>
      )}
      <Cursor keys={[[0, cx, cy]]} clicks={clicks} />
      {/* sign-off */}
      <div style={{position: 'absolute', left: 0, right: 0, top: 820, display: 'flex', justifyContent: 'center', opacity: outro, transform: `translateY(${(1 - outro) * 20}px)`}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 16, padding: '14px 28px 14px 16px', borderRadius: 999, background: 'rgba(10,20,35,.72)', border: '1px solid rgba(255,255,255,.18)', color: '#fff', fontSize: 30, fontWeight: 700}}>
          <Img src={staticFile('brand/icon.svg')} style={{width: 48, height: 48, borderRadius: 12}} />
          Drop any file on FileCaddy. That's it.
        </div>
      </div>
    </AbsoluteFill>
  );
};
