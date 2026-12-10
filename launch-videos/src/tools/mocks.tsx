import React from 'react';
import {AbsoluteFill, Img, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {clamp, lerp} from './ui';

// Animated stand-ins for Milan's screen recordings: a generic chat app (purple, Discord-ish
// without the branding) and FileCaddy's dark glass window, drawn in code so they stay crisp.

export const chat = {bg: '#2b2d31', main: '#313338', rail: '#1e1f22', text: '#dbdee1', mute: '#949ba4', accent: '#5865f2', red: '#f23f43'};
const fc = {panel: 'rgba(255,255,255,.07)', line: 'rgba(255,255,255,.12)', mute: 'rgba(255,255,255,.6)', green: '#30d158'};

// Windows sit where the recordings did: 1500x860, 50 px from the top.
export const WIN = {x: 210, y: 50, w: 1500, h: 860};

const useSpring = (at: number, damping = 14, mass = 0.7) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: frame - at, fps, config: {damping, mass}});
};

// A window that springs in and slowly pushes toward `origin`.
export const Frame: React.FC<{dur: number; zoom?: [number, number]; origin?: string; children: React.ReactNode; bg: string; enter?: boolean}> = ({dur, zoom = [1, 1.04], origin = '50% 50%', children, bg, enter = true}) => {
  const frame = useCurrentFrame();
  const p = useSpring(0, 18);
  const z = interpolate(frame, [0, dur], zoom, clamp);
  const s = (enter ? 0.94 + p * 0.06 : 1) * z;
  return (
    <div style={{position: 'absolute', left: WIN.x, top: WIN.y, width: WIN.w, height: WIN.h, transform: `scale(${s})`, transformOrigin: origin}}>
      <div style={{position: 'relative', width: '100%', height: '100%', borderRadius: 22, overflow: 'hidden', background: bg, boxShadow: '0 50px 120px rgba(0,0,0,.55), 0 0 0 1.5px rgba(255,255,255,.12)'}}>
        {children}
      </div>
    </div>
  );
};

// Mouse pointer moving through [frame, x, y] keys (window coordinates), dipping on clicks.
export const Cursor: React.FC<{keys: [number, number, number][]; clicks?: number[]; hidden?: boolean}> = ({keys, clicks = [], hidden}) => {
  const frame = useCurrentFrame();
  if (hidden) return null;
  const fs = keys.map((k) => k[0]);
  const ease = {...clamp, easing: (t: number) => (t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2)};
  const x = keys.length > 1 ? interpolate(frame, fs, keys.map((k) => k[1]), ease) : keys[0][1];
  const y = keys.length > 1 ? interpolate(frame, fs, keys.map((k) => k[2]), ease) : keys[0][2];
  const press = clicks.reduce((m, c) => Math.max(m, interpolate(frame, [c - 3, c, c + 5], [0, 1, 0], clamp)), 0);
  return (
    <div style={{position: 'absolute', left: x, top: y, zIndex: 50, transform: `scale(${1 - press * 0.18})`, transformOrigin: '4px 4px'}}>
      {press > 0.05 && <div style={{position: 'absolute', left: -26, top: -26, width: 56, height: 56, borderRadius: 28, border: '3px solid rgba(255,255,255,.7)', opacity: press, transform: `scale(${1.6 - press * 0.6})`}} />}
      <svg width={34} height={44} viewBox="0 0 17 22" style={{filter: 'drop-shadow(0 3px 6px rgba(0,0,0,.5))'}}>
        <path d="M1 1v17l4.6-4.4 3 6.9 3-1.3-3-6.8H15z" fill="#fff" stroke="#000" strokeWidth={1.2} strokeLinejoin="round" />
      </svg>
    </div>
  );
};

