import React from 'react';
import {AbsoluteFill, interpolate, useCurrentFrame} from 'remotion';
import {FinderWindow} from './beatsA';
import {Course} from './course';
import {
  AppIcon,
  Beat,
  Bubble,
  Caddy,
  Chat,
  Check,
  Count,
  Cursor,
  DocIcon,
  ease,
  FolderIcon,
  glass,
  green,
  ink,
  Kind,
  lerp,
  Pill,
  Rich,
  Stage,
  sub,
  Tag,
  Title,
  useSp,
} from './kit';

const labels = {0: 'Hole 1', 3: 'Results'};

// ---------- 4 / 18 / 24. Course map ----------
export const MapToHole1: React.FC<{dur: number}> = ({dur}) => (
  <Beat dur={dur} inF={6} outF={6}>
    <Stage glow={0.6}>
      <Course dur={dur} from={-1.4} to={0} labels={labels} active={0} hold={6} />
    </Stage>
  </Beat>
);
export const MapToResults: React.FC<{dur: number}> = ({dur}) => (
  <Beat dur={dur} inF={6} outF={6}>
    <Stage glow={0.6}>
      <Course dur={dur} from={0} to={3} labels={labels} active={3} hold={6} />
    </Stage>
  </Beat>
);
export const MapHome: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  return (
    <Beat dur={dur} inF={8} out="fade" outF={10}>
      <Stage glow={0.6}>
        <Course dur={dur} from={3} to={8} labels={labels} active={frame > dur - 40 ? 8 : -1} hold={36} />
      </Stage>
    </Beat>
  );
};

// ---------- 13. Second plan ----------
export const B13: React.FC<{dur: number}> = ({dur}) => (
  <Beat dur={dur}>
    <Stage glow={0.9}>
      <Chat
        top={300}
        lines={[
          {who: 'caddy', text: 'Also, your desktop has **212** screenshots.', at: 6},
          {who: 'caddy', text: "Let's file them by date and give them **real names**.", at: 36},
          {who: 'maya', text: 'Wow, bit personal… but yes', at: 80},
        ]}
      />
    </Stage>
  </Beat>
);

// ---------- 14. One small change ----------
const folders: {name: string; count: number; tint: [string, string]}[] = [
  {name: 'Receipts', count: 48, tint: ['#7cc4ff', '#3b8ff0']},
  {name: 'Bills', count: 31, tint: ['#7cc4ff', '#3b8ff0']},
  {name: 'Memes', count: 67, tint: ['#7cc4ff', '#3b8ff0']},
  {name: 'Trips', count: 40, tint: ['#7cc4ff', '#3b8ff0']},
  {name: 'Work', count: 26, tint: ['#7cc4ff', '#3b8ff0']},
];

export const B14: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const renamed = lerp(frame, 84, 96);
  const hover = frame > 30;
  const cx = interpolate(lerp(frame, 10, 34), [0, 1], [1500, 800]);
  const cy = interpolate(lerp(frame, 10, 34), [0, 1], [900, 640]);
  return (
    <Beat dur={dur}>
      <Stage>
        <div style={{position: 'absolute', top: 420, left: 0, right: 0, display: 'flex', justifyContent: 'center', gap: 34}}>
          {folders.map((f, i) => {
            const p = useSp(2 + i * 4);
            const isBills = i === 1;
            const hi = isBills && hover;
            return (
              <div
                key={i}
                style={{
                  ...glass,
                  width: 260,
                  height: 300,
                  boxSizing: 'border-box',
                  display: 'flex',
                  flexDirection: 'column',
                  alignItems: 'center',
                  justifyContent: 'center',
                  gap: 18,
                  opacity: p,
                  transform: `translateY(${(1 - p) * 60 + (hi ? -14 : 0)}px) scale(${hi ? 1.05 : 1})`,
                  boxShadow: hi ? '0 30px 70px rgba(31,157,87,.28), 0 0 0 3px rgba(67,212,131,.7)' : glass.boxShadow,
                }}
              >
                <FolderIcon size={130} tint={f.tint} />
                <div style={{position: 'relative', height: 40, width: '100%', fontSize: 32, fontWeight: 750, textAlign: 'center'}}>
                  {isBills ? (
                    <>
                      <span style={{position: 'absolute', left: 0, right: 0, opacity: 1 - renamed, filter: `blur(${renamed * 8}px)`}}>Bills</span>
                      <span style={{position: 'absolute', left: 0, right: 0, opacity: renamed, filter: `blur(${(1 - renamed) * 8}px)`, color: green}}>Invoices</span>
                    </>
                  ) : (
                    f.name
                  )}
                </div>
                <div style={{fontSize: 22, color: sub}}>{f.count} files</div>
              </div>
            );
          })}
        </div>
        {frame < 70 && <Cursor x={cx} y={cy} />}
        <div style={{position: 'absolute', top: 170, right: 300}}>
          <Bubble line={{who: 'maya', text: 'Can we call it **Invoices**, not Bills?', at: 36}} size={32} />
        </div>
        <div style={{position: 'absolute', top: 820, left: 560}}>
          <Bubble line={{who: 'caddy', text: 'Sure.', at: 74}} size={32} label={false} />
        </div>
      </Stage>
    </Beat>
  );
};

