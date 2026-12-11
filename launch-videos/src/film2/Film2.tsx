import React from 'react';
import {AbsoluteFill, Audio, Easing, Img, interpolate, Sequence, spring, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {brand} from '../brand';
import {Cat, cats, ToolIcon, wall} from '../explainer/icons';
import {clamp, FileTile, green, ink, Kind, MenuBar, sub, Wallpaper} from '../tools/ui';
import {vo} from './vo';

// FileCaddy launch film in the shape of the Toolbox for Mac film: a narrated story on an old
// computer, the reveal, a fast spoken list of 20 tools beside a MacBook, a joke card, a privacy
// line and an end card. Voice: Emma (ElevenLabs), music: vidIQ Lyria.

const FPS = 30;
export const FILM2_FRAMES = 2700;
const f = (s: number) => Math.round(s * FPS);

// When each voice line starts (seconds into the film).
const AT = [0.4, 5.9, 10.7, 19.7, 22.3, 25.0, 32.3, 37.9, 45.1, 53.2, 61.0, 65.8, 70.6];
const wordAt = (line: number, word: number) => AT[line] + vo[line].words[word][1];

// Sections (seconds).
const STORY_END = 24.7;
const LIST_END = 60.6;
const JOKE_END = 65.5;
const PRIVACY_END = 70.4;

// The old computer's screen inside the opening photo, as fractions of the 1920x1080 frame.
const CRT = {x: 0.372, y: 0.162, w: 0.271, h: 0.333};

const useSp = (at: number, damping = 14) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: frame - at, fps, config: {damping, mass: 0.7}});
};

// ---------- Subtitles that build word by word on a black band (story only) ----------

const Subtitles: React.FC<{lines: number[]}> = ({lines}) => {
  const frame = useCurrentFrame();
  const t = frame / FPS;
  // Show the line that is being spoken (or was last spoken) only.
  const current = [...lines].reverse().find((l) => t >= AT[l] - 0.1);
  if (current === undefined) return null;
  const end = AT[current] + vo[current].dur + 0.6;
  const fade = interpolate(t, [end, end + 0.25], [1, 0], clamp);
  return (
    <div style={{position: 'absolute', left: 0, right: 0, bottom: 0, height: 150, background: '#000', display: 'grid', placeItems: 'center'}}>
      <div style={{fontSize: 36, fontWeight: 500, color: '#fff', opacity: fade, letterSpacing: '-0.01em', maxWidth: 1500, textAlign: 'center'}}>
        {vo[current].words.map(([w, s], i) => {
          const o = interpolate(t, [AT[current] + s - 0.05, AT[current] + s + 0.15], [0, 1], clamp);
          return (
            <span key={i} style={{opacity: o}}>
              {w}{' '}
            </span>
          );
        })}
      </div>
    </div>
  );
};

// ---------- 1. The story ----------

const RetroWin: React.FC<{title: string; children: React.ReactNode; style?: React.CSSProperties}> = ({title, children, style}) => (
  <div style={{position: 'absolute', background: '#e8e8e8', border: '2px solid #222', boxShadow: '4px 4px 0 rgba(0,0,0,.35)', fontFamily: 'Chicago, Geneva, Inter, sans-serif', color: '#111', ...style}}>
    <div style={{height: 22, borderBottom: '2px solid #222', background: 'repeating-linear-gradient(0deg,#fff 0 2px,#bbb 2px 3px)', display: 'grid', placeItems: 'center'}}>
      <span style={{background: '#e8e8e8', padding: '0 8px', fontSize: 14, fontWeight: 700}}>{title}</span>
    </div>
    {children}
  </div>
);

const WebWin: React.FC<{at: number; x: number; y: number; w: number; url: string; children: React.ReactNode; accent?: string}> = ({at, x, y, w, url, children}) => {
  const p = useSp(at, 13);
  const frame = useCurrentFrame();
  const out = interpolate(frame, [f(19.9), f(20.6)], [0, 1], {...clamp, easing: Easing.in(Easing.cubic)});
  if (frame < at) return null;
  return (
    <div style={{position: 'absolute', left: x, top: y, width: w, borderRadius: 14, overflow: 'hidden', background: '#fff', boxShadow: '0 20px 50px rgba(0,0,0,.35)', transform: `translateY(${(1 - p) * 40 + out * 700}px) scale(${0.85 + p * 0.15})`, opacity: Math.min(1, p * 1.5) * (1 - out)}}>
      <div style={{height: 36, background: '#eceff3', display: 'flex', alignItems: 'center', gap: 7, padding: '0 12px'}}>
        {['#ff5f57', '#febc2e', '#28c840'].map((c) => <i key={c} style={{width: 11, height: 11, borderRadius: 6, background: c, display: 'block'}} />)}
        <div style={{marginLeft: 10, flex: 1, height: 22, borderRadius: 6, background: '#fff', fontSize: 13, color: '#6b7280', display: 'flex', alignItems: 'center', padding: '0 10px'}}>{url}</div>
      </div>
      <div style={{padding: 22, color: ink}}>{children}</div>
    </div>
  );
};