// A phone screen recording as a thumbnail: wallpaper and a grid of app tiles.
export const PhoneThumb: React.FC<{w: number; style?: React.CSSProperties}> = ({w, style}) => {
  const h = w * 2.05;
  const colors = ['#ff7a59', '#6aa8ff', '#ff4d8d', '#43d483', '#f7c24a', '#7c5cf5', '#2ad1c0', '#e0502f', '#4f8cff', '#ffb35c', '#9b6bff', '#1fb56a', '#ff6b8b', '#62c3f5', '#ec9a1c', '#5865f2', '#ff7ac6', '#16a085', '#ffd54a', '#6d44e4'];
  return (
    <div style={{width: w, height: h, borderRadius: w * 0.12, overflow: 'hidden', background: 'radial-gradient(circle at 50% 55%, #1d3fd8 0%, #6f8fd6 40%, #c9d6ea 75%)', position: 'relative', boxShadow: '0 10px 30px rgba(0,0,0,.35)', ...style}}>
      <div style={{position: 'absolute', top: w * 0.05, left: '32%', right: '32%', height: w * 0.08, borderRadius: w, background: '#000'}} />
      <div style={{position: 'absolute', top: w * 0.2, left: w * 0.08, right: w * 0.08, display: 'grid', gridTemplateColumns: 'repeat(4,1fr)', gap: w * 0.07}}>
        {colors.map((c, i) => (
          <div key={i} style={{aspectRatio: '1', borderRadius: w * 0.05, background: `linear-gradient(160deg, ${c}, rgba(255,255,255,.55))`}} />
        ))}
      </div>
    </div>
  );
};

// ---------- Chat app ----------

export const ChatApp: React.FC<{children?: React.ReactNode; composer?: React.ReactNode; dim?: number}> = ({children, composer, dim = 0}) => (
  <AbsoluteFill style={{background: chat.main, color: chat.text, fontFamily: 'Inter, system-ui, sans-serif'}}>
    {/* server rail */}
    <div style={{position: 'absolute', left: 0, top: 0, bottom: 0, width: 96, background: chat.rail, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 16, paddingTop: 22}}>
      {['#5865f2', '#43d483', '#ff7ac6', '#f7c24a', '#6aa8ff'].map((c, i) => (
        <div key={c} style={{width: 60, height: 60, borderRadius: i === 0 ? 18 : 30, background: c, opacity: i === 0 ? 1 : 0.85}} />
      ))}
    </div>
    {/* channels */}
    <div style={{position: 'absolute', left: 96, top: 0, bottom: 0, width: 300, background: chat.bg, padding: '26px 22px', boxSizing: 'border-box'}}>
      <b style={{fontSize: 26, color: '#fff'}}>The Squad</b>
      <div style={{marginTop: 30, display: 'grid', gap: 14, fontSize: 24, color: chat.mute}}>
        {['general', 'clip-of-the-year', 'memes', 'game-night'].map((c) => (
          <div key={c} style={{padding: '8px 12px', borderRadius: 8, background: c === 'clip-of-the-year' ? 'rgba(255,255,255,.08)' : 'none', color: c === 'clip-of-the-year' ? '#fff' : chat.mute}}>
            # {c}
          </div>
        ))}
      </div>
    </div>
    {/* header */}
    <div style={{position: 'absolute', left: 396, right: 0, top: 0, height: 76, borderBottom: '1.5px solid rgba(0,0,0,.25)', display: 'flex', alignItems: 'center', padding: '0 30px', fontSize: 26, fontWeight: 700, color: '#fff'}}>
      <span style={{color: chat.mute, marginRight: 10}}>#</span>clip-of-the-year
    </div>
    <div style={{position: 'absolute', left: 396, right: 0, top: 76, bottom: 110}}>{children}</div>
    {/* composer */}
    <div style={{position: 'absolute', left: 426, right: 30, bottom: 26, minHeight: 72, borderRadius: 14, background: '#383a40', display: 'flex', flexDirection: 'column', justifyContent: 'flex-end'}}>
      {composer}
      <div style={{height: 72, display: 'flex', alignItems: 'center', gap: 20, padding: '0 22px', fontSize: 24, color: chat.mute}}>
        <div style={{width: 36, height: 36, borderRadius: 18, background: '#b5bac1', color: '#383a40', display: 'grid', placeItems: 'center', fontWeight: 900, fontSize: 28}}>+</div>
        Message #clip-of-the-year
      </div>
    </div>
    <AbsoluteFill style={{background: '#000', opacity: dim, pointerEvents: 'none'}} />
  </AbsoluteFill>
);

export const Msg: React.FC<{at: number; who: string; color: string; children: React.ReactNode}> = ({at, who, color, children}) => {
  const p = useSpring(at, 15);
  const frame = useCurrentFrame();
  if (frame < at) return null;
  return (
    <div style={{display: 'flex', gap: 20, padding: '12px 30px', opacity: Math.min(1, p * 1.5), transform: `translateY(${(1 - p) * 20}px)`}}>
      <div style={{width: 56, height: 56, borderRadius: 28, background: color, flexShrink: 0}} />
      <div style={{display: 'grid', gap: 6}}>
        <div style={{fontSize: 24}}>
          <b style={{color}}>{who}</b> <span style={{fontSize: 18, color: chat.mute, marginLeft: 8}}>Today at 6:42 PM</span>
        </div>
        <div style={{fontSize: 26, color: chat.text}}>{children}</div>
      </div>
    </div>
  );
};