// ---------- 15. Renamed ----------
const renames: {kind: Kind; from: string; to: string}[] = [
  {kind: 'png', from: 'Screenshot 2026-11-03 at 14.22.09.png', to: 'Invoice – Acme – Nov 2026.png'},
  {kind: 'png', from: 'Screenshot 2026-11-07 at 09.10.44.png', to: 'Boarding pass – Lisbon.png'},
  {kind: 'jpg', from: 'IMG_0042.jpg', to: 'Trip – Sintra – 01.jpg'},
  {kind: 'pdf', from: 'Scan 12.pdf', to: 'Lease – signed.pdf'},
  {kind: 'docx', from: 'Untitled 3.docx', to: 'Wedding speech – draft.docx'},
  {kind: 'pdf', from: 'download (4).pdf', to: 'Receipt – Apple Store.pdf'},
  {kind: 'png', from: 'Screenshot 2026-11-19 at 22.41.30.png', to: 'Meme – cat in a box.png'},
];

const Swap: React.FC<{from: string; to: string; at: number}> = ({from, to, at}) => {
  const frame = useCurrentFrame();
  const p = lerp(frame, at, at + 12);
  return (
    <span style={{position: 'relative', display: 'inline-block', width: 640, height: 30}}>
      <span style={{position: 'absolute', left: 0, top: 0, opacity: 1 - p, color: sub, filter: `blur(${p * 6}px)`, transform: `translateY(${-p * 10}px)`}}>{from}</span>
      <span style={{position: 'absolute', left: 0, top: 0, opacity: p, fontWeight: 650, filter: `blur(${(1 - p) * 6}px)`, transform: `translateY(${(1 - p) * 10}px)`}}>{to}</span>
    </span>
  );
};

export const B15: React.FC<{dur: number}> = ({dur}) => {
  const win = useSp(4, 16, 0.9);
  return (
    <Beat dur={dur}>
      <Stage>
        <Title text="Here's what I **renamed** for you." at={2} top={100} />
        <div style={{position: 'absolute', left: 960, top: 590, transform: `translate(-50%,-50%) perspective(1600px) rotateX(${(1 - win) * 25 + 6}deg) rotateY(8deg) scale(${0.85 + win * 0.15})`, opacity: win}}>
          <FinderWindow title="Desktop" width={1000} tagAt={30} rows={renames.map((r, i) => ({kind: r.kind, name: <Swap from={r.from} to={r.to} at={26 + i * 8} />, size: ''}))} />
        </div>
      </Stage>
    </Beat>
  );
};

