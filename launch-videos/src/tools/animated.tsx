import React from 'react';
import {AbsoluteFill, interpolate, useCurrentFrame} from 'remotion';
import {cats, Cat, ToolIcon} from '../explainer/icons';
import {Bar, clamp, Done, FileTile, green, ink, lerp, line, Sticker, sub, ToolCard, useSp} from './ui';

// Animated stand-ins for Milan's screen recordings: the chat app refusing the file,
// FileCaddy compressing it, the smaller file sending, and the Tools library.

type P = {dur: number};

// A macOS-style arrow cursor that glides between points [frame, x, y].
const Cursor: React.FC<{path: [number, number, number][]; clickAt?: number[]}> = ({path, clickAt = []}) => {
  const frame = useCurrentFrame();
  const fs = path.map((p) => p[0]);
  const x = interpolate(frame, fs, path.map((p) => p[1]), {...clamp, easing: (t) => 1 - Math.pow(1 - t, 3)});
  const y = interpolate(frame, fs, path.map((p) => p[2]), {...clamp, easing: (t) => 1 - Math.pow(1 - t, 3)});
  const press = clickAt.some((c) => frame >= c && frame < c + 6);
  return (
    <svg width={44} height={44} viewBox="0 0 24 24" style={{position: 'absolute', left: x, top: y, transform: `scale(${press ? 0.82 : 1})`, filter: 'drop-shadow(0 3px 4px rgba(0,0,0,.4))', zIndex: 50}}>
      <path d="M4 2l15 11.5-6.6.9 3.9 7.4-2.9 1.4-3.8-7.5L4 20z" fill="#111" stroke="#fff" strokeWidth={1.4} strokeLinejoin="round" />
    </svg>
  );
};

// ---------- A dark chat app, Discord-ish but unbranded ----------

const ChatWindow: React.FC<{children?: React.ReactNode; composer?: React.ReactNode}> = ({children, composer}) => {
  const p = useSp(0, 16);
  return (
    <div style={{position: 'absolute', left: 260, top: 70, width: 1400, height: 820, borderRadius: 26, overflow: 'hidden', background: '#313338', boxShadow: '0 60px 140px rgba(0,0,0,.55), 0 0 0 1.5px rgba(255,255,255,.08)', transform: `scale(${0.94 + p * 0.06})`, opacity: Math.min(1, p * 1.4), display: 'flex'}}>
      <div style={{width: 300, background: '#2b2d31', padding: '28px 20px', display: 'grid', alignContent: 'start', gap: 10}}>
        <div style={{fontSize: 20, fontWeight: 800, color: '#949ba4', marginBottom: 8, letterSpacing: '.04em'}}>DIRECT MESSAGES</div>
        {[['Sam', '#43d483'], ['Riya', '#ff7ac6'], ['Squad chat', '#6aa8ff'], ['Alex', '#f7c24a']].map(([n, c], i) => (
          <div key={n} style={{display: 'flex', alignItems: 'center', gap: 14, padding: '10px 12px', borderRadius: 10, background: i === 0 ? '#404249' : 'transparent'}}>
            <div style={{width: 40, height: 40, borderRadius: 20, background: c}} />
            <span style={{fontSize: 24, fontWeight: 600, color: i === 0 ? '#fff' : '#949ba4'}}>{n}</span>
          </div>
        ))}
      </div>
      <div style={{flex: 1, position: 'relative', display: 'flex', flexDirection: 'column'}}>
        <div style={{height: 76, borderBottom: '1.5px solid #26272b', display: 'flex', alignItems: 'center', gap: 14, padding: '0 28px'}}>
          <div style={{width: 36, height: 36, borderRadius: 18, background: '#43d483'}} />
          <b style={{fontSize: 26, color: '#fff'}}>Sam</b>
        </div>
        <div style={{flex: 1, position: 'relative', padding: 32}}>{children}</div>
        <div style={{margin: '0 28px 28px', height: 68, borderRadius: 14, background: '#383a40', display: 'flex', alignItems: 'center', padding: '0 20px', gap: 18, position: 'relative'}}>
          <div style={{width: 34, height: 34, borderRadius: 17, background: '#b5bac1', color: '#383a40', display: 'grid', placeItems: 'center', fontSize: 30, fontWeight: 800, lineHeight: 1}}>+</div>
          <span style={{fontSize: 24, color: '#6d6f78'}}>Message @Sam</span>
          {composer}
        </div>
      </div>
    </div>
  );
};