// The video file being dragged around, as a little Finder-style chip.
export const FileChip: React.FC<{name: string; size: string; x: number; y: number; tilt?: number; scale?: number; tone?: string}> = ({name, size, x, y, tilt = 0, scale = 1, tone = '#fff'}) => (
  <div style={{position: 'absolute', left: x, top: y, zIndex: 40, transform: `translate(-50%,-50%) rotate(${tilt}deg) scale(${scale})`, display: 'flex', alignItems: 'center', gap: 16, padding: '14px 22px 14px 14px', borderRadius: 18, background: 'rgba(30,31,34,.92)', border: '1.5px solid rgba(255,255,255,.2)', boxShadow: '0 24px 60px rgba(0,0,0,.5)', whiteSpace: 'nowrap'}}>
    <PhoneThumb w={44} style={{borderRadius: 8}} />
    <div style={{display: 'grid', gap: 4}}>
      <b style={{fontSize: 24, color: '#fff'}}>{name}</b>
      <span style={{fontSize: 20, fontWeight: 700, color: tone, fontVariantNumeric: 'tabular-nums'}}>{size}</span>
    </div>
  </div>
);

// ---------- FileCaddy window ----------

const railItems = ['Home', 'Tools', 'Files'];

export const FcApp: React.FC<{children: React.ReactNode; side?: React.ReactNode; active?: string}> = ({children, side, active = 'Tools'}) => (
  <AbsoluteFill style={{background: 'radial-gradient(circle at 20% 30%, #3c2a46 0%, #241b2c 45%, #15111b 100%)', color: '#fff', fontFamily: 'Inter, system-ui, sans-serif'}}>
    <div style={{position: 'absolute', left: 28, top: 24, display: 'flex', alignItems: 'center', gap: 12}}>
      {['#ff5f57', '#febc2e', '#28c840'].map((c) => (
        <i key={c} style={{width: 16, height: 16, borderRadius: 8, background: c, display: 'block'}} />
      ))}
      <Img src={staticFile('brand/icon.svg')} style={{width: 40, height: 40, marginLeft: 22}} />
      <b style={{fontSize: 26}}>FileCaddy</b>
    </div>
    <div style={{position: 'absolute', left: 28, top: 84, right: side ? 520 : 150, bottom: 28}}>{children}</div>
    {side && <div style={{position: 'absolute', top: 24, right: 150, width: 350, bottom: 28}}>{side}</div>}
    <div style={{position: 'absolute', top: 30, right: 20, width: 104, display: 'grid', gap: 14}}>
      {railItems.map((r) => (
        <div key={r} style={{height: 84, borderRadius: 20, background: r === active ? '#fff' : 'none', color: r === active ? '#111' : '#fff', display: 'grid', placeItems: 'center', fontSize: 18, fontWeight: 700, alignContent: 'center', gap: 6}}>
          <div style={{width: 26, height: 26, borderRadius: 7, border: `3px solid ${r === active ? '#111' : '#fff'}`}} />
          {r}
        </div>
      ))}
    </div>
  </AbsoluteFill>
);

export const presets: [string, string][] = [
  ['Discord', '20 MB'],
  ['Discord Nitro Basic', '50 MB'],
  ['Email', '25 MB'],
  ['WhatsApp', '16 MB'],
  ['iMessage', '100 MB'],
  ['Custom', 'Set size'],
];