// ---------- 16. Works with Claude ----------
export const B16: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const win = useSp(2, 16, 0.9);
  const user = useSp(14);
  const tool = useSp(46);
  const toolDone = lerp(frame, 66, 74);
  const reply = useSp(80);
  const spin = (frame * 12) % 360;
  return (
    <Beat dur={dur}>
      <Stage>
        <Title text="Works with **Claude** too. Ask in plain English." at={84} top={80} size={50} />
        <div style={{position: 'absolute', left: 960, top: 590, transform: `translate(-50%,-50%) perspective(1600px) rotateY(-8deg) scale(${0.85 + win * 0.15})`, opacity: win}}>
          <div style={{...glass, width: 1060, height: 640, borderRadius: 24, overflow: 'hidden', padding: 0, display: 'flex', flexDirection: 'column'}}>
            <div style={{height: 60, display: 'flex', alignItems: 'center', gap: 10, padding: '0 22px', borderBottom: '1px solid rgba(0,0,0,.06)', background: 'rgba(250,248,244,.9)'}}>
              {['#ff5f57', '#febc2e', '#28c840'].map((c) => (
                <span key={c} style={{width: 15, height: 15, borderRadius: 8, background: c}} />
              ))}
              <div style={{flex: 1, textAlign: 'center', fontSize: 22, fontWeight: 650, color: sub, marginRight: 70}}>Claude</div>
            </div>
            <div style={{flex: 1, padding: '36px 50px', display: 'flex', flexDirection: 'column', gap: 26, background: 'rgba(250,249,246,.8)'}}>
              <div style={{alignSelf: 'flex-end', opacity: user, transform: `translateY(${(1 - user) * 20}px)`, display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: 10}}>
                <div style={{...glass, borderRadius: 16, padding: '10px 16px', display: 'flex', alignItems: 'center', gap: 12, fontSize: 21}}>
                  <DocIcon kind="pdf" size={30} /> pitch-deck.pdf · 48 MB
                </div>
                <div style={{background: '#ebe7df', borderRadius: 20, padding: '16px 24px', fontSize: 30}}>Make this small enough for Gmail</div>
              </div>
              {frame >= 46 && (
                <div style={{opacity: tool, transform: `translateY(${(1 - tool) * 20}px)`, display: 'flex', alignItems: 'center', gap: 14, border: '1px solid rgba(0,0,0,.08)', borderRadius: 16, padding: '14px 20px', width: 'fit-content', background: '#fff'}}>
                  <AppIcon size={40} style={{filter: 'none'}} />
                  <div style={{fontSize: 24, fontWeight: 650}}>FileCaddy · Compress PDF</div>
                  {toolDone < 1 ? (
                    <svg width="28" height="28" viewBox="0 0 24 24" style={{transform: `rotate(${spin}deg)`}}>
                      <circle cx="12" cy="12" r="9" fill="none" stroke="#ddd" strokeWidth="3" />
                      <path d="M12 3a9 9 0 0 1 9 9" fill="none" stroke={green} strokeWidth="3" strokeLinecap="round" />
                    </svg>
                  ) : (
                    <Check size={28} />
                  )}
                </div>
              )}
              {frame >= 80 && (
                <div style={{opacity: reply, transform: `translateY(${(1 - reply) * 20}px)`, fontSize: 30, lineHeight: 1.45, maxWidth: 820}}>
                  <Rich text="Done. It's **3.9 MB** now, ready to attach." />
                  <div style={{...glass, marginTop: 16, borderRadius: 16, padding: '10px 16px', display: 'inline-flex', alignItems: 'center', gap: 12, fontSize: 21}}>
                    <DocIcon kind="pdf" size={30} /> pitch-deck.pdf · 3.9 MB
                  </div>
                </div>
              )}
            </div>
          </div>
        </div>
      </Stage>
    </Beat>
  );
};