const Btn: React.FC<{children: React.ReactNode; bg?: string}> = ({children, bg = '#ff3b6b'}) => (
  <div style={{display: 'inline-block', padding: '12px 22px', borderRadius: 10, background: bg, color: '#fff', fontWeight: 800, fontSize: 22}}>{children}</div>
);

// What plays on the old screen. Drawn at 1000x740 and scaled into the CRT.
const CrtContent: React.FC = () => {
  const frame = useCurrentFrame();
  const t = frame / FPS;
  const retro = interpolate(t, [AT[1], AT[1] + 0.3, AT[2] - 0.3, AT[2]], [0, 1, 1, 0], clamp);
  const cropped = t > wordAt(1, 4);
  const saved = t > wordAt(1, 7);
  const upload = interpolate(t, [wordAt(2, 8), wordAt(2, 8) + 3], [0.05, 0.37], clamp);
  return (
    <AbsoluteFill style={{background: 'radial-gradient(circle at 50% 45%,#effff9 0%,#bff0de 60%,#8fd8c2 100%)', overflow: 'hidden', fontFamily: brand.font}}>
      {retro > 0 && (
        <div style={{opacity: retro}}>
          <RetroWin title="holiday.pict" style={{left: 220, top: 130, width: 560}}>
            <div style={{height: 380, margin: 16, background: 'linear-gradient(180deg,#7cc6ff 0%,#bfe6ff 45%,#f2d48a 46%,#e8b75e 100%)', border: '2px solid #222', position: 'relative', overflow: 'hidden'}}>
              <div style={{position: 'absolute', left: 340, top: 60, width: 90, height: 90, borderRadius: 45, background: '#ffd84a'}} />
              {cropped && <div style={{position: 'absolute', inset: 30, border: '3px dashed #111'}} />}
            </div>
            <div style={{padding: '0 16px 14px', fontSize: 20, fontWeight: 700}}>{saved ? '✓ Saved to Hard Disk' : cropped ? 'Crop…' : 'Opened.'}</div>
          </RetroWin>
        </div>
      )}
      <WebWin at={f(wordAt(2, 7))} x={60} y={70} w={620} url="free-file-converter-online.net">
        <b style={{fontSize: 30}}>Convert your file</b>
        <div style={{marginTop: 14, height: 120, borderRadius: 12, border: '3px dashed #c3c9d2', display: 'grid', placeItems: 'center', fontSize: 22, color: sub}}>Drop file here (max 25 MB)</div>
      </WebWin>
      <WebWin at={f(wordAt(2, 8))} x={330} y={150} w={600} url="upload.compress-it-now.io">
        <b style={{fontSize: 26}}>Uploading clip.mp4…</b>
        <div style={{marginTop: 14, height: 16, borderRadius: 8, background: '#e5e7eb', overflow: 'hidden'}}><div style={{width: `${upload * 100}%`, height: '100%', background: '#3b82f6'}} /></div>
        <div style={{marginTop: 10, fontSize: 20, color: sub, fontVariantNumeric: 'tabular-nums'}}>{Math.round(upload * 100)}% · 14 min left</div>
      </WebWin>
      <WebWin at={f(wordAt(2, 10))} x={110} y={300} w={520} url="pdf-tools-free.co/queue">
        <div style={{fontSize: 22, color: sub}}>Free users wait in line</div>
        <b style={{fontSize: 44}}>You are #48 in queue</b>
      </WebWin>
      <WebWin at={f(wordAt(2, 13))} x={470} y={330} w={480} url="convertr.app/signup">
        <b style={{fontSize: 30}}>Sign up to download</b>
        <div style={{marginTop: 14, display: 'grid', gap: 10}}>
          <div style={{height: 40, borderRadius: 8, border: '2px solid #d1d5db'}} />
          <Btn bg="#111">Create free account</Btn>
        </div>
      </WebWin>
      <WebWin at={f(wordAt(2, 16))} x={240} y={420} w={560} url="bg-eraser.ai/pricing">
        <div style={{display: 'flex', gap: 18, alignItems: 'center'}}>
          <div style={{width: 150, height: 110, borderRadius: 10, background: 'linear-gradient(135deg,#f9a8d4,#fcd34d)', display: 'grid', placeItems: 'center', fontWeight: 900, fontSize: 18, color: 'rgba(255,255,255,.85)', transform: 'rotate(-0deg)'}}>WATERMARK</div>
          <div>
            <b style={{fontSize: 28}}>Upgrade to Pro</b>
            <div style={{fontSize: 20, color: sub, margin: '6px 0 10px'}}>$9.99 / month</div>
            <Btn>Remove watermark</Btn>
          </div>
        </div>
      </WebWin>
    </AbsoluteFill>
  );
};