// Compress Video's settings column; `picked` lights the Discord tile from that frame.
export const CompressSettings: React.FC<{picked?: number; button?: {label: string; at?: number}}> = ({picked = -1, button}) => {
  const frame = useCurrentFrame();
  const on = picked >= 0 ? lerp(frame, picked, picked + 6) : 0;
  const bOn = button?.at !== undefined ? lerp(frame, button.at, button.at + 6) : 0;
  return (
    <div style={{height: '100%', display: 'flex', flexDirection: 'column', gap: 20}}>
      <div style={{display: 'flex', justifyContent: 'space-between', alignItems: 'baseline'}}>
        <b style={{fontSize: 34}}>Settings</b>
        <span style={{fontSize: 20, color: fc.mute}}>Reset</span>
      </div>
      <span style={{fontSize: 20, color: fc.mute, marginTop: 10}}>Goal</span>
      <div style={{display: 'flex', borderRadius: 999, background: fc.panel, padding: 5}}>
        <div style={{flex: 1, textAlign: 'center', padding: '10px 0', borderRadius: 999, background: 'rgba(255,255,255,.16)', fontSize: 21, fontWeight: 700}}>Fit a size</div>
        <div style={{flex: 1, textAlign: 'center', padding: '10px 0', fontSize: 21, color: fc.mute}}>Pick quality</div>
      </div>
      <span style={{fontSize: 20, color: fc.mute, marginTop: 6}}>Send to</span>
      <div style={{display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12}}>
        {presets.map(([n, s], i) => {
          const lit = i === 0 ? on : 0;
          return (
            <div key={n} style={{padding: '14px 16px', borderRadius: 16, background: `rgba(255,255,255,${0.07 + lit * 0.93})`, color: lit > 0.5 ? '#111' : '#fff', border: `1.5px solid ${fc.line}`, transform: `scale(${1 + Math.sin(lit * Math.PI) * 0.06})`}}>
              <div style={{fontSize: 19, opacity: 0.85, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis'}}>{n}</div>
              <b style={{fontSize: 24}}>{s}</b>
            </div>
          );
        })}
      </div>
      <span style={{fontSize: 18, color: fc.mute, lineHeight: 1.35}}>Each video comes out under the limit. Long videos drop to a lower resolution so they stay sharp.</span>
      {['Keep location and date', 'Remove audio'].map((t, i) => (
        <div key={t} style={{display: 'flex', justifyContent: 'space-between', alignItems: 'center', fontSize: 21, borderTop: `1.5px solid ${fc.line}`, paddingTop: 14}}>
          {t}
          <div style={{width: 46, height: 26, borderRadius: 13, background: i === 0 ? fc.green : 'rgba(255,255,255,.2)', position: 'relative'}}>
            <i style={{position: 'absolute', top: 3, left: i === 0 ? 23 : 3, width: 20, height: 20, borderRadius: 10, background: '#fff', display: 'block'}} />
          </div>
        </div>
      ))}
      <div style={{flex: 1}} />
      {button && (
        <div style={{padding: '20px 0', textAlign: 'center', borderRadius: 999, fontSize: 24, fontWeight: 800, background: bOn > 0 ? `rgba(255,255,255,${0.12 + bOn * 0.88})` : 'rgba(255,255,255,.95)', color: '#111', transform: `scale(${1 - Math.sin(bOn * Math.PI) * 0.06})`}}>
          {button.label}
        </div>
      )}
    </div>
  );
};

// The big tool pane on the left of Compress Video.
export const ToolPane: React.FC<{children: React.ReactNode}> = ({children}) => (
  <div style={{position: 'absolute', inset: 0, borderRadius: 26, background: 'rgba(255,255,255,.05)', border: `1.5px solid ${fc.line}`, overflow: 'hidden'}}>
    <div style={{position: 'absolute', left: 22, top: 20, zIndex: 5, padding: '10px 20px', borderRadius: 999, background: 'rgba(0,0,0,.45)', fontSize: 22, fontWeight: 700}}>‹ Compress Video</div>
    {children}
  </div>
);

export const ProgressCard: React.FC<{pct: number; done?: number; big?: string; style?: React.CSSProperties}> = ({pct, done = 0, big, style}) => (
  <div style={{position: 'absolute', left: 24, right: 24, bottom: 24, padding: '24px 30px', borderRadius: 22, background: 'rgba(28,24,34,.92)', border: `1.5px solid ${fc.line}`, ...style}}>
    <div style={{display: 'flex', justifyContent: 'space-between', alignItems: 'center'}}>
      <div style={{display: 'grid', gap: 6}}>
        <b style={{fontSize: 26}}>{done > 0.5 ? '✓ Done, fit under Discord, 20 MB' : 'Compress Video, fit under Discord, 20 MB'}</b>
        <span style={{fontSize: 20, color: fc.mute}}>{done > 0.5 ? 'Was 50.6 MB. It is now 65% smaller.' : 'clutch-ace.mp4'}</span>
      </div>
      <b style={{fontSize: 56, fontVariantNumeric: 'tabular-nums'}}>{big ?? `${Math.round(pct * 100)}%`}</b>
    </div>
    <div style={{marginTop: 16, height: 10, borderRadius: 5, background: 'rgba(255,255,255,.12)', overflow: 'hidden'}}>
      <div style={{width: `${pct * 100}%`, height: '100%', background: fc.green}} />
    </div>
  </div>
);

// ---------- Tools library ----------

type Cat = {name: string; n: number; tint: [string, string]; tools: [string, string][]};
export const cats: Cat[] = [
  {name: 'Video', n: 32, tint: ['#f58a6b', '#e0502f'], tools: [['Compress Video', 'Make a video small enough to send'], ['Resize & Crop Video', 'Make it vertical for Reels'], ['Download Video', 'Save a video from a link'], ['Trim Video & Audio', 'Cut a clip out of a long one'], ['Convert Video', 'MOV to MP4 that plays anywhere'], ['Video to GIF', 'Your video, but a meme'], ['Merge Videos', 'Stitch clips into one'], ['Burn Subtitles', 'Captions baked right in'], ['Make Clips', 'Long video into short ones']]},
  {name: 'Audio', n: 17, tint: ['#f7c24a', '#ec9a1c'], tools: [['Transcribe', 'Turn speech into text'], ['Extract Audio', 'Pull the sound out of a video'], ['Convert Audio', 'Change audio to another format'], ['Compress Audio', 'Make a podcast file smaller'], ['Vocal Remover', 'Karaoke night, sorted'], ['Ringtone Maker', 'Turn a song into a ringtone'], ['Remove Silences', 'Cut the long pauses out'], ['Merge Audio', 'Join recordings into one'], ['Text to Speech', 'Hear a document read aloud']]},
  {name: 'Images', n: 32, tint: ['#62c3f5', '#2d7fe0'], tools: [['HEIC to JPG', 'Photos your friends can open'], ['Remove Background', 'Background? Gone.'], ['Upscale Image', 'Tiny photo, big glow-up'], ['Compress Images', 'Smaller, still sharp'], ['Resize Images', 'Any size, in bulk'], ['Blur Faces', 'Keep strangers anonymous'], ['Crop Images', 'Trim the edges'], ['Convert Images', 'PNG, JPG, WebP and more'], ['Combine Images', 'Many pictures, one image']]},
  {name: 'PDF', n: 35, tint: ['#a184f8', '#6d44e4'], tools: [['Compress PDF', 'PDFs, on a diet'], ['Merge PDFs', 'Five in, one out'], ['PDF to Word', 'No retyping, no tears'], ['Redact PDF', 'Black out the private bits'], ['Sign PDF', 'Sign without printing'], ['Split PDF', 'Pull pages apart'], ['Make Searchable', 'OCR for scanned pages'], ['Add Page Numbers', 'Number every page'], ['PDF Password', 'Lock or unlock a PDF']]},
  {name: 'Files', n: 36, tint: ['#4fd1b5', '#16a085'], tools: [['Batch Rename', 'Rename hundreds at once'], ['Find Duplicates', 'Free up the space'], ['Zip & Unzip', 'Pack and unpack'], ['Organize Files', 'Sort a messy folder'], ['Fix File Dates', 'Put photos back in order'], ['File Checksums', 'Check a file is intact'], ['Clean Up CSV', 'Tidy messy spreadsheets'], ['Remove Metadata', 'Strip hidden details'], ['QR Code Maker', 'Make a QR code']]},
];

export const ToolTile: React.FC<{name: string; desc: string; tint: [string, string]}> = ({name, desc, tint}) => (
  <div style={{height: 108, borderRadius: 20, background: 'rgba(255,255,255,.07)', border: `1.5px solid ${fc.line}`, display: 'flex', alignItems: 'center', gap: 18, padding: '0 20px', boxSizing: 'border-box'}}>
    <div style={{width: 64, height: 64, borderRadius: 16, flexShrink: 0, background: `linear-gradient(180deg,${tint[0]},${tint[1]})`, boxShadow: 'inset 0 1px 0 rgba(255,255,255,.35)'}} />
    <div style={{display: 'grid', gap: 4, minWidth: 0}}>
      <b style={{fontSize: 23, whiteSpace: 'nowrap'}}>{name}</b>
      <span style={{fontSize: 18, color: fc.mute, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis'}}>{desc}</span>
    </div>
  </div>
);

export const fcStyle = fc;