// ---------- 17. Batch ----------
const queue: Kind[] = ['heic', 'heic', 'mov', 'pdf', 'heic', 'png', 'mov', 'pdf', 'jpg', 'heic', 'docx', 'mp4', 'heic', 'pdf'];
export const B17: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const scroll = interpolate(frame, [0, dur], [0, -560]);
  return (
    <Beat dur={dur}>
      <Stage>
        <div style={{position: 'absolute', left: 300, top: 250, width: 640, height: 600, overflow: 'hidden', maskImage: 'linear-gradient(180deg,transparent,#000 18%,#000 82%,transparent)'}}>
          <div style={{transform: `translateY(${scroll + 120}px)`, display: 'flex', flexDirection: 'column', gap: 16}}>
            {queue.map((k, i) => {
              const done = ease((frame - 6 - i * 5) / 6);
              return (
                <div key={i} style={{...glass, borderRadius: 20, padding: '14px 22px', display: 'flex', alignItems: 'center', gap: 16}}>
                  <DocIcon kind={k} size={36} />
                  <div style={{fontSize: 24, fontWeight: 600, flex: 1}}>file-{String(101 + i * 7).padStart(3, '0')}.{k === 'heic' ? 'HEIC' : k}</div>
                  <Check size={30} p={done} />
                </div>
              );
            })}
          </div>
        </div>
        <div style={{position: 'absolute', left: 1040, top: 380}}>
          <div style={{fontSize: 110, fontWeight: 800, letterSpacing: -4, whiteSpace: 'nowrap'}}>
            <Count from={0} to={312} at={4} dur={dur - 26} style={{color: green}} />
            <span style={{color: ink}}> of 312</span>
          </div>
          <div style={{fontSize: 44, fontWeight: 650, marginTop: 6}}>done. Before your coffee.</div>
        </div>
      </Stage>
    </Beat>
  );
};

// ---------- 19. Flag ----------
export const B19: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const w = (y: number) => Math.sin(frame / 4 + y / 30) * 18;
  const pts: string[] = [];
  for (let x = 0; x <= 300; x += 15) pts.push(`${x} ${w(x) * (x / 300)}`);
  const top = pts.join(' L');
  const bottom = pts
    .slice()
    .reverse()
    .map((p) => {
      const [x, y] = p.split(' ').map(Number);
      return `${x} ${y + 190}`;
    })
    .join(' L');
  return (
    <Beat dur={dur} inF={6} outF={8}>
      <Stage glow={1.1}>
        <svg width="900" height="760" viewBox="-300 -120 900 760" style={{position: 'absolute', left: 960 - 450, top: 90}}>
          <ellipse cx="0" cy="560" rx="300" ry="60" fill="rgba(67,212,131,.35)" />
          <ellipse cx="0" cy="560" rx="38" ry="10" fill="#1d2a22" />
          <line x1="0" y1="560" x2="0" y2="-60" stroke="#7a817c" strokeWidth="10" strokeLinecap="round" />
          <path d={`M0 -50 L${top} L${bottom} Z`} transform="translate(0,-50)" fill={green} />
          <path d={`M0 -50 L${top} L${bottom} Z`} transform="translate(0,-50)" fill="url(#shade)" opacity="0.35" />
          <defs>
            <linearGradient id="shade" x1="0" y1="0" x2="1" y2="0">
              <stop offset="0" stopColor="#000" stopOpacity="0" />
              <stop offset="0.5" stopColor="#000" stopOpacity="0.3" />
              <stop offset="1" stopColor="#000" stopOpacity="0" />
            </linearGradient>
          </defs>
        </svg>
        <div style={{position: 'absolute', left: 0, right: 0, top: 800, display: 'flex', justifyContent: 'center'}}>
          <Pill style={{fontSize: 34, padding: '16px 34px'}}>Hole 1 results are in.</Pill>
        </div>
      </Stage>
    </Beat>
  );
};