const Msg: React.FC<{who: string; color: string; text: string; at: number}> = ({who, color, text, at}) => {
  const p = useSp(at, 16);
  return (
    <div style={{display: 'flex', gap: 18, marginBottom: 26, opacity: p, transform: `translateY(${(1 - p) * 16}px)`}}>
      <div style={{width: 50, height: 50, borderRadius: 25, background: color, flexShrink: 0}} />
      <div>
        <b style={{fontSize: 24, color: '#fff'}}>{who}</b>
        <div style={{fontSize: 26, color: '#dbdee1', marginTop: 4}}>{text}</div>
      </div>
    </div>
  );
};

const ClipChip: React.FC<{size: string; style?: React.CSSProperties}> = ({size, style}) => (
  <div style={{display: 'flex', alignItems: 'center', gap: 16, padding: '14px 20px', borderRadius: 16, background: '#fff', boxShadow: '0 20px 50px rgba(0,0,0,.35)', ...style}}>
    <FileTile kind="mp4" size={48} />
    <div style={{display: 'grid'}}>
      <b style={{fontSize: 24, color: ink}}>clip-of-the-year.mp4</b>
      <span style={{fontSize: 20, color: sub, fontVariantNumeric: 'tabular-nums'}}>{size}</span>
    </div>
  </div>
);

export const HookAnim: React.FC<P> = () => {
  const frame = useCurrentFrame();
  const fly = lerp(frame, 60, 100);
  const up = lerp(frame, 112, 158);
  const modal = useSp(162, 11);
  return (
    <AbsoluteFill>
      <ChatWindow>
        <Msg who="Sam" color="#43d483" text="did you get the clip?? send it 👀" at={10} />
        <Msg who="You" color="#6aa8ff" text="the play of the YEAR. sending now" at={30} />
        {frame >= 100 && frame < 162 && (
          <div style={{position: 'absolute', left: 32, bottom: 20, width: 560, padding: 20, borderRadius: 14, background: '#2b2d31', display: 'grid', gap: 12}}>
            <span style={{fontSize: 22, color: '#dbdee1'}}>Uploading clip-of-the-year.mp4 · 50.6 MB</span>
            <Bar p={up * 0.92} color="#5865f2" w={520} />
          </div>
        )}
        {frame >= 162 && (
          <AbsoluteFill style={{background: `rgba(0,0,0,${0.5 * Math.min(1, modal)})`, display: 'grid', placeItems: 'center'}}>
            <div style={{width: 620, padding: '40px 44px', borderRadius: 22, background: 'linear-gradient(180deg,#4b2a8a,#2b2140 55%)', textAlign: 'center', transform: `scale(${0.7 + modal * 0.3})`, opacity: Math.min(1, modal * 1.5), boxShadow: '0 40px 90px rgba(0,0,0,.5)'}}>
              <div style={{fontSize: 80, lineHeight: 1}}>
                <svg width={90} height={90} viewBox="0 0 24 24" fill="none" stroke="#ff7ac6" strokeWidth={2} strokeLinecap="round">
                  <circle cx="12" cy="12" r="10" />
                  <path d="M12 7v6M12 16.5v.5" />
                </svg>
              </div>
              <b style={{fontSize: 36, color: '#fff', display: 'block', marginTop: 14}}>Uh oh, this file is too big.</b>
              <div style={{fontSize: 24, color: '#c9c3d9', marginTop: 10}}>The max file size is 20 MB. Upgrade to upload bigger files.</div>
            </div>
          </AbsoluteFill>
        )}
      </ChatWindow>
      {frame < 104 && <ClipChip size="50.6 MB" style={{position: 'absolute', left: interpolate(fly, [0, 1], [1500, 560]), top: interpolate(fly, [0, 1], [180, 780]), transform: `scale(${1 - fly * 0.35}) rotate(${(1 - fly) * 8}deg)`, opacity: frame < 50 ? 0 : 1}} />}
      <Cursor path={[[0, 1700, 900], [50, 1560, 230], [60, 1560, 230], [100, 640, 800], [140, 900, 700], [222, 900, 700]]} clickAt={[52]} />
      <Sticker at={172} x={1450} y={230} rot={-8} size={110} bg="#ff3b5c">NOPE.</Sticker>
      <Sticker at={186} x={520} y={820} rot={5} size={44} bg="#2b2140">20 MB max, apparently</Sticker>
    </AbsoluteFill>
  );
};