const Story: React.FC = () => {
  const frame = useCurrentFrame();
  const t = frame / FPS;
  // Slow push-in towards the screen, then a fast dive into it while "And we all just got used to it." ends.
  const slow = interpolate(t, [0, 19.5], [1, 1.45], clamp);
  const dive = interpolate(t, [20.6, 22.4], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const crtScale = 1 / CRT.w; // scale that makes the CRT fill the frame width
  const scale = slow * (1 + dive * (crtScale / slow - 1));
  const cx = (CRT.x + CRT.w / 2) * 1920;
  const cy = (CRT.y + CRT.h / 2) * 1080;
  const icon = interpolate(t, [wordAt(4, 3) - 0.2, wordAt(4, 3) + 0.4], [0, 1], clamp);
  const fadeIn = interpolate(frame, [0, 18], [0, 1], clamp);
  return (
    <AbsoluteFill style={{background: '#000'}}>
      <AbsoluteFill style={{transformOrigin: `${cx}px ${cy}px`, transform: `scale(${scale})`, opacity: fadeIn}}>
        <Img src={staticFile('film2/desk.png')} style={{width: 1920, height: 1080, objectFit: 'cover'}} />
        <div style={{position: 'absolute', left: CRT.x * 1920, top: CRT.y * 1080, width: CRT.w * 1920, height: CRT.h * 1080, overflow: 'hidden', borderRadius: 18, boxShadow: '0 0 40px rgba(170,255,225,.45)', opacity: interpolate(t, [3.2, 4.4], [0, 1], clamp)}}>
          <div style={{width: 1000, height: 740, transformOrigin: '0 0', transform: `scale(${(CRT.w * 1920) / 1000}, ${(CRT.h * 1080) / 740})`}}>
            <CrtContent />
          </div>
        </div>
      </AbsoluteFill>
      {/* the FileCaddy icon on the glowing screen */}
      <AbsoluteFill style={{display: 'grid', placeItems: 'center', opacity: icon}}>
        <Img src={staticFile('brand/icon.svg')} style={{width: 220, height: 220, borderRadius: 50, transform: `scale(${0.85 + icon * 0.15})`, filter: 'drop-shadow(0 20px 40px rgba(0,80,60,.25))'}} />
      </AbsoluteFill>
      <Subtitles lines={[0, 1, 2, 3, 4]} />
    </AbsoluteFill>
  );
};

// ---------- The MacBook ----------

const Laptop: React.FC<{scale: number; x: number; y: number; children: React.ReactNode}> = ({scale, x, y, children}) => (
  <div style={{position: 'absolute', left: x, top: y, width: 1920 + 72, transformOrigin: '0 0', transform: `scale(${scale})`}}>
    <div style={{background: '#0c0c0e', borderRadius: '44px 44px 10px 10px', padding: '40px 36px 46px', boxShadow: '0 0 0 3px #3a3b40, 0 50px 120px rgba(30,40,60,.28)'}}>
      <div style={{position: 'relative', width: 1920, height: 1080, borderRadius: 14, overflow: 'hidden'}}>
        <Wallpaper t={0} />
        <AbsoluteFill>{children}</AbsoluteFill>
        <MenuBar />
      </div>
    </div>
    <div style={{position: 'relative', margin: '0 -150px', height: 46, background: 'linear-gradient(180deg,#d9dade 0%,#b9bbc1 60%,#8f9197 100%)', borderRadius: '6px 6px 40px 40px', boxShadow: '0 30px 60px rgba(30,40,60,.25)'}}>
      <div style={{position: 'absolute', top: 0, left: '50%', width: 340, marginLeft: -170, height: 16, background: 'linear-gradient(180deg,#a7a9ae,#c6c8cd)', borderRadius: '0 0 18px 18px'}} />
    </div>
  </div>
);

// FileCaddy's Home: a grid of tool tiles in a glassy window.
const Home: React.FC = () => (
  <div style={{position: 'absolute', left: 240, top: 110, width: 1440, height: 860, borderRadius: 26, background: 'rgba(24,34,44,.72)', backdropFilter: 'blur(30px)', boxShadow: '0 40px 100px rgba(0,0,0,.45)', padding: 44, boxSizing: 'border-box', color: '#fff', fontFamily: brand.font}}>
    <div style={{display: 'flex', alignItems: 'center', gap: 16}}>
      <Img src={staticFile('brand/icon.svg')} style={{width: 56, height: 56, borderRadius: 14}} />
      <b style={{fontSize: 40, letterSpacing: '-0.02em'}}>Every file tool, right on your Mac.</b>
    </div>
    <div style={{display: 'grid', gridTemplateColumns: 'repeat(8, 1fr)', gap: 26, marginTop: 44}}>
      {[...wall, ...wall].slice(0, 32).map((w, i) => (
        <div key={i} style={{display: 'grid', justifyItems: 'center'}}>
          <ToolIcon cat={w.cat} glyph={w.glyph} size={110} />
        </div>
      ))}
    </div>
  </div>
);

type ToolSpec = {name: string; cat: Cat; glyph: string; from: [Kind, string]; to: [Kind, string]; note: string; at: number};

const tools: ToolSpec[] = [
  {name: 'Compress Video', cat: 'video', glyph: 'shrink', from: ['mp4', 'trip.mov · 1.2 GB'], to: ['mp4', 'trip.mp4 · 96 MB'], note: '92% smaller', at: wordAt(5, 7)},
  {name: 'Trim Video', cat: 'video', glyph: 'scissors', from: ['mp4', 'standup.mp4 · 14:02'], to: ['mp4', 'standup-cut.mp4 · 0:45'], note: 'Cut to the good bit', at: wordAt(5, 9)},
  {name: 'Make Vertical', cat: 'video', glyph: 'vertical', from: ['mp4', 'talk.mp4 · 16:9'], to: ['mp4', 'talk-reel.mp4 · 9:16'], note: 'Ready for Reels', at: wordAt(5, 11)},
  {name: 'Video to GIF', cat: 'video', glyph: 'gif', from: ['mp4', 'cat.mp4'], to: ['gif', 'cat.gif · 2.1 MB'], note: 'Meme secured', at: wordAt(5, 14)},
  {name: 'Extract Audio', cat: 'audio', glyph: 'wave', from: ['mp4', 'podcast.mp4'], to: ['mp3', 'podcast.mp3'], note: 'Audio only', at: wordAt(6, 0)},
  {name: 'Vocal Remover', cat: 'audio', glyph: 'mic', from: ['mp3', 'song.mp3'], to: ['mp3', 'song-karaoke.mp3'], note: 'Vocals gone', at: wordAt(6, 4)},
  {name: 'Transcribe', cat: 'audio', glyph: 'transcript', from: ['mp3', 'meeting.m4a'], to: ['doc', 'meeting.txt'], note: 'On-device, offline', at: wordAt(6, 10)},
  {name: 'Add Subtitles', cat: 'audio', glyph: 'subtitles', from: ['mp4', 'vlog.mp4'], to: ['mp4', 'vlog-subs.mp4'], note: 'Burned-in captions', at: wordAt(6, 12)},
  {name: 'Remove Background', cat: 'images', glyph: 'wand', from: ['jpg', 'portrait.jpg'], to: ['png', 'portrait.png'], note: 'Transparent PNG', at: wordAt(7, 0)},
  {name: 'HEIC to JPG', cat: 'images', glyph: 'photo', from: ['heic', 'IMG_4821.HEIC'], to: ['jpg', 'IMG_4821.jpg'], note: '48 photos converted', at: wordAt(7, 2)},
  {name: 'Upscale Image', cat: 'images', glyph: 'resize', from: ['jpg', 'logo.jpg · 300 px'], to: ['png', 'logo.png · 1200 px'], note: '4x sharper', at: wordAt(7, 6)},
  {name: 'Crop & Resize', cat: 'images', glyph: 'crop', from: ['jpg', 'banner.jpg'], to: ['jpg', 'banner-1500x500.jpg'], note: 'Exact size', at: wordAt(7, 9)},
  {name: 'Compress PDF', cat: 'pdf', glyph: 'shrink', from: ['pdf', 'lease-scan.pdf · 24 MB'], to: ['pdf', 'lease-scan.pdf · 2.4 MB'], note: '90% smaller', at: wordAt(8, 0)},
  {name: 'Merge PDFs', cat: 'pdf', glyph: 'merge', from: ['pdf', '5 files'], to: ['pdf', 'all-in-one.pdf'], note: 'One file', at: wordAt(8, 2)},
  {name: 'PDF to Word', cat: 'pdf', glyph: 'doc', from: ['pdf', 'contract.pdf'], to: ['doc', 'contract.docx'], note: 'Editable again', at: wordAt(8, 4)},
  {name: 'Sign PDF', cat: 'pdf', glyph: 'sign', from: ['pdf', 'offer-letter.pdf'], to: ['pdf', 'offer-letter-signed.pdf'], note: 'Signed', at: wordAt(8, 8)},
  {name: 'Text from Image', cat: 'pdf', glyph: 'ocr', from: ['jpg', 'whiteboard.jpg'], to: ['doc', 'whiteboard.txt'], note: 'Copy any text', at: wordAt(8, 10)},
  {name: 'Redact', cat: 'pdf', glyph: 'lock', from: ['pdf', 'bank-statement.pdf'], to: ['pdf', 'redacted.pdf'], note: 'Address blacked out', at: wordAt(8, 15)},
  {name: 'Batch Rename', cat: 'files', glyph: 'tag', from: ['jpg', 'IMG_0001 … IMG_1000'], to: ['jpg', 'goa-trip-0001 … 1000'], note: '1,000 files renamed', at: wordAt(9, 0)},
  {name: 'Zip', cat: 'files', glyph: 'zip', from: ['doc', 'project folder'], to: ['doc', 'project.zip'], note: 'Zipped', at: wordAt(9, 4)},
  {name: 'Fit for Discord', cat: 'video', glyph: 'shrink', from: ['mp4', 'clutch-ace.mp4 · 50.6 MB'], to: ['mp4', 'clutch-ace.mp4 · 17.6 MB'], note: 'Under 20 MB. Sent.', at: wordAt(9, 8)},
];

const ToolDemo: React.FC<{tool: ToolSpec; dur: number}> = ({tool, dur}) => {
  const frame = useCurrentFrame();
  const p = useSp(0, 16);
  const run = interpolate(frame, [4, Math.max(10, Math.min(dur - 12, 34))], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const done = interpolate(frame, [Math.min(dur - 10, 36), Math.min(dur - 4, 42)], [0, 1], clamp);
  const [a] = cats[tool.cat];
  return (
    <div style={{position: 'absolute', left: 300, top: 150, width: 1320, height: 780, borderRadius: 28, background: '#fff', boxShadow: '0 40px 110px rgba(0,0,0,.45)', overflow: 'hidden', color: ink, fontFamily: brand.font, transform: `scale(${0.96 + p * 0.04})`, opacity: Math.min(1, p * 2)}}>
      <div style={{height: 96, display: 'flex', alignItems: 'center', gap: 20, padding: '0 34px', borderBottom: '1.5px solid rgba(17,20,24,.08)'}}>
        <div style={{display: 'flex', gap: 9}}>{['#ff5f57', '#febc2e', '#28c840'].map((c) => <i key={c} style={{width: 16, height: 16, borderRadius: 8, background: c, display: 'block'}} />)}</div>
        <ToolIcon cat={tool.cat} glyph={tool.glyph} size={56} />
        <b style={{fontSize: 38, letterSpacing: '-0.02em'}}>{tool.name}</b>
        <div style={{flex: 1}} />
        <div style={{fontSize: 22, fontWeight: 700, color: '#0f8a4c', background: 'rgba(31,181,106,.12)', padding: '10px 18px', borderRadius: 999}}>On this Mac</div>
      </div>
      <div style={{display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 70, height: 560}}>
        <div style={{display: 'grid', justifyItems: 'center', gap: 18, opacity: 1 - done * 0.45}}>
          <FileTile kind={tool.from[0]} size={170} />
          <span style={{fontSize: 30, fontWeight: 600, whiteSpace: 'nowrap'}}>{tool.from[1]}</span>
        </div>
        <div style={{display: 'grid', justifyItems: 'center', gap: 16}}>
          <svg width={110} height={50} viewBox="0 0 110 50"><path d="M5 25h90M75 8l20 17-20 17" fill="none" stroke={a} strokeWidth={7} strokeLinecap="round" strokeLinejoin="round" /></svg>
          <div style={{width: 200, height: 14, borderRadius: 7, background: 'rgba(17,20,24,.07)', overflow: 'hidden'}}><div style={{width: `${run * 100}%`, height: '100%', background: a}} /></div>
        </div>
        <div style={{display: 'grid', justifyItems: 'center', gap: 18, opacity: done, transform: `scale(${0.8 + done * 0.2})`}}>
          <div style={{position: 'relative'}}>
            <FileTile kind={tool.to[0]} size={170} />
            <div style={{position: 'absolute', right: -20, top: -18, width: 56, height: 56, borderRadius: 28, background: green, display: 'grid', placeItems: 'center'}}>
              <svg width={32} height={32} viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth={3.2} strokeLinecap="round" strokeLinejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5" /></svg>
            </div>
          </div>
          <span style={{fontSize: 30, fontWeight: 600, whiteSpace: 'nowrap'}}>{tool.to[1]}</span>
        </div>
      </div>
      <div style={{position: 'absolute', left: 0, right: 0, bottom: 44, textAlign: 'center', fontSize: 34, fontWeight: 800, color: '#0f8a4c', opacity: done}}>{tool.note}</div>
    </div>
  );
};

const List: React.FC = () => {
  const frame = useCurrentFrame();
  const t = STORY_END + frame / FPS;
  const idx = tools.reduce((m, tl, i) => (t >= tl.at - 0.08 ? i : m), -1);
  const LH = 62;
  // Smoothly scroll the list so the current item sits at the anchor line.
  const smooth = tools.reduce((acc, tl, i) => acc + interpolate(t, [tl.at - 0.08, tl.at + 0.2], [0, 1], {...clamp, easing: Easing.out(Easing.cubic)}) * (i === 0 ? 0 : 1), 0);
  const enter = interpolate(frame, [0, 12], [0, 1], clamp);
  const out = interpolate(t, [LIST_END - 0.4, LIST_END], [1, 0], clamp);
  return (
    <AbsoluteFill style={{background: 'linear-gradient(180deg,#f4f5f7 0%,#e6e8ec 100%)', fontFamily: brand.font, opacity: out}}>
      {/* the list */}
      <div style={{position: 'absolute', left: 120, top: 0, bottom: 0, width: 640, overflow: 'hidden', WebkitMaskImage: 'linear-gradient(180deg,transparent 0%,#000 30%,#000 70%,transparent 100%)'}}>
        <div style={{position: 'absolute', left: 0, top: 540 - LH / 2 - smooth * LH}}>
          {tools.map((tl, i) => {
            const on = i === idx;
            const past = i < idx;
            return (
              <div key={tl.name} style={{height: LH, display: 'flex', alignItems: 'center', fontSize: on ? 52 : 44, fontWeight: on ? 800 : 600, letterSpacing: '-0.02em', color: on ? ink : past ? 'rgba(17,20,24,.28)' : 'rgba(17,20,24,0)', whiteSpace: 'nowrap', transition: 'none'}}>
                {tl.name}
              </div>
            );
          })}
        </div>
      </div>
      {/* the MacBook */}
      <div style={{opacity: enter, transform: `translateX(${(1 - enter) * 80}px)`}}>
        <Laptop scale={0.56} x={745} y={225}>
          {idx < 0 ? <Home /> : null}
          {tools.map((tl, i) => {
            const from = f(tl.at - STORY_END);
            const next = i + 1 < tools.length ? f(tools[i + 1].at - STORY_END) : f(LIST_END - STORY_END);
            return (
              <Sequence key={tl.name} from={from} durationInFrames={next - from} layout="none">
                <ToolDemo tool={tl} dur={next - from} />
              </Sequence>
            );
          })}
        </Laptop>
      </div>
    </AbsoluteFill>
  );
};

// ---------- Joke card, privacy, end card ----------

const Joke: React.FC = () => {
  const frame = useCurrentFrame();
  const t = AT[10] - 0.4 + frame / FPS;
  const w = vo[10].words;
  const line = (from: number, to: number) => (
    <div>
      {w.slice(from, to).map(([word, s], i) => (
        <span key={i} style={{opacity: interpolate(t, [AT[10] + s - 0.05, AT[10] + s + 0.15], [0, 1], clamp)}}>{word.replace('a', '') === word ? word : word} </span>
      ))}
    </div>
  );
  return (
    <AbsoluteFill style={{background: '#000', color: '#fff', fontFamily: brand.font, display: 'grid', placeItems: 'center', textAlign: 'center'}}>
      <div style={{fontSize: 84, fontWeight: 800, letterSpacing: '-0.03em', lineHeight: 1.2}}>
        {line(0, 2)}
        <div style={{opacity: interpolate(t, [AT[10] + w[2][1] - 0.05, AT[10] + w[2][1] + 0.2], [0, 1], clamp), color: 'rgba(255,255,255,.9)'}}>
          There are <span style={{color: '#43d483'}}>152</span>.
        </div>
      </div>
    </AbsoluteFill>
  );
};

const Privacy: React.FC = () => {
  const frame = useCurrentFrame();
  const p = useSp(0, 18);
  const t = JOKE_END + frame / FPS;
  const l1 = interpolate(t, [AT[11] + 0.2, AT[11] + 0.6], [0, 1], clamp);
  const l2 = interpolate(t, [AT[11] + 2.0, AT[11] + 2.4], [0, 1], clamp);
  const zoom = interpolate(frame, [0, f(PRIVACY_END - JOKE_END)], [0.62, 0.66], clamp);
  return (
    <AbsoluteFill style={{background: 'linear-gradient(180deg,#f4f5f7 0%,#e6e8ec 100%)', fontFamily: brand.font, opacity: Math.min(1, p * 1.5)}}>
      <div style={{position: 'absolute', left: 960 - (1992 * zoom) / 2, top: 40}}>
        <Laptop scale={zoom} x={0} y={0}>
          <Home />
        </Laptop>
      </div>
      <div style={{position: 'absolute', left: 0, right: 0, top: 880, textAlign: 'center', color: ink, fontSize: 52, fontWeight: 800, letterSpacing: '-0.02em'}}>
        <span style={{opacity: l1}}>Nothing gets uploaded. </span>
        <span style={{opacity: l2, color: '#0f8a4c'}}>Your files never leave your Mac.</span>
      </div>
    </AbsoluteFill>
  );
};

const columnNames = ['Compress Video', 'Trim', 'Make Vertical', 'Video to GIF', 'Extract Audio', 'Vocal Remover', 'Transcribe', 'Subtitles', 'Remove Background', 'HEIC to JPG', 'Upscale', 'Crop & Resize', 'Compress PDF', 'Merge PDFs', 'PDF to Word', 'Sign PDF', 'Text from Image', 'Redact', 'Batch Rename', 'Zip', 'Rotate', 'Split PDF', 'Watermark', 'Checksum', 'Remove Metadata', 'Screen Record', 'Speed Up Video', 'Mute Video', 'Normalize Audio', 'Translate', 'Summarize', 'Unzip'];

const EndCard: React.FC = () => {
  const frame = useCurrentFrame();
  const t = PRIVACY_END + frame / FPS;
  const a = useSp(f(AT[12] - PRIVACY_END), 15);
  const tag = interpolate(t, [AT[12] + 1.3, AT[12] + 1.9], [0, 1], clamp);
  const lift = interpolate(t, [76.0, 77.0], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const cols = interpolate(t, [76.2, 77.2, 88.6, 89.4], [0, 1, 1, 0], clamp);
  const scroll = (t - 76) * 60;
  const lines = ['152 tools.', 'No uploads.', 'Works offline.'];
  const cta = useSp(f(85.4 - PRIVACY_END), 14);
  const fade = interpolate(t, [89.2, 90.0], [1, 0], clamp);
  return (
    <AbsoluteFill style={{background: 'radial-gradient(120% 90% at 50% 40%,#ffffff 0%,#eef0f3 60%,#e2e5ea 100%)', fontFamily: brand.font, color: ink, opacity: fade}}>
      {[0, 1].map((c) => (
        <div key={c} style={{position: 'absolute', top: 0, bottom: 0, [c === 0 ? 'left' : 'right']: 110, width: 420, overflow: 'hidden', opacity: cols * 0.55, WebkitMaskImage: 'linear-gradient(180deg,transparent,#000 25%,#000 75%,transparent)', textAlign: c === 0 ? 'left' : 'right'} as React.CSSProperties}>
          <div style={{transform: `translateY(${c === 0 ? -scroll % (columnNames.length * 58) : -(columnNames.length * 58) + (scroll % (columnNames.length * 58))}px)`}}>
            {[...columnNames, ...columnNames, ...columnNames].map((n, i) => (
              <div key={i} style={{height: 58, fontSize: 36, fontWeight: 700, color: 'rgba(17,20,24,.45)', whiteSpace: 'nowrap'}}>{n}</div>
            ))}
          </div>
        </div>
      ))}
      <div style={{position: 'absolute', left: 0, right: 0, top: 0, bottom: 0, display: 'grid', placeItems: 'center'}}>
        <div style={{display: 'grid', justifyItems: 'center', gap: 18, transform: `translateY(${-lift * 170}px)`}}>
          <Img src={staticFile('brand/icon.svg')} style={{width: 170, height: 170, borderRadius: 40, opacity: a, transform: `scale(${0.8 + a * 0.2})`}} />
          <div style={{fontSize: 96, fontWeight: 900, letterSpacing: '-0.045em', opacity: a}}>FileCaddy</div>
          <div style={{fontSize: 40, fontWeight: 600, color: sub, opacity: tag}}>Every file tool, right on your Mac.</div>
        </div>
      </div>
      <div style={{position: 'absolute', left: 0, right: 0, top: 620, display: 'grid', justifyItems: 'center', gap: 6}}>
        {lines.map((l, i) => {
          const o = interpolate(t, [78 + i * 1.6, 78.5 + i * 1.6], [0, 1], clamp);
          return <div key={l} style={{fontSize: 50, fontWeight: 800, letterSpacing: '-0.02em', opacity: o, transform: `translateY(${(1 - o) * 16}px)`}}>{l}</div>;
        })}
        <div style={{marginTop: 34, display: 'flex', alignItems: 'center', gap: 22, opacity: cta, transform: `scale(${0.9 + cta * 0.1})`}}>
          <div style={{padding: '20px 40px', borderRadius: 999, background: ink, color: '#fff', fontSize: 34, fontWeight: 800}}>Download for Mac</div>
          <span style={{fontSize: 34, fontWeight: 700, color: sub}}>filecaddy.app</span>
        </div>
      </div>
    </AbsoluteFill>
  );
};

// ---------- The film ----------

const pad = (n: number) => String(n).padStart(2, '0');

export const Film2: React.FC = () => {
  return (
    <AbsoluteFill style={{background: '#000', fontFamily: brand.font}}>
      <Audio src={staticFile('audio/film2/music.mp3')} volume={(fr) => interpolate(fr, [0, 20, f(24), f(25), f(74.5), f(75.5), FILM2_FRAMES - 30, FILM2_FRAMES], [0, 0.22, 0.22, 0.18, 0.18, 0.42, 0.42, 0], clamp)} />
      {vo.map((_, i) => (
        <Sequence key={i} from={f(AT[i])} layout="none">
          <Audio src={staticFile(`audio/film2/vo-${pad(i + 1)}.mp3`)} />
        </Sequence>
      ))}
      <Sequence from={0} durationInFrames={f(STORY_END)} name="story">
        <Story />
      </Sequence>
      <Sequence from={f(STORY_END)} durationInFrames={f(LIST_END) - f(STORY_END)} name="list">
        <List />
      </Sequence>
      <Sequence from={f(LIST_END)} durationInFrames={f(JOKE_END) - f(LIST_END)} name="joke">
        <Joke />
      </Sequence>
      <Sequence from={f(JOKE_END)} durationInFrames={f(PRIVACY_END) - f(JOKE_END)} name="privacy">
        <Privacy />
      </Sequence>
      <Sequence from={f(PRIVACY_END)} durationInFrames={FILM2_FRAMES - f(PRIVACY_END)} name="end">
        <EndCard />
      </Sequence>
    </AbsoluteFill>
  );
};