// ---------- 20. Results ----------
const results = [
  {label: 'Free space', from: 12, to: 34, unit: ' GB', h: 0.86},
  {label: 'Files tidied', from: 0, to: 2431, unit: '', h: 0.7},
  {label: 'Emails bounced', from: 0, to: 0, unit: '', h: 0.04},
  {label: 'Time saved', from: 0, to: 200, unit: 'min', h: 0.6},
];
export const B20: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  return (
    <Beat dur={dur}>
      <Stage gx={60}>
        <div style={{position: 'absolute', left: 240, top: 250, ...glass, width: 520, padding: 34, boxSizing: 'border-box'}}>
          <div style={{display: 'flex', alignItems: 'center', gap: 16}}>
            <FolderIcon size={80} />
            <div>
              <div style={{fontSize: 32, fontWeight: 750}}>Downloads</div>
              <div style={{fontSize: 22, color: sub}}>Hole 1 · 2,431 files</div>
            </div>
          </div>
          <div style={{marginTop: 30, fontSize: 24, color: sub}}>Disk</div>
          <div style={{height: 26, borderRadius: 13, background: 'rgba(0,0,0,.07)', marginTop: 10, overflow: 'hidden'}}>
            <div style={{height: '100%', width: `${interpolate(lerp(frame, 10, 50), [0, 1], [96, 74])}%`, background: 'linear-gradient(90deg,#f0784a,#1f9d57)'}} />
          </div>
          <div style={{fontSize: 26, fontWeight: 700, marginTop: 14, fontVariantNumeric: 'tabular-nums'}}>
            <Count from={12} to={34} at={10} dur={40} suffix=" GB free" />
          </div>
        </div>
        <div style={{position: 'absolute', left: 860, top: 120}}>
          <div style={{fontSize: 60, fontWeight: 800, letterSpacing: -1.5}}>
            <Rich text="That's a **hole in one**." />
          </div>
          <div style={{fontSize: 26, color: sub, marginTop: 6}}>Same quality. Nothing left your Mac.</div>
        </div>
        <div style={{position: 'absolute', left: 880, top: 330, width: 840, height: 520, display: 'flex', alignItems: 'flex-end', gap: 50}}>
          {results.map((r, i) => {
            const p = lerp(frame, 14 + i * 6, 50 + i * 6);
            const v = r.from + (r.to - r.from) * p;
            const text = r.unit === 'min' ? `${Math.floor(v / 60)} h ${String(Math.round(v % 60)).padStart(2, '0')} min` : `${Math.round(v).toLocaleString('en-US')}${r.unit}`;
            return (
              <div key={i} style={{flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 12, height: '100%', justifyContent: 'flex-end'}}>
                <div style={{fontSize: 34, fontWeight: 800, color: i === 2 ? ink : green, fontVariantNumeric: 'tabular-nums', whiteSpace: 'nowrap'}}>{text}</div>
                <div style={{width: '100%', height: `${r.h * 78 * p + 2}%`, borderRadius: 16, background: i === 2 ? '#d8d3c8' : 'linear-gradient(180deg,#43d483,#1f9d57)', boxShadow: '0 20px 40px rgba(31,157,87,.22)'}} />
                <div style={{fontSize: 22, color: sub, fontWeight: 600, whiteSpace: 'nowrap'}}>{r.label}</div>
              </div>
            );
          })}
        </div>
      </Stage>
    </Beat>
  );
};

// ---------- 21. Every size ----------
const MayaLogo: React.FC<{size: number}> = ({size}) => (
  <div style={{width: size, height: size, borderRadius: size * 0.225, background: 'linear-gradient(160deg,#ffb36b,#f0566b)', display: 'grid', placeItems: 'center', boxShadow: `0 ${size * 0.08}px ${size * 0.16}px rgba(200,80,60,.3), inset 0 1px 0 rgba(255,255,255,.4)`, flexShrink: 0}}>
    <svg width={size * 0.56} height={size * 0.56} viewBox="0 0 24 24">
      <path d="M4 19V6l8 8 8-8v13" fill="none" stroke="#fff" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  </div>
);
const sizes = [1024, 512, 256, 128, 32, 16];
export const B21: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  return (
    <Beat dur={dur}>
      <Stage>
        <div style={{position: 'absolute', top: 110, left: 260, display: 'flex', flexDirection: 'column', gap: 22}}>
          <Bubble line={{who: 'caddy', text: "For hole 2, let's make your new logo in **every size**.", at: 4}} size={32} />
          <Bubble line={{who: 'caddy', text: "And don't worry, I know Apple's icon rules 👌", at: 38}} size={32} label={false} />
        </div>
        <div style={{position: 'absolute', left: 0, right: 0, top: 560, display: 'flex', justifyContent: 'center', alignItems: 'flex-end', gap: 54}}>
          {sizes.map((s, i) => {
            const p = useSp(46 + i * 5);
            const px = [220, 180, 140, 104, 60, 36][i];
            return (
              <div key={i} style={{display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 18, opacity: p, transform: `translateY(${(1 - p) * 60}px) rotate(${(1 - p) * (i - 2.5) * 8}deg)`}}>
                <MayaLogo size={px} />
                <Tag style={{fontSize: 21, padding: '8px 16px', fontVariantNumeric: 'tabular-nums'}}>
                  {s}×{s}
                </Tag>
              </div>
            );
          })}
        </div>
      </Stage>
    </Beat>
  );
};