// ---------- FileCaddy compressing the clip ----------

const presets = [
  ['Discord', '20 MB'],
  ['Email', '25 MB'],
  ['WhatsApp', '16 MB'],
  ['iMessage', '100 MB'],
  ['Discord Nitro', '50 MB'],
  ['Custom', 'Set size'],
];

export const CompressAnim: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const drop = useSp(14, 12);
  const pick = frame >= 46;
  const go = frame >= 66;
  const prog = lerp(frame, 72, 148);
  return (
    <AbsoluteFill>
      <ToolCard tool="Compress Video" cat="Video" tint={['#f58a6b', '#e0502f']} dur={dur}>
        <div style={{position: 'absolute', left: 36, top: 36, width: 640, height: 560, borderRadius: 22, border: '2.5px dashed rgba(17,20,24,.14)', display: 'grid', placeItems: 'center', background: 'rgba(17,20,24,.02)'}}>
          {frame < 14 ? (
            <span style={{fontSize: 30, color: sub, fontWeight: 600}}>Drop videos here</span>
          ) : (
            <div style={{display: 'grid', gap: 30, justifyItems: 'center', transform: `scale(${drop})`}}>
              <div style={{width: 420, height: 236, borderRadius: 18, background: 'linear-gradient(135deg,#7c5cf5,#ff7ac6 60%,#ffb35c)', display: 'grid', placeItems: 'center'}}>
                <svg width={80} height={80} viewBox="0 0 24 24">
                  <circle cx="12" cy="12" r="11" fill="rgba(255,255,255,.3)" />
                  <path d="M10 8v8l6-4z" fill="#fff" />
                </svg>
              </div>
              <b style={{fontSize: 28}}>clip-of-the-year.mp4 · 50.6 MB</b>
              {go && (
                <div style={{display: 'grid', gap: 12, justifyItems: 'center'}}>
                  <Bar p={prog} color="#e0502f" w={460} />
                  <span style={{fontSize: 24, color: sub, fontWeight: 600, fontVariantNumeric: 'tabular-nums'}}>Fitting under Discord, 20 MB · {Math.round(prog * 100)}%</span>
                </div>
              )}
            </div>
          )}
        </div>
        <div style={{position: 'absolute', left: 710, top: 36, right: 36, display: 'grid', gap: 16}}>
          <b style={{fontSize: 24, color: sub}}>Send to</b>
          <div style={{display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 14}}>
            {presets.map(([n, s], i) => {
              const on = pick && i === 0;
              return (
                <div key={n} style={{padding: '16px 18px', borderRadius: 14, border: `2px solid ${on ? '#e0502f' : line}`, background: on ? 'rgba(224,80,47,.08)' : '#fff', transform: `scale(${on ? 1 + 0.06 * Math.max(0, 1 - (frame - 46) / 8) : 1})`}}>
                  <b style={{fontSize: 22, display: 'block'}}>{n}</b>
                  <span style={{fontSize: 20, color: sub}}>{s}</span>
                </div>
              );
            })}
          </div>
          <div style={{marginTop: 18, padding: '18px 0', borderRadius: 14, textAlign: 'center', fontSize: 26, fontWeight: 800, color: '#fff', background: go ? '#a8b0ba' : '#e0502f', transform: `scale(${frame >= 62 && frame < 68 ? 0.95 : 1})`}}>
            {go ? 'Working…' : 'Compress 1 video'}
          </div>
        </div>
      </ToolCard>
      <Cursor path={[[0, 1500, 980], [40, 1190, 300], [62, 1300, 640], [162, 1300, 640]]} clickAt={[44, 62]} />
      <Sticker at={20} x={1620} y={110} rot={6} size={38} bg="#2b2140">tea brewing…</Sticker>
    </AbsoluteFill>
  );
};

