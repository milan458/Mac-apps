import React from 'react';
import {AbsoluteFill, Img, interpolate, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {brand} from '../brand';
import {AppIcon, AppWindow, Backdrop} from '../components';
import {Check, FileChip, FitsPill, glassCard, pop, SizeCounter, useSpringAt} from './ui';

const font: React.CSSProperties = {fontFamily: brand.font, color: '#fff'};
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

// 1. Hook: "File too large" errors stack up on black.
export const Hook: React.FC = () => {
  const toasts = ['File too large.', 'Max file size is 25 MB.', 'Upload failed.', 'Files must be under 16 MB.'];
  return (
    <AbsoluteFill style={{...font, background: '#050607', alignItems: 'center', justifyContent: 'center'}}>
      <div style={{display: 'grid', gap: 22, width: 760}}>
        {toasts.map((t, i) => (
          <Toast key={t} text={t} at={8 + i * 14} index={i} />
        ))}
      </div>
    </AbsoluteFill>
  );
};

const Toast: React.FC<{text: string; at: number; index: number}> = ({text, at, index}) => {
  const p = useSpringAt(at, 13);
  const frame = useCurrentFrame();
  const shake = frame >= at && frame < at + 8 ? Math.sin((frame - at) * 2.4) * (8 - (frame - at)) * 1.6 : 0;
  return (
    <div
      style={{
        ...glassCard,
        background: 'rgba(40,20,22,.92)',
        border: '1.5px solid rgba(255,90,90,.35)',
        display: 'flex',
        alignItems: 'center',
        gap: 22,
        padding: '22px 28px',
        opacity: Math.min(1, p * 1.5),
        transform: `translateY(${interpolate(p, [0, 1], [-60, 0])}px) translateX(${shake}px) rotate(${(index % 2 ? 1 : -1) * 0.6}deg)`,
      }}
    >
      <div style={{width: 48, height: 48, borderRadius: 24, background: '#e5484d', display: 'grid', placeItems: 'center', fontSize: 30, fontWeight: 900}}>!</div>
      <div style={{display: 'grid'}}>
        <b style={{fontSize: 32}}>{text}</b>
        <span style={{fontSize: 22, opacity: 0.6}}>The file couldn't be sent.</span>
      </div>
    </div>
  );
};

// 2. The usual fix: a sketchy converter site, a crawling upload, then a subscription.
export const UsualFix: React.FC = () => {
  const frame = useCurrentFrame();
  const {durationInFrames} = useVideoConfig();
  const win = useSpringAt(0, 18);
  const progress = interpolate(frame, [20, durationInFrames], [0.03, 0.31], clamp);
  const sub = useSpringAt(Math.round(durationInFrames * 0.62), 14);
  const out = interpolate(frame, [durationInFrames - 12, durationInFrames], [0, 1], clamp);
  return (
    <AbsoluteFill style={{...font, background: '#0b0d10', alignItems: 'center', justifyContent: 'center'}}>
      <div
        style={{
          width: 1300,
          height: 760,
          borderRadius: 18,
          overflow: 'hidden',
          background: '#f4f4f2',
          color: '#222',
          boxShadow: '0 40px 90px rgba(0,0,0,.6)',
          opacity: win,
          transform: `scale(${0.92 + win * 0.08 - out * 0.05}) rotate(${out * -4}deg)`,
          filter: `blur(${out * 14}px)`,
        }}
      >
        <div style={{height: 58, background: '#dedede', display: 'flex', alignItems: 'center', gap: 10, padding: '0 20px'}}>
          {['#ff5f57', '#febc2e', '#28c840'].map((c) => (
            <i key={c} style={{width: 14, height: 14, borderRadius: 7, background: c}} />
          ))}
          <div style={{marginLeft: 20, flex: 1, height: 34, borderRadius: 10, background: '#fff', display: 'flex', alignItems: 'center', padding: '0 16px', fontSize: 20, color: '#777'}}>
            free-online-file-converter-best.site/upload
          </div>
        </div>
        <div style={{display: 'flex', gap: 24, padding: 30}}>
          <div style={{flex: 1, display: 'grid', gap: 22, alignContent: 'start'}}>
            <div style={{fontSize: 46, fontWeight: 900, color: '#1b3fd1'}}>FREE Video Compressor!!</div>
            <div style={{height: 90, borderRadius: 10, background: 'repeating-linear-gradient(45deg,#ffe066 0 18px,#ffd43b 18px 36px)', display: 'grid', placeItems: 'center', fontWeight: 900, fontSize: 30}}>
              ⚠ DOWNLOAD NOW — FAST SERVERS
            </div>
            <div style={{fontSize: 26}}>Uploading <b>Beach day.mov</b> (412 MB) to our servers…</div>
            <div style={{height: 26, borderRadius: 13, background: '#ddd', overflow: 'hidden'}}>
              <div style={{width: `${progress * 100}%`, height: '100%', background: '#3b82f6'}} />
            </div>
            <div style={{fontSize: 22, color: '#888'}}>Time remaining: about 14 minutes</div>
          </div>
          <div style={{width: 300, display: 'grid', gap: 16}}>
            {['AD', 'AD', 'AD'].map((a, i) => (
              <div key={i} style={{height: 170, borderRadius: 10, background: ['#e9d5ff', '#bbf7d0', '#fecaca'][i], display: 'grid', placeItems: 'center', fontWeight: 900, fontSize: 30, color: 'rgba(0,0,0,.3)'}}>
                {a}
              </div>
            ))}
          </div>
        </div>
      </div>
      <div
        style={{
          ...glassCard,
          position: 'absolute',
          right: 230,
          bottom: 150,
          padding: '30px 38px',
          background: '#fff',
          color: '#15181c',
          border: 'none',
          display: 'grid',
          gap: 6,
          opacity: Math.min(1, sub * 1.4) * (1 - out),
          transform: `translateY(${interpolate(sub, [0, 1], [80, 0])}px) rotate(3deg)`,
        }}
      >
        <span style={{fontSize: 22, color: '#666', fontWeight: 600}}>Unlock HD export</span>
        <b style={{fontSize: 56}}>$9.99<span style={{fontSize: 26, color: '#666'}}> / month</span></b>
        <span style={{fontSize: 20, color: '#999'}}>Billed yearly. Cancel anytime*</span>
      </div>
    </AbsoluteFill>
  );
};

// 3. Reveal: wipe to the glass backdrop, icon lands, name and promise.
export const Reveal: React.FC = () => {
  const frame = useCurrentFrame();
  const wipe = interpolate(frame, [0, 14], [0, 150], clamp);
  const icon = useSpringAt(36, 9, 0.9);
  const name = useSpringAt(60, 18);
  const line = useSpringAt(78, 18);
  return (
    <AbsoluteFill style={font}>
      <AbsoluteFill style={{background: '#0b0d10'}} />
      <AbsoluteFill style={{clipPath: `circle(${wipe}% at 50% 50%)`}}>
        <Backdrop />
        <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', gap: 30}}>
          <AppIcon size={240} style={{transform: `translateY(${interpolate(icon, [0, 1], [-260, 0])}px) scale(${0.7 + icon * 0.3})`}} />
          <div style={{...pop(name), fontSize: 132, fontWeight: 800, letterSpacing: '-0.04em', lineHeight: 1}}>FileCaddy</div>
          <div style={{...pop(line), fontSize: 50, fontWeight: 600, color: 'rgba(255,255,255,.85)'}}>Fit any file under any limit.</div>
        </AbsoluteFill>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

// Window placement shared by the app scenes: the 2640x1680 screenshot drawn 1500 wide.
const WIN_W = 1500;
const WIN_H = (WIN_W * 1680) / 2640;
const WIN_X = (1920 - WIN_W) / 2;
const WIN_Y = (1080 - WIN_H) / 2 + 20;

// 4. Make it fit: drop a video on the Discord card, watch it shrink, then two quick repeats.
export const MakeItFit: React.FC = () => {
  const frame = useCurrentFrame();
  const {durationInFrames} = useVideoConfig();
  const win = useSpringAt(0, 20);
  // The Discord card on the Home screen sits at x .72-.81, y .06-.17 of the window.
  const target = {x: WIN_X + WIN_W * 0.765, y: WIN_Y + WIN_H * 0.115};
  const drag = interpolate(frame, [38, 70], [0, 1], clamp);
  const e = 1 - Math.pow(1 - drag, 3);
  const chipX = interpolate(e, [0, 1], [120, target.x - 170]);
  const chipY = interpolate(e, [0, 1], [820, target.y - 40]);
  const dropped = frame >= 70;
  const glow = interpolate(frame, [66, 74, 98], [0, 1, 0.6], clamp);
  const res = useSpringAt(76, 15);
  const r2 = Math.round(durationInFrames * 0.58);
  const r3 = Math.round(durationInFrames * 0.76);
  const b2 = useSpringAt(r2, 15);
  const b3 = useSpringAt(r3, 15);
  const zoom = interpolate(frame, [0, durationInFrames], [1, 1.05]);
  const dim = interpolate(frame, [72, 84], [1, 0.28], clamp);
  return (
    <AbsoluteFill style={font}>
      <Backdrop />
      <div style={{position: 'absolute', left: WIN_X, top: WIN_Y, opacity: win * dim, filter: `blur(${(1 - dim) * 6}px)`, transform: `scale(${zoom})`, transformOrigin: '76% 12%'}}>
        <AppWindow screen="home" width={WIN_W} />
        <div
          style={{
            position: 'absolute',
            left: WIN_W * 0.718,
            top: WIN_H * 0.06,
            width: WIN_W * 0.096,
            height: WIN_H * 0.107,
            borderRadius: 18,
            boxShadow: `0 0 0 ${4 * glow}px #43d483, 0 0 ${40 * glow}px rgba(67,212,131,.8)`,
          }}
        />
      </div>
      {!dropped && <FileChip name="Beach day.mov" size="412 MB" kind="video" style={{position: 'absolute', left: chipX, top: chipY, transform: `rotate(${(1 - e) * -6}deg)`}} />}
      <div
        style={{
          ...glassCard,
          position: 'absolute',
          left: 150,
          top: 330,
          padding: '34px 42px',
          display: 'grid',
          gap: 18,
          opacity: Math.min(1, res * 1.4) * interpolate(frame, [r2 - 8, r2], [1, 0.0], clamp),
          transform: `translateY(${interpolate(res, [0, 1], [60, 0])}px)`,
        }}
      >
        <span style={{fontSize: 28, opacity: 0.7, fontWeight: 600}}>Beach day.mov · Discord, 20 MB</span>
        <SizeCounter from={412} to={18.6} startAt={80} />
        <FitsPill label="Fits Discord" p={useSpringAt(118, 12)} />
      </div>
      <ResultCard p={b2} name="60mb-compressed.pdf · Email, 25 MB" from={63.9} to={1.3} startAt={r2 + 4} fits="Fits Email" style={{left: 150, top: 300}} />
      <ResultCard p={b3} name="Screen Recording.mov · Claude upload, 30 MB" from={330.6} to={22.8} startAt={r3 + 4} fits="Fits Claude upload" style={{left: 150, top: 520}} />
    </AbsoluteFill>
  );
};

const ResultCard: React.FC<{p: number; name: string; from: number; to: number; startAt: number; fits: string; style: React.CSSProperties}> = ({
  p,
  name,
  from,
  to,
  startAt,
  fits,
  style,
}) => (
  <div
    style={{
      ...glassCard,
      position: 'absolute',
      padding: '24px 32px',
      display: 'flex',
      alignItems: 'center',
      gap: 30,
      opacity: Math.min(1, p * 1.4),
      transform: `translateX(${interpolate(p, [0, 1], [-80, 0])}px)`,
      ...style,
    }}
  >
    <div style={{display: 'grid', gap: 6}}>
      <span style={{fontSize: 24, opacity: 0.7, fontWeight: 600}}>{name}</span>
      <SizeCounter from={from} to={to} startAt={startAt} frames={26} size={46} />
    </div>
    <FitsPill label={fits} p={p} size={24} />
  </div>
);

// 5. Drop anything: tool illustrations fly in, one per spoken job, then "51 tools".
export const Tools: React.FC<{cards: {img: string; label: string; at: number}[]; countAt: number}> = ({cards, countAt}) => {
  const frame = useCurrentFrame();
  const {durationInFrames} = useVideoConfig();
  const win = useSpringAt(0, 20);
  const count = Math.round(interpolate(frame, [countAt, countAt + 24], [0, 51], clamp));
  const countP = useSpringAt(countAt, 14);
  const cardsOut = interpolate(frame, [countAt - 6, countAt + 6], [1, 0], clamp);
  return (
    <AbsoluteFill style={font}>
      <Backdrop />
      <div style={{position: 'absolute', left: WIN_X, top: WIN_Y, opacity: win * 0.3, filter: 'blur(8px)', transform: `scale(${interpolate(frame, [0, durationInFrames], [1.02, 1.08])})`}}>
        <AppWindow screen="tools" width={WIN_W} />
      </div>
      <AbsoluteFill style={{opacity: cardsOut}}>
        {cards.map((c, i) => (
          <ToolCard key={c.img} {...c} index={i} />
        ))}
      </AbsoluteFill>
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', opacity: countP}}>
        <div style={{...pop(countP), display: 'grid', justifyItems: 'center', gap: 6}}>
          <div style={{fontSize: 260, fontWeight: 900, letterSpacing: '-0.05em', lineHeight: 0.9}}>{count}</div>
          <div style={{fontSize: 60, fontWeight: 700}}>tools. One app.</div>
        </div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

const ToolCard: React.FC<{img: string; label: string; at: number; index: number}> = ({img, label, at, index}) => {
  const p = useSpringAt(at, 15);
  const frame = useCurrentFrame();
  // Each card arrives centre stage, then steps back into a 3x2 grid when the next one arrives.
  const col = index % 3;
  const row = Math.floor(index / 3);
  const settle = interpolate(frame, [at + 22, at + 36], [0, 1], clamp);
  const gx = 210 + col * 520;
  const gy = 200 + row * 360;
  const x = interpolate(settle, [0, 1], [960 - 390, gx]);
  const y = interpolate(settle, [0, 1], [540 - 250, gy]);
  const scale = interpolate(settle, [0, 1], [1.5, 1]);
  return (
    <div
      style={{
        position: 'absolute',
        left: x,
        top: y,
        width: 520,
        transformOrigin: 'top left',
        transform: `scale(${scale * interpolate(p, [0, 1], [0.6, 1])})`,
        opacity: Math.min(1, p * 1.5),
        display: 'grid',
        gap: 12,
      }}
    >
      <Img src={staticFile(img)} style={{width: 480, height: 258, borderRadius: 24, border: '1.5px solid rgba(255,255,255,.2)', boxShadow: '0 24px 60px rgba(0,0,0,.45)'}} />
      <b style={{fontSize: 30, paddingLeft: 6}}>{label}</b>
    </div>
  );
};

// 6. Private: zoom into "Uploaded anywhere: 0 bytes", then a file that tries to leave and comes back.
export const Private: React.FC = () => {
  const frame = useCurrentFrame();
  const {durationInFrames} = useVideoConfig();
  const win = useSpringAt(0, 20);
  // The "Uploaded anywhere" tile is at x .53-.69, y .16-.28 of the window.
  const z = interpolate(frame, [10, 60], [0, 1], clamp);
  const ez = 1 - Math.pow(1 - z, 3);
  const scale = 1 + ez * 1.6;
  const half = Math.round(durationInFrames * 0.5);
  const fileUp = interpolate(frame, [half, half + 26, half + 44], [0, 1, 0], clamp);
  const cloud = useSpringAt(half - 6, 16);
  const cross = useSpringAt(half + 22, 12);
  const back = interpolate(frame, [half - 10, half], [1, 0.08], clamp);
  return (
    <AbsoluteFill style={font}>
      <Backdrop />
      <div style={{position: 'absolute', left: WIN_X, top: WIN_Y, opacity: win * back, filter: `blur(${(1 - back) * 10}px)`, transform: `scale(${scale})`, transformOrigin: '61% 22%'}}>
        <AppWindow screen="files" width={WIN_W} />
      </div>
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', opacity: cloud}}>
        <div style={{position: 'relative', width: 700, height: 640}}>
          <svg viewBox="0 0 24 24" width={300} height={300} style={{position: 'absolute', left: 200, top: 0, opacity: 0.85}} fill="none" stroke="#fff" strokeWidth={1.4}>
            <path d="M7 18h10a4 4 0 0 0 .6-7.96A6 6 0 0 0 6.1 9.2 4.5 4.5 0 0 0 7 18z" />
          </svg>
          <svg viewBox="0 0 24 24" width={300} height={300} style={{position: 'absolute', left: 200, top: 0, ...pop(cross)}} fill="none" stroke="#e5484d" strokeWidth={2.2} strokeLinecap="round">
            <path d="M4 4l16 16" />
          </svg>
          <div style={{position: 'absolute', left: 300, top: interpolate(fileUp, [0, 1], [430, 210]), width: 100, height: 124, borderRadius: 14, background: 'linear-gradient(180deg,#9a7cf6,#6a3fe0)', display: 'grid', placeItems: 'center', fontWeight: 800, fontSize: 24}}>
            PDF
          </div>
          <div style={{position: 'absolute', left: 140, top: 560, width: 420, height: 18, borderRadius: 9, background: 'rgba(255,255,255,.85)'}} />
          <div style={{position: 'absolute', left: 0, right: 0, top: 600, textAlign: 'center', fontSize: 34, fontWeight: 700, color: '#7ee2ad', display: 'flex', justifyContent: 'center', gap: 10, alignItems: 'center', ...pop(cross)}}>
            <Check size={34} /> Stays on your Mac
          </div>
        </div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

// 7. Works with AI: a chat asks, FileCaddy answers with a result card.
export const WithAI: React.FC = () => {
  const ask = useSpringAt(4, 16);
  const think = useSpringAt(22, 16);
  const ans = useSpringAt(40, 15);
  const frame = useCurrentFrame();
  const dots = '•••'.slice(0, 1 + (Math.floor(frame / 6) % 3));
  return (
    <AbsoluteFill style={font}>
      <Backdrop />
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center'}}>
        <div style={{...glassCard, width: 1100, padding: 44, display: 'grid', gap: 26, background: 'rgba(24,28,32,.85)'}}>
          <div style={{display: 'flex', alignItems: 'center', gap: 12, fontSize: 24, opacity: 0.7, fontWeight: 600}}>AI chat · FileCaddy connected</div>
          <div style={{justifySelf: 'end', ...pop(ask), background: '#2e3440', padding: '20px 28px', borderRadius: 24, fontSize: 34}}>
            Make <b>Beach day.mov</b> fit Discord.
          </div>
          <div style={{opacity: think * (1 - ans), fontSize: 30}}>Using FileCaddy · Compress Video {dots}</div>
          <div style={{...pop(ans), marginTop: -60, display: 'flex', alignItems: 'center', gap: 24, background: 'rgba(255,255,255,.08)', border: '1.5px solid rgba(255,255,255,.18)', borderRadius: 22, padding: '22px 28px'}}>
            <AppIcon size={72} style={{filter: 'none'}} />
            <div style={{display: 'grid', gap: 4, flex: 1}}>
              <span style={{fontSize: 24, opacity: 0.7, fontWeight: 600}}>FileCaddy · Compress Video</span>
              <b style={{fontSize: 40}}>412 MB → 18.6 MB</b>
            </div>
            <FitsPill label="Fits Discord" p={ans} size={26} />
          </div>
        </div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

// 8. Pay once.
export const PayOnce: React.FC = () => {
  const a = useSpringAt(0, 14);
  const b = useSpringAt(48, 12);
  const c = useSpringAt(72, 18);
  const d = useSpringAt(92, 18);
  return (
    <AbsoluteFill style={font}>
      <Backdrop />
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', gap: 28}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 30, ...pop(a)}}>
          <AppIcon size={150} />
          <div style={{fontSize: 120, fontWeight: 800, letterSpacing: '-0.04em'}}>FileCaddy</div>
        </div>
        <div style={{...pop(b), fontSize: 88, fontWeight: 800, letterSpacing: '-0.03em'}}>
          Pay once. <span style={{color: brand.greenLight}}>{brand.price}.</span>
        </div>
        <div style={{...pop(c), fontSize: 36, color: 'rgba(255,255,255,.8)', fontWeight: 500}}>No subscription · Free 1.x updates · 7-day refund</div>
        <div style={{...pop(d), marginTop: 10, padding: '18px 40px', borderRadius: 999, background: '#fff', color: '#15181c', fontSize: 40, fontWeight: 800}}>{brand.site}</div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