// ---------- 22. Proactive tips ----------
const Short: React.FC<{i: number; at: number}> = ({i, at}) => {
  const p = useSp(at + i * 5);
  const caps = ['we quit our jobs', 'and moved to Lisbon', 'best call we made'];
  return (
    <div style={{width: 230, height: 410, borderRadius: 26, overflow: 'hidden', position: 'relative', background: ['linear-gradient(160deg,#ff9a6b,#7b4ae2)', 'linear-gradient(160deg,#6bd3ff,#2d58e0)', 'linear-gradient(160deg,#ffd36b,#e2508f)'][i], boxShadow: '0 30px 60px rgba(40,40,60,.25)', opacity: p, transform: `translateY(${(1 - p) * 80}px) rotate(${(i - 1) * 6 * p}deg)`}}>
      <svg width="230" height="410" viewBox="0 0 100 178" style={{position: 'absolute', inset: 0}}>
        <circle cx="50" cy="70" r="20" fill="rgba(255,255,255,.85)" />
        <path d="M14 178 q4 -66 36 -66 q32 0 36 66z" fill="rgba(255,255,255,.7)" />
      </svg>
      <div style={{position: 'absolute', left: 12, right: 12, bottom: 70, textAlign: 'center', color: '#fff', fontWeight: 800, fontSize: 24, textShadow: '0 2px 6px rgba(0,0,0,.5)'}}>{caps[i]}</div>
    </div>
  );
};