// ---------- The result, then the clip sending ----------

export const SentAnim: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const n = interpolate(frame, [6, 34], [50.6, 17.6], clamp);
  const sw = 44;
  const doneP = useSp(2);
  if (frame < sw) {
    return (
      <AbsoluteFill>
        <ToolCard tool="Compress Video" cat="Video" tint={['#f58a6b', '#e0502f']} dur={sw}>
          <div style={{position: 'absolute', inset: 0, display: 'grid', placeItems: 'center'}}>
            <div style={{display: 'grid', justifyItems: 'center', gap: 22}}>
              <Done p={doneP} text="Done. Fits under Discord, 20 MB." />
              <b style={{fontSize: 170, letterSpacing: '-0.05em', fontVariantNumeric: 'tabular-nums', color: green}}>{n.toFixed(1)} MB</b>
              <span style={{fontSize: 32, color: sub, fontWeight: 600}}>Was 50.6 MB. Now 65% smaller.</span>
            </div>
          </div>
        </ToolCard>
      </AbsoluteFill>
    );
  }
  const f = frame - sw;
  const up = lerp(f, 6, 46);
  const sent = f >= 49;
  return (
    <AbsoluteFill>
      <ChatWindow>
        <Msg who="Sam" color="#43d483" text="did you get the clip?? send it 👀" at={-30} />
        <Msg who="You" color="#6aa8ff" text="the play of the YEAR. sending now" at={-30} />
        <div style={{display: 'flex', gap: 18}}>
          <div style={{width: 50, height: 50, borderRadius: 25, background: '#6aa8ff'}} />
          <div style={{display: 'grid', gap: 10}}>
            <b style={{fontSize: 24, color: '#fff'}}>You</b>
            <div style={{width: 440, height: 248, borderRadius: 14, background: 'linear-gradient(135deg,#7c5cf5,#ff7ac6 60%,#ffb35c)', position: 'relative', display: 'grid', placeItems: 'center', opacity: 0.5 + up * 0.5}}>
              <svg width={70} height={70} viewBox="0 0 24 24">
                <circle cx="12" cy="12" r="11" fill="rgba(0,0,0,.35)" />
                <path d="M10 8v8l6-4z" fill="#fff" />
              </svg>
              {!sent && (
                <div style={{position: 'absolute', left: 20, right: 20, bottom: 18}}>
                  <Bar p={up} color="#5865f2" w={400} />
                </div>
              )}
            </div>
            <span style={{fontSize: 20, color: '#949ba4'}}>clip-of-the-year-compressed.mp4 · 17.6 MB</span>
          </div>
        </div>
        {f > 70 && <Msg who="Sam" color="#43d483" text="HOW is this 17 megs 😭" at={sw + 72} />}
      </ChatWindow>
      <Sticker at={8} x={1580} y={150} rot={-5} size={60} bg="#1fb56a">
        <span style={{fontVariantNumeric: 'tabular-nums'}}>17.6 MB</span>
      </Sticker>
      <Sticker at={sw + 49} x={1200} y={460} rot={4} size={70} bg="#5865f2">Sent.</Sticker>
    </AbsoluteFill>
  );
};

// ---------- The Tools library scrolling past ----------

const glyphsByCat: Record<Cat, string[]> = {
  video: ['shrink', 'scissors', 'vertical', 'gif', 'play', 'download', 'subtitles'],
  audio: ['wave', 'mic', 'transcript', 'subtitles'],
  images: ['photo', 'wand', 'crop', 'resize', 'rotate', 'snip'],
  pdf: ['merge', 'sign', 'lock', 'ocr', 'pages', 'doc'],
  files: ['folder', 'tag', 'calendar', 'zip', 'checksum', 'globe'],
};
const names: Record<Cat, string[]> = {
  video: ['Compress Video', 'Trim Video', 'Resize for Reels', 'Video to GIF', 'Convert Video', 'Merge Videos', 'Burn in Subtitles'],
  audio: ['Vocal Remover', 'Transcribe', 'Clean Up Audio', 'Ringtone Maker', 'Change Pitch', 'BPM & Key Finder'],
  images: ['Remove Background', 'HEIC to JPG', 'Upscale Image', 'Blur Faces', 'Crop Images', 'Snip Screen'],
  pdf: ['Merge PDFs', 'Sign PDF', 'Redact PDF', 'PDF to Word', 'Compress PDF', 'Make PDF Searchable'],
  files: ['Batch Rename', 'Find Duplicates', 'Fix Photo Dates', 'Zip & Unzip', 'File Checksums', 'Web Page to PDF'],
};

export const BrowseAnim: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const order: Cat[] = ['video', 'audio', 'images', 'pdf', 'files'];
  const tiles: {cat: Cat; glyph: string; name: string}[] = [];
  for (let r = 0; r < 4; r++) {
    order.forEach((c) => {
      names[c].forEach((n, i) => {
        if ((i + r) % 2 === 0) tiles.push({cat: c, glyph: glyphsByCat[c][i % glyphsByCat[c].length], name: n});
      });
    });
  }
  const scroll = interpolate(frame, [0, dur], [0, 1500], clamp);
  const active = Math.min(order.length - 1, Math.floor(interpolate(frame, [10, 120], [0, 5], clamp)));
  const n = Math.round(interpolate(frame, [60, 128], [9, 152], clamp));
  return (
    <AbsoluteFill>
      <ToolCard tool="Tools" cat="152 tools, every one runs on your Mac" tint={['#43d483', '#16a085']} dur={dur}>
        <div style={{position: 'absolute', left: 36, right: 36, top: 24, display: 'flex', gap: 12, zIndex: 2}}>
          {['All 152', 'Video 32', 'Audio 17', 'Images 32', 'PDF 35', 'Files 36'].map((t, i) => (
            <div key={t} style={{padding: '10px 20px', borderRadius: 999, fontSize: 22, fontWeight: 700, background: i === active + 1 ? ink : 'rgba(17,20,24,.05)', color: i === active + 1 ? '#fff' : sub}}>{t}</div>
          ))}
        </div>
        <div style={{position: 'absolute', left: 36, right: 36, top: 96, bottom: 0, overflow: 'hidden', maskImage: 'linear-gradient(180deg, transparent, #000 6%, #000 88%, transparent)'}}>
          <div style={{display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 16, transform: `translateY(${-scroll}px)`}}>
            {tiles.map((t, i) => (
              <div key={i} style={{display: 'flex', alignItems: 'center', gap: 16, padding: 16, borderRadius: 16, border: `1.5px solid ${line}`, background: '#fff'}}>
                <ToolIcon cat={t.cat} glyph={t.glyph} size={58} />
                <div style={{display: 'grid'}}>
                  <b style={{fontSize: 21}}>{t.name}</b>
                  <span style={{fontSize: 17, color: cats[t.cat][1], fontWeight: 700, textTransform: 'capitalize'}}>{t.cat === 'pdf' ? 'PDF' : t.cat}</span>
                </div>
              </div>
            ))}
          </div>
        </div>
      </ToolCard>
      <Sticker at={10} x={1610} y={130} rot={7} size={80} bg="#7c5cf5">
        <span style={{fontVariantNumeric: 'tabular-nums', display: 'inline-block', minWidth: 150, textAlign: 'center'}}>{n}</span> tools
      </Sticker>
    </AbsoluteFill>
  );
};