export const B22: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const part = frame < 100 ? 0 : frame < 200 ? 1 : 2;
  const local = frame - part * 100;
  const pin = ease(local / 10);
  const pout = part < 2 ? ease((local - 90) / 10) : 0;
  const vis: React.CSSProperties = {opacity: pin * (1 - pout), filter: pin < 1 || pout > 0 ? `blur(${(1 - pin) * 10 + pout * 10}px)` : undefined};
  return (
    <Beat dur={dur}>
      <Stage gx={62}>
        {part === 0 && (
          <AbsoluteFill style={vis}>
            <div style={{position: 'absolute', left: 160, top: 300, width: 720, display: 'flex', flexDirection: 'column', gap: 24}}>
              <Bubble line={{who: 'caddy', text: 'Your podcast clip is **taking off**.', at: 2}} size={32} />
              <Bubble line={{who: 'caddy', text: "Let's cut it into **Shorts** with subtitles.", at: 40}} size={32} label={false} />
            </div>
            <div style={{position: 'absolute', left: 1000, top: 210, ...glass, padding: 18, width: 520, transform: `scale(${1 - lerp(frame, 44, 56) * 0.25}) translateY(${-lerp(frame, 44, 56) * 120}px)`, opacity: 1 - lerp(frame, 50, 60) * 0.6}}>
              <div style={{height: 280, borderRadius: 16, background: 'linear-gradient(135deg,#ff9a6b,#7b4ae2)'}} />
              <div style={{display: 'flex', alignItems: 'center', gap: 12, marginTop: 14}}>
                <DocIcon kind="mp4" size={36} />
                <div style={{fontSize: 24, fontWeight: 650, flex: 1}}>podcast-ep4.mp4</div>
                <div style={{fontSize: 26, fontWeight: 800, color: green, whiteSpace: 'nowrap'}}>
                  <Count from={96} to={122} at={6} dur={34} suffix="K views" />
                </div>
              </div>
            </div>
            {frame >= 50 && (
              <div style={{position: 'absolute', left: 1000, top: 480, display: 'flex', gap: 22}}>
                {[0, 1, 2].map((i) => (
                  <Short key={i} i={i} at={50} />
                ))}
              </div>
            )}
          </AbsoluteFill>
        )}
        {part === 1 && (
          <AbsoluteFill style={vis}>
            <div style={{position: 'absolute', left: 160, top: 300, width: 720, display: 'flex', flexDirection: 'column', gap: 24}}>
              <Bubble line={{who: 'caddy', text: 'Btw, the client just sent a **200-page** PDF.', at: 102}} size={32} />
              <Bubble line={{who: 'caddy', text: 'I already **made it searchable**.', at: 140}} size={32} label={false} />
            </div>
            <div style={{position: 'absolute', left: 1080, top: 250}}>
              {[3, 2, 1, 0].map((k) => (
                <div key={k} style={{position: 'absolute', left: k * 18, top: k * 18, width: 440, height: 560, background: '#fff', borderRadius: 14, border: '1px solid #e3e0d9', boxShadow: '0 20px 40px rgba(40,40,40,.12)', padding: 34, boxSizing: 'border-box'}}>
                  {k === 0 &&
                    [92, 80, 95, 60, 88, 90, 74, 96, 82, 70, 90].map((w, i) => (
                      <div key={i} style={{height: 12, width: `${w}%`, borderRadius: 4, marginBottom: 20, background: i === 4 && frame > 160 ? 'rgba(255,205,60,.85)' : '#dedbd4'}} />
                    ))}
                </div>
              ))}
              <div style={{position: 'absolute', left: -120, top: 600, ...glass, borderRadius: 999, padding: '14px 26px', display: 'flex', alignItems: 'center', gap: 14, fontSize: 26, opacity: lerp(frame, 146, 156)}}>
                <svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke={ink} strokeWidth="2.6" strokeLinecap="round">
                  <circle cx="10.5" cy="10.5" r="6.5" />
                  <path d="M15.5 15.5L21 21" />
                </svg>
                <span style={{fontWeight: 650}}>{'termination'.slice(0, Math.max(0, Math.floor((frame - 148) / 1.5)))}</span>
                <span style={{color: green, fontWeight: 700, marginLeft: 10, opacity: lerp(frame, 168, 174), whiteSpace: 'nowrap'}}>Found on 3 pages</span>
              </div>
            </div>
          </AbsoluteFill>
        )}
        {part === 2 && (
          <AbsoluteFill style={{...vis, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <Bubble line={{who: 'caddy', text: 'Ready for **hole 2**?!', at: 204}} size={52} />
          </AbsoluteFill>
        )}
      </Stage>
    </Beat>
  );
};

// ---------- 23. Teeing up ----------
export const B23: React.FC<{dur: number}> = ({dur}) => (
  <Beat dur={dur}>
    <Stage glow={1.2} gy={44}>
      <Caddy
        texts={[
          {at: 0, text: 'CADDY'},
          {at: 30, text: 'TEEING UP'},
          {at: 74, text: 'READY'},
        ]}
        size={300}
        style={{position: 'absolute', left: 960, top: 200, transform: 'translateX(-50%)'}}
      />
    </Stage>
  </Beat>
);

// ---------- End card ----------
export const EndCard: React.FC<{dur: number}> = ({dur}) => {
  const icon = useSp(4, 14, 0.8);
  const frame = useCurrentFrame();
  return (
    <Beat dur={dur} out="none">
      <Stage glow={1.1} gy={42}>
        <div style={{position: 'absolute', left: 0, right: 0, top: 210, display: 'flex', flexDirection: 'column', alignItems: 'center'}}>
          <div style={{transform: `scale(${0.6 + icon * 0.4})`, opacity: icon}}>
            <AppIcon size={260} />
          </div>
          <div style={{fontSize: 96, fontWeight: 800, letterSpacing: -3, marginTop: 20, opacity: lerp(frame, 10, 22)}}>FileCaddy</div>
          <div style={{fontSize: 40, color: sub, fontWeight: 550, marginTop: 6, opacity: lerp(frame, 18, 30)}}>Every file job, done on your Mac.</div>
          <div style={{marginTop: 40, opacity: lerp(frame, 26, 38)}}>
            <Pill style={{fontSize: 32, padding: '14px 30px'}}>filecaddy.app</Pill>
          </div>
        </div>
      </Stage>
    </Beat>
  );
};

