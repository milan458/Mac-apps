import React from 'react';
import {AbsoluteFill, Img, interpolate, Sequence, staticFile, useCurrentFrame} from 'remotion';
import {Bar, clamp, Done, FileTile, gradGreen, ink, lerp, line, Sticker, sub, ToolCard, useSp} from './ui';
import {cats, chat, ChatApp, CompressSettings, Cursor, FcApp, FileChip, Frame, fcStyle, Msg, PhoneThumb, ProgressCard, ToolPane, ToolTile} from './mocks';

type P = {dur: number};
const center: React.CSSProperties = {position: 'absolute', inset: 0, display: 'flex', alignItems: 'center', justifyContent: 'center'};

// ---------- The Discord story, animated (these replaced Milan's screen recordings) ----------

// Friends ask for the clip, the 50.6 MB file is dragged in, the upload bar goes red at 160,
// and the "too big" dialog lands at 166, just before the NOPE sticker at 172.
export const Hook: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const chipIn = useSp(48, 13);
  const t = interpolate(frame, [64, 112], [0, 1], clamp);
  const sink = lerp(frame, 120, 132);
  const cx = interpolate(t, [0, 1], [1260, 820]) + sink * -260;
  const cy = interpolate(t, [0, 1], [640, 430]) + sink * 330;
  const over = interpolate(frame, [96, 106, 122, 130], [0, 1, 1, 0], clamp);
  const up = interpolate(frame, [132, 158], [0, 0.42], clamp);
  const red = frame >= 158;
  const modal = useSp(166, 11, 0.6);
  const shake = frame >= 166 ? Math.sin((frame - 166) * 2.2) * 14 * Math.max(0, 1 - (frame - 166) / 16) : 0;
  const dim = interpolate(frame, [164, 172], [0, 0.6], clamp);
  return (
    <AbsoluteFill>
      <Frame dur={dur} zoom={[1, 1.08]} origin="50% 60%" bg={chat.main}>
        <ChatApp
          dim={dim}
          composer={
            frame >= 130 ? (
              <div style={{display: 'flex', alignItems: 'center', gap: 18, margin: '16px 18px 0', padding: 14, borderRadius: 12, background: '#2b2d31', width: 520}}>
                <PhoneThumb w={40} style={{borderRadius: 8}} />
                <div style={{flex: 1, display: 'grid', gap: 8}}>
                  <b style={{fontSize: 22}}>clutch-ace.mp4 <span style={{color: chat.mute, fontWeight: 600}}>· 50.6 MB</span></b>
                  <div style={{height: 8, borderRadius: 4, background: 'rgba(255,255,255,.1)', overflow: 'hidden'}}>
                    <div style={{width: `${(red ? 1 : up) * 100}%`, height: '100%', background: red ? chat.red : chat.accent}} />
                  </div>
                </div>
              </div>
            ) : null
          }
        >
          <Msg at={6} who="alex" color="#43d483">
            did anyone record that last round??
          </Msg>
          <Msg at={26} who="you" color="#ff7ac6">
            I did. 1v4 clutch. sending it now
          </Msg>
          <Msg at={40} who="maya" color="#f7c24a">
            SEND IT
          </Msg>
          <div style={{position: 'absolute', inset: 20, borderRadius: 18, border: `4px dashed ${chat.accent}`, background: 'rgba(88,101,242,.18)', opacity: over, display: 'grid', placeItems: 'end center', paddingBottom: 60, boxSizing: 'border-box', fontSize: 36, fontWeight: 800, color: '#fff'}}>
            Drop to upload to #clip-of-the-year
          </div>
        </ChatApp>
        {frame >= 48 && frame < 132 && <FileChip name="clutch-ace.mp4" size="50.6 MB" x={cx} y={cy} tilt={(1 - chipIn) * 10 + Math.sin(t * Math.PI) * -4} scale={chipIn * (1 - sink * 0.6)} />}
        <Cursor
          keys={[
            [0, 1380, 820],
            [56, 1300, 660],
            [64, 1300, 660],
            [112, 860, 450],
            [140, 900, 470],
            [200, 960, 560],
          ]}
          clicks={[62]}
        />
        {frame >= 164 && (
          <div style={{position: 'absolute', left: 750 - 330, top: 200, width: 660, padding: '44px 40px 36px', borderRadius: 24, background: 'linear-gradient(160deg,#3a1f4a,#24222b 55%)', border: '1.5px solid rgba(255,255,255,.12)', boxShadow: '0 40px 100px rgba(0,0,0,.6)', textAlign: 'center', transform: `translateX(${shake}px) scale(${0.6 + modal * 0.4})`, opacity: Math.min(1, modal * 2)}}>
            <div style={{fontSize: 92, lineHeight: 1}}>
              <svg width={110} height={110} viewBox="0 0 24 24" fill="none" stroke="#ff5c7a" strokeWidth={2.2} strokeLinecap="round">
                <circle cx="12" cy="12" r="10" />
                <path d="M12 7v6M12 16.5v.5" />
              </svg>
            </div>
            <b style={{display: 'block', fontSize: 38, marginTop: 18, color: '#fff'}}>Uh oh, this file is too big.</b>
            <div style={{fontSize: 24, color: '#c4c9d0', marginTop: 12, lineHeight: 1.4}}>Max file size is 20 MB. Yours is 50.6 MB.<br />Pay up for bigger uploads?</div>
            <div style={{display: 'flex', gap: 16, marginTop: 30}}>
              <div style={{flex: 1, padding: '16px 0', borderRadius: 10, background: 'rgba(255,255,255,.1)', fontSize: 22, fontWeight: 700, color: '#fff'}}>Maybe later</div>
              <div style={{flex: 1, padding: '16px 0', borderRadius: 10, background: '#fff', fontSize: 22, fontWeight: 800, color: '#111', boxShadow: '0 0 30px rgba(255,122,198,.6)'}}>Upgrade</div>
            </div>
          </div>
        )}
      </Frame>
      <Sticker at={172} x={1450} y={250} rot={-8} size={110} bg="#ff3b5c">NOPE.</Sticker>
      <Sticker at={186} x={520} y={760} rot={5} size={44} bg="#2b2140">20 MB max, apparently</Sticker>
    </AbsoluteFill>
  );
};

// FileCaddy: the clip drops on Compress Video, Discord gets picked, the bar runs.
export const Compress: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const drag = interpolate(frame, [8, 32], [0, 1], {...clamp, easing: (x) => 1 - Math.pow(1 - x, 3)});
  const dropped = frame >= 34;
  const prev = useSp(34, 13);
  const prog = useSp(84, 15);
  const pct = interpolate(frame, [88, 150], [0, 1], {...clamp, easing: (x) => x * (2 - x)});
  return (
    <AbsoluteFill>
      <Frame dur={dur} zoom={[1, 1.04]} origin="40% 60%" bg="#1b1522">
        <FcApp side={<CompressSettings picked={58} button={{label: 'Compress 1 video', at: 80}} />}>
          <ToolPane>
            {!dropped && (
              <div style={{position: 'absolute', inset: 0, display: 'grid', placeItems: 'center', alignContent: 'center', gap: 14, textAlign: 'center'}}>
                <div style={{width: 90, height: 90, borderRadius: 24, border: '3px dashed rgba(255,255,255,.4)', margin: '0 auto', transform: `scale(${1 + interpolate(frame, [20, 32], [0, 0.15], clamp)})`}} />
                <b style={{fontSize: 40}}>Drop videos here</b>
                <span style={{fontSize: 22, color: fcStyle.mute}}>Shrink videos, or fit them under Discord, email or WhatsApp limits.</span>
              </div>
            )}
            {dropped && (
              <>
                <div style={{position: 'absolute', left: '50%', top: 80, transform: `translateX(-50%) scale(${prev})`}}>
                  <PhoneThumb w={250} />
                </div>
                {frame < 86 && (
                  <div style={{position: 'absolute', left: 24, right: 24, bottom: 24, padding: '20px 24px', borderRadius: 18, background: 'rgba(255,255,255,.08)', display: 'flex', alignItems: 'center', gap: 18, opacity: prev}}>
                    <PhoneThumb w={36} style={{borderRadius: 6}} />
                    <b style={{fontSize: 24, flex: 1}}>clutch-ace.mp4</b>
                    <span style={{fontSize: 22, color: fcStyle.mute}}>1 video, 50.6 MB</span>
                  </div>
                )}
                {frame >= 84 && <ProgressCard pct={pct} style={{transform: `translateY(${(1 - prog) * 60}px)`, opacity: prog}} />}
              </>
            )}
          </ToolPane>
        </FcApp>
        {!dropped && <FileChip name="clutch-ace.mp4" size="50.6 MB" x={interpolate(drag, [0, 1], [-120, 470])} y={interpolate(drag, [0, 1], [700, 450])} tilt={(1 - drag) * -8} />}
        <Cursor
          keys={[
            [0, -60, 720],
            [8, -60, 720],
            [32, 500, 470],
            [40, 520, 480],
            [56, 1085, 290],
            [62, 1085, 290],
            [78, 1175, 795],
            [96, 1240, 700],
            [160, 1260, 680],
          ]}
          clicks={[58, 80]}
        />
      </Frame>
      <Sticker at={14} x={985} y={620} rot={6} size={34} bg="#2b2140">No upload. No queue.</Sticker>
    </AbsoluteFill>
  );
};

// The done card, then the smaller file going into the chat and landing as a message.
export const Sent: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const switchAt = 40;
  const n = interpolate(frame, [6, 34], [50.6, 17.6], clamp);
  return (
    <AbsoluteFill>
      {frame < switchAt ? (
        <Frame dur={switchAt} zoom={[1.02, 1.1]} origin="30% 85%" bg="#1b1522" enter={false}>
          <FcApp side={<CompressSettings picked={-100} />}>
            <ToolPane>
              <div style={{position: 'absolute', left: '50%', top: 80, transform: 'translateX(-50%)'}}>
                <PhoneThumb w={250} />
              </div>
              <ProgressCard pct={1} done={1} big={`${n.toFixed(1)} MB`} />
            </ToolPane>
          </FcApp>
        </Frame>
      ) : (
        <Sequence from={switchAt} layout="none">
          <SentChat dur={dur - switchAt} />
        </Sequence>
      )}
      <Sticker at={8} x={1540} y={220} rot={-5} size={64} bg="#1fb56a">
        <span style={{fontVariantNumeric: 'tabular-nums'}}>{n.toFixed(1)} MB</span>
      </Sticker>
      <Sticker at={93} x={560} y={300} rot={4} size={70} bg="#5865f2">Sent.</Sticker>
    </AbsoluteFill>
  );
};

// Local frames: the chat part of Sent starts at its frame 40.
const SentChat: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const drag = interpolate(frame, [4, 26], [0, 1], {...clamp, easing: (x) => 1 - Math.pow(1 - x, 3)});
  const attached = frame >= 28 && frame < 48;
  const att = useSp(28, 14);
  return (
    <Frame dur={dur} zoom={[1, 1.05]} origin="40% 80%" bg={chat.main}>
      <ChatApp
        composer={
          attached ? (
            <div style={{display: 'flex', alignItems: 'center', gap: 18, margin: '16px 18px 0', padding: 14, borderRadius: 12, background: '#2b2d31', width: 560, transform: `scale(${0.9 + att * 0.1})`, opacity: att}}>
              <PhoneThumb w={40} style={{borderRadius: 8}} />
              <b style={{fontSize: 22, flex: 1}}>clutch-ace-compressed.mp4</b>
              <span style={{fontSize: 22, fontWeight: 800, color: '#43d483'}}>17.6 MB</span>
            </div>
          ) : null
        }
      >
        <Msg at={-100} who="alex" color="#43d483">
          did anyone record that last round??
        </Msg>
        <Msg at={-100} who="you" color="#ff7ac6">
          I did. 1v4 clutch. sending it now
        </Msg>
        <Msg at={48} who="you" color="#ff7ac6">
          <div style={{marginTop: 6, display: 'flex', alignItems: 'center', gap: 18, padding: 14, borderRadius: 14, background: '#2b2d31', width: 470}}>
            <div style={{position: 'relative'}}>
              <PhoneThumb w={70} style={{borderRadius: 10}} />
              <div style={{position: 'absolute', inset: 0, display: 'grid', placeItems: 'center'}}>
                <div style={{width: 40, height: 40, borderRadius: 20, background: 'rgba(0,0,0,.6)', display: 'grid', placeItems: 'center', color: '#fff', fontSize: 18}}>▶</div>
              </div>
            </div>
            <div style={{display: 'grid', gap: 6}}>
              <b style={{fontSize: 22}}>clutch-ace-compressed.mp4</b>
              <span style={{fontSize: 20, color: chat.mute}}>17.6 MB · plays right here</span>
            </div>
          </div>
        </Msg>
        <Msg at={74} who="alex" color="#43d483">
          NO WAY. clip of the year
        </Msg>
      </ChatApp>
      {frame < 28 && <FileChip name="clutch-ace-compressed.mp4" size="17.6 MB" tone="#43d483" x={interpolate(drag, [0, 1], [1320, 760])} y={interpolate(drag, [0, 1], [500, 760])} tilt={(1 - drag) * 8} scale={1 - drag * 0.2} />}
      {frame >= 36 && frame < 52 && (
        <div style={{position: 'absolute', left: 1260, top: 740, padding: '12px 22px', borderRadius: 12, background: '#fff', color: '#111', fontSize: 24, fontWeight: 800, boxShadow: '0 6px 0 #b5bac1', transform: `translateY(${interpolate(frame, [40, 43, 47], [0, 6, 0], clamp)}px)`}}>
          return ↵
        </div>
      )}
      <Cursor
        keys={[
          [0, 1340, 520],
          [4, 1340, 520],
          [26, 780, 770],
          [60, 1000, 600],
          [122, 1040, 580],
        ]}
        clicks={[4]}
      />
    </Frame>
  );
};

// Speeding through the Tools library while a counter runs up to 152.
export const Browse: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const n = Math.round(interpolate(frame, [60, 128], [9, 152], clamp));
  const sectionH = 446;
  const off = interpolate(frame, [14, 132], [0, sectionH * 4], {...clamp, easing: (x) => (x < 0.5 ? 2 * x * x : 1 - Math.pow(-2 * x + 2, 2) / 2)});
  const active = frame < 14 ? -1 : Math.min(4, Math.floor((off + 140) / sectionH));
  const pills = [{name: 'All', n: 152}, ...cats];
  return (
    <AbsoluteFill>
      <Frame dur={dur} zoom={[1, 1.06]} bg="#1b1522">
        <FcApp>
          <div style={{display: 'grid', gap: 6}}>
            <b style={{fontSize: 56, letterSpacing: '-0.03em'}}>Tools</b>
            <span style={{fontSize: 22, color: fcStyle.mute}}>152 tools, every one runs on your Mac</span>
          </div>
          <div style={{display: 'flex', gap: 12, marginTop: 22}}>
            {pills.map((p, i) => {
              const on = i === active + 1;
              return (
                <div key={p.name} style={{padding: '12px 22px', borderRadius: 999, fontSize: 22, fontWeight: 700, background: on ? '#fff' : 'rgba(255,255,255,.08)', color: on ? '#111' : '#fff', border: `1.5px solid ${fcStyle.line}`, transform: `scale(${on ? 1.06 : 1})`}}>
                  {p.name} <span style={{opacity: 0.6, marginLeft: 6}}>{p.n}</span>
                </div>
              );
            })}
          </div>
          <div style={{position: 'absolute', left: 0, right: 0, top: 200, bottom: 0, overflow: 'hidden', maskImage: 'linear-gradient(180deg, transparent 0, #000 30px, #000 calc(100% - 60px), transparent)'}}>
            <div style={{transform: `translateY(${30 - off}px)`, filter: `blur(${Math.min(3, Math.abs(interpolate(frame, [13, 14, 15], [0, 0, 0], clamp)))}px)`}}>
              {cats.map((c) => (
                <div key={c.name} style={{height: sectionH}}>
                  <div style={{display: 'flex', alignItems: 'baseline', gap: 14, marginBottom: 18}}>
                    <i style={{width: 14, height: 14, borderRadius: 7, background: c.tint[1], display: 'block'}} />
                    <b style={{fontSize: 32}}>{c.name}</b>
                    <span style={{fontSize: 22, color: fcStyle.mute}}>{c.n} tools</span>
                  </div>
                  <div style={{display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 16}}>
                    {c.tools.map(([t, d]) => (
                      <ToolTile key={t} name={t} desc={d} tint={c.tint} />
                    ))}
                  </div>
                </div>
              ))}
            </div>
          </div>
        </FcApp>
      </Frame>
      <Sticker at={10} x={1610} y={210} rot={7} size={80} bg="#7c5cf5">
        <span style={{fontVariantNumeric: 'tabular-nums', display: 'inline-block', minWidth: 150, textAlign: 'center'}}>{n}</span> tools
      </Sticker>
    </AbsoluteFill>
  );
};

// ---------- Title and ending ----------

const Words: React.FC<{text: string; at: number; size: number; grad?: string}> = ({text, at, size, grad}) => {
  const frame = useCurrentFrame();
  return (
    <div style={{fontSize: size, fontWeight: 850, letterSpacing: '-0.04em', lineHeight: 1.1, textAlign: 'center'}}>
      {text.split(' ').map((w, i) => {
        const p = lerp(frame, at + i * 3, at + i * 3 + 12);
        return (
          <span
            key={i}
            style={{
              display: 'inline-block',
              marginRight: size * 0.24,
              opacity: p,
              filter: `blur(${(1 - p) * 10}px)`,
              transform: `translateY(${(1 - p) * 26}px)`,
              ...(grad ? {backgroundImage: grad, WebkitBackgroundClip: 'text', backgroundClip: 'text', color: 'transparent', paddingBottom: 8} : {}),
            }}
          >
            {w}
          </span>
        );
      })}
    </div>
  );
};

// Little "website" chips that drift past: loading bars and upgrade nags, the things we're replacing.
const nags = ['Uploading… 37%', 'Upgrade to Pro', 'File too large', 'Please wait 2:59', 'Sign up to download', '1 free file left today'];

export const Title: React.FC<P> = () => {
  const frame = useCurrentFrame();
  const flip = 136;
  const gone = lerp(frame, flip, flip + 14);
  return (
    <AbsoluteFill>
      {nags.map((t, i) => {
        const y = 140 + ((i * 167) % 760);
        const x = ((i % 2 ? 1 : -1) * frame * (1.6 + i * 0.3)) % 2400;
        const left = i % 2 ? -400 + x : 2000 + x;
        return (
          <div
            key={t}
            style={{
              position: 'absolute',
              top: y,
              left,
              padding: '12px 24px',
              borderRadius: 14,
              background: 'rgba(255,255,255,.08)',
              border: '1.5px solid rgba(255,255,255,.14)',
              fontSize: 30,
              fontWeight: 700,
              color: 'rgba(255,255,255,.55)',
              opacity: 1 - gone,
              transform: `scale(${1 - gone * 0.4}) rotate(${gone * (i % 2 ? 20 : -20)}deg)`,
              textDecoration: frame > flip ? 'line-through' : 'none',
              whiteSpace: 'nowrap',
            }}
          >
            {t}
          </div>
        );
      })}
      <div style={{...center, flexDirection: 'column', gap: 26}}>
        <div style={{opacity: 1 - lerp(frame, flip - 6, flip + 4) * 0.55}}>
          <Words text="All those file tools on random websites?" at={8} size={84} />
        </div>
        <Words text="They live on your Mac now." at={flip} size={104} grad={gradGreen} />
      </div>
    </AbsoluteFill>
  );
};

export const Offline: React.FC<P> = () => {
  const frame = useCurrentFrame();
  const slash = lerp(frame, 14, 28);
  const plane = interpolate(frame, [30, 120], [-300, 2200], clamp);
  return (
    <AbsoluteFill>
      <div style={{...center, flexDirection: 'column', gap: 40}}>
        <div style={{position: 'relative', width: 260, height: 220}}>
          <svg width={260} height={220} viewBox="0 0 24 20" fill="none" stroke="#fff" strokeWidth={1.8} strokeLinecap="round">
            <path d="M2 7.5a14.5 14.5 0 0 1 20 0" opacity={0.9} />
            <path d="M5.2 11a10 10 0 0 1 13.6 0" opacity={0.9} />
            <path d="M8.4 14.4a5.4 5.4 0 0 1 7.2 0" opacity={0.9} />
            <circle cx="12" cy="17.6" r="1.2" fill="#fff" stroke="none" />
            <path d="M3 1.5 L21 19" stroke="#ff3b5c" strokeWidth={2.4} pathLength={1} strokeDasharray={1} strokeDashoffset={1 - slash} />
          </svg>
        </div>
        <div style={{display: 'flex', gap: 22}}>
          {['0 bytes uploaded', 'No account', 'Works on a plane'].map((t, i) => {
            const p = useSp(30 + i * 10);
            return (
              <div key={t} style={{fontSize: 40, fontWeight: 800, padding: '16px 30px', borderRadius: 999, background: i === 0 ? '#1fb56a' : 'rgba(255,255,255,.1)', border: '1.5px solid rgba(255,255,255,.18)', opacity: p, transform: `translateY(${(1 - p) * 30}px)`}}>
                {t}
              </div>
            );
          })}
        </div>
      </div>
      <svg style={{position: 'absolute', top: 120, left: plane}} width={180} height={90} viewBox="0 0 24 12">
        <path d="M1 6h7l4-5h2l-2 5h6l2-2h1.5l-1 3 1 3H21l-2-2h-6l2 5h-2l-4-5H1z" fill="#fff" />
      </svg>
    </AbsoluteFill>
  );
};

export const End: React.FC<P> = () => {
  const frame = useCurrentFrame();
  const p = useSp(4, 11);
  const q = lerp(frame, 26, 40);
  return (
    <AbsoluteFill style={{...center, flexDirection: 'column', gap: 28}}>
      <Img src={staticFile('brand/icon.svg')} style={{width: 220, height: 220, transform: `scale(${p}) rotate(${(1 - p) * -25}deg)`}} />
      <div style={{fontSize: 120, fontWeight: 900, letterSpacing: '-0.05em', opacity: p}}>FileCaddy</div>
      <div style={{fontSize: 50, fontWeight: 700, opacity: q, transform: `translateY(${(1 - q) * 20}px)`, color: 'rgba(255,255,255,.85)'}}>
        Every file tool. <span style={{backgroundImage: gradGreen, WebkitBackgroundClip: 'text', backgroundClip: 'text', color: 'transparent'}}>Right on your Mac.</span>
      </div>
      <div style={{fontSize: 40, fontWeight: 800, marginTop: 20, padding: '16px 40px', borderRadius: 999, background: '#fff', color: ink, opacity: lerp(frame, 44, 56)}}>filecaddy.app</div>
    </AbsoluteFill>
  );
};

// ---------- Animated tool beats ----------

const Doc: React.FC<{w: number; h: number; lines?: number; accent?: string; style?: React.CSSProperties; label?: string}> = ({w, h, lines = 7, accent = '#6d44e4', style, label}) => (
  <div style={{width: w, height: h, background: '#fff', borderRadius: 12, border: `1.5px solid ${line}`, boxShadow: '0 14px 30px rgba(20,30,50,.12)', padding: w * 0.1, boxSizing: 'border-box', position: 'relative', ...style}}>
    <div style={{height: h * 0.07, width: '55%', borderRadius: 4, background: accent, marginBottom: h * 0.06}} />
    {Array.from({length: lines}).map((_, i) => (
      <div key={i} style={{height: h * 0.035, width: `${[92, 80, 88, 70, 85, 60, 78, 90][i % 8]}%`, borderRadius: 3, background: 'rgba(17,20,24,.12)', marginBottom: h * 0.045}} />
    ))}
    {label && <div style={{position: 'absolute', right: 10, bottom: 10, fontSize: 18, fontWeight: 800, color: '#fff', background: accent, padding: '4px 10px', borderRadius: 8}}>{label}</div>}
  </div>
);

export const PdfDiet: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const s = interpolate(frame, [18, 60], [1, 0.62], clamp);
  const mb = interpolate(frame, [18, 60], [24.8, 3.1], clamp);
  return (
    <ToolCard tool="Compress PDF" cat="PDF" tint={['#a184f8', '#6d44e4']} dur={dur}>
      <div style={{...center, gap: 90}}>
        <div style={{transform: `scaleX(${s})`, transition: 'none'}}>
          <Doc w={300} h={390} label="PDF" />
        </div>
        <div style={{display: 'grid', gap: 18}}>
          <b style={{fontSize: 110, letterSpacing: '-0.04em', fontVariantNumeric: 'tabular-nums', color: ink, minWidth: 420}}>{mb.toFixed(1)} MB</b>
          <Bar p={lerp(frame, 18, 60)} color="#6d44e4" />
          <span style={{fontSize: 28, color: sub, fontWeight: 600}}>Same pages. Less baggage.</span>
        </div>
      </div>
    </ToolCard>
  );
};

export const ToWord: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const flip = lerp(frame, 30, 52);
  return (
    <ToolCard tool="PDF to Word" cat="PDF" tint={['#a184f8', '#6d44e4']} dur={dur}>
      <div style={{...center, gap: 60}}>
        <Doc w={300} h={390} label="PDF" />
        <svg width={120} height={60} viewBox="0 0 24 12">
          <path d="M1 6h19M15 1l6 5-6 5" fill="none" stroke="#c3c8d0" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" pathLength={1} strokeDasharray={1} strokeDashoffset={1 - lerp(frame, 14, 30)} />
        </svg>
        <div style={{transform: `perspective(900px) rotateY(${(1 - flip) * 90}deg)`, opacity: flip}}>
          <Doc w={300} h={390} accent="#2d6fe0" label="DOCX" />
        </div>
      </div>
      <div style={{position: 'absolute', bottom: 46, left: 0, right: 0, textAlign: 'center', fontSize: 30, fontWeight: 700, color: sub, opacity: lerp(frame, 56, 66)}}>
        Editable text, tables and all. Zero retyping.
      </div>
    </ToolCard>
  );
};

export const Merge: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const m = lerp(frame, 26, 60);
  const done = useSp(62);
  return (
    <ToolCard tool="Merge PDFs" cat="PDF" tint={['#a184f8', '#6d44e4']} dur={dur}>
      <div style={center}>
        {[0, 1, 2, 3, 4].map((i) => {
          const x = (i - 2) * 210 * (1 - m);
          const r = (i - 2) * 8 * (1 - m);
          const y = Math.sin(i * 1.7) * 40 * (1 - m) - i * 6 * m;
          return (
            <div key={i} style={{position: 'absolute', transform: `translate(${x + i * 6 * m}px, ${y}px) rotate(${r}deg)`}}>
              <Doc w={200} h={260} lines={5} accent={['#6d44e4', '#e0502f', '#2d7fe0', '#16a085', '#ec9a1c'][i]} />
            </div>
          );
        })}
      </div>
      <div style={{position: 'absolute', bottom: 50, left: 0, right: 0, display: 'flex', justifyContent: 'center'}}>
        <Done p={done} text="5 PDFs → 1 PDF, 23 pages" />
      </div>
    </ToolCard>
  );
};

// A simple illustrated portrait; the busy background wipes away to a transparency checkerboard.
export const Background: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const wipe = lerp(frame, 14, 44);
  const checker = 'repeating-conic-gradient(#e9ecf0 0% 25%, #fff 0% 50%) 0 0 / 40px 40px';
  return (
    <ToolCard tool="Remove Background" cat="Images" tint={['#62c3f5', '#2d7fe0']} dur={dur}>
      <div style={center}>
        <div style={{position: 'relative', width: 560, height: 520, borderRadius: 24, overflow: 'hidden', background: checker}}>
          <div style={{position: 'absolute', inset: 0, background: 'linear-gradient(160deg,#ffb35c,#ff6b8b 45%,#7c5cf5)', clipPath: `inset(0 0 0 ${wipe * 100}%)`}}>
            {[...Array(7)].map((_, i) => (
              <div key={i} style={{position: 'absolute', left: 40 + i * 75, top: 60 + (i % 3) * 90, width: 70, height: 70, borderRadius: 35, background: 'rgba(255,255,255,.25)'}} />
            ))}
          </div>
          <svg viewBox="0 0 200 200" style={{position: 'absolute', inset: 0, width: '100%', height: '100%'}}>
            <path d="M40 200c4-46 30-66 60-66s56 20 60 66z" fill="#2b2140" />
            <circle cx="100" cy="88" r="38" fill="#f2c4a0" />
            <path d="M62 84c0-30 18-46 40-46s38 14 38 40c-8-12-22-18-40-18s-30 10-38 24z" fill="#3a2a1a" />
            <circle cx="88" cy="92" r="3.5" fill="#2b2140" />
            <circle cx="112" cy="92" r="3.5" fill="#2b2140" />
            <path d="M90 106q10 8 20 0" stroke="#2b2140" strokeWidth={3} fill="none" strokeLinecap="round" />
          </svg>
          <div style={{position: 'absolute', top: 0, bottom: 0, left: `${wipe * 100}%`, width: 4, background: '#fff', boxShadow: '0 0 20px #fff', opacity: wipe > 0 && wipe < 1 ? 1 : 0}} />
        </div>
      </div>
    </ToolCard>
  );
};

export const Heic: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const colors = ['#ffb35c', '#6aa8ff', '#43d483', '#ff7ac6', '#7c5cf5', '#2ad1c0', '#ff6b6b', '#f7c24a'];
  const done = useSp(110);
  return (
    <ToolCard tool="HEIC to JPG" cat="Images" tint={['#62c3f5', '#2d7fe0']} dur={dur}>
      <div style={{...center, flexDirection: 'column', gap: 40}}>
        <div style={{display: 'grid', gridTemplateColumns: 'repeat(4, 200px)', gap: 24}}>
          {colors.map((c, i) => {
            const f = lerp(frame, 20 + i * 9, 32 + i * 9);
            return (
              <div key={i} style={{height: 150, borderRadius: 16, background: `linear-gradient(135deg, ${c}, #2b2140)`, position: 'relative', transform: `rotateY(${Math.sin(f * Math.PI) * 25}deg)`}}>
                <div style={{position: 'absolute', right: 10, bottom: 10, padding: '4px 12px', borderRadius: 8, fontSize: 20, fontWeight: 800, color: '#fff', background: f > 0.5 ? '#2d7fe0' : 'rgba(0,0,0,.45)'}}>{f > 0.5 ? 'JPG' : 'HEIC'}</div>
              </div>
            );
          })}
        </div>
        <Done p={done} text="8 photos. Windows-friendly." />
      </div>
    </ToolCard>
  );
};

// One waveform splits: the vocal track mutes, the instrumental keeps bouncing.
export const Karaoke: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const split = lerp(frame, 12, 34);
  const wave = (seed: number, amp: number, color: string, label: string, y: number, muted: boolean) => (
    <div style={{position: 'absolute', left: 120, right: 120, top: y, display: 'flex', alignItems: 'center', gap: 30}}>
      <b style={{width: 190, fontSize: 28, color: muted ? '#b0b6bf' : ink, textDecoration: muted ? 'line-through' : 'none'}}>{label}</b>
      <div style={{flex: 1, display: 'flex', alignItems: 'center', gap: 6, height: 140}}>
        {Array.from({length: 56}).map((_, i) => {
          const h = (Math.abs(Math.sin(i * 0.7 + seed + frame * 0.35)) * 0.7 + 0.3) * 120 * amp;
          return <div key={i} style={{flex: 1, height: Math.max(6, h), borderRadius: 4, background: color}} />;
        })}
      </div>
    </div>
  );
  const vocalAmp = interpolate(frame, [36, 56], [1, 0.06], clamp);
  return (
    <ToolCard tool="Vocal Remover" cat="Audio" tint={['#f7c24a', '#ec9a1c']} dur={dur}>
      {wave(0, 1, '#ec9a1c', 'Song', 250 - split * 140, false)}
      <div style={{opacity: split}}>{wave(2, vocalAmp, '#ff6b8b', 'Vocals', 250 + split * 0, frame > 50)}</div>
      <div style={{opacity: split}}>{wave(4, 1, '#43d483', 'Music', 250 + split * 140, false)}</div>
    </ToolCard>
  );
};

// A chunky, blurry little picture grows up into a sharp one.
export const Upscale: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const g = lerp(frame, 14, 50);
  const scene = (
    <svg viewBox="0 0 160 100" style={{width: '100%', height: '100%'}}>
      <defs>
        <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#ff9a6b" />
          <stop offset="1" stopColor="#ffd59a" />
        </linearGradient>
      </defs>
      <rect width="160" height="100" fill="url(#sky)" />
      <circle cx="112" cy="40" r="14" fill="#fff3c4" />
      <path d="M0 78 L40 44 L70 70 L100 40 L160 82 V100 H0z" fill="#7c5cf5" />
      <path d="M0 88 L50 66 L90 86 L130 64 L160 90 V100 H0z" fill="#2b2140" />
    </svg>
  );
  return (
    <ToolCard tool="Upscale Image" cat="Images" tint={['#62c3f5', '#2d7fe0']} dur={dur}>
      <div style={center}>
        <div style={{width: 320 + g * 480, height: 200 + g * 300, borderRadius: 18, overflow: 'hidden', filter: `blur(${(1 - g) * 7}px)`, boxShadow: '0 20px 50px rgba(20,30,50,.2)'}}>{scene}</div>
        <div style={{position: 'absolute', top: 40, right: 60, fontSize: 64, fontWeight: 900, color: '#2d7fe0', opacity: g, fontVariantNumeric: 'tabular-nums'}}>{(1 + g * 3).toFixed(1)}x</div>
      </div>
    </ToolCard>
  );
};

export const Gif: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const strip = lerp(frame, 6, 24);
  const pop = useSp(30, 8);
  const bounce = Math.abs(Math.sin(frame * 0.25)) * 40;
  return (
    <ToolCard tool="Video to GIF" cat="Video" tint={['#f58a6b', '#e0502f']} dur={dur}>
      <div style={{position: 'absolute', left: 0, right: 0, top: 70, display: 'flex', justifyContent: 'center', gap: 12, opacity: 1 - pop * 0.7}}>
        {Array.from({length: 6}).map((_, i) => (
          <div key={i} style={{width: 150, height: 100, borderRadius: 10, background: `linear-gradient(135deg,#f58a6b,#7c5cf5)`, transform: `translateX(${(1 - strip) * (i - 3) * 60}px)`, opacity: strip}} />
        ))}
      </div>
      <div style={{...center, top: 140}}>
        <div style={{position: 'relative', width: 420, height: 320, borderRadius: 24, background: 'linear-gradient(135deg,#ff7ac6,#ffb35c)', transform: `scale(${pop})`, display: 'grid', placeItems: 'center', overflow: 'hidden'}}>
          <svg width={160} height={160} viewBox="0 0 40 40" style={{transform: `translateY(${-bounce}px)`}}>
            <circle cx="20" cy="20" r="18" fill="#ffd54a" />
            <circle cx="14" cy="16" r="2.5" fill="#2b2140" />
            <circle cx="26" cy="16" r="2.5" fill="#2b2140" />
            <path d="M11 24q9 9 18 0" stroke="#2b2140" strokeWidth={2.6} fill="none" strokeLinecap="round" />
          </svg>
          <div style={{position: 'absolute', top: 16, left: 16, padding: '6px 14px', borderRadius: 10, background: '#fff', color: '#e0458f', fontWeight: 900, fontSize: 28}}>GIF</div>
        </div>
      </div>
    </ToolCard>
  );
};

export const Redact: React.FC<P> = ({dur}) => {
  const frame = useCurrentFrame();
  const rows = [
    {t: 'Tenant: Jordan Avery', hide: true},
    {t: 'Address: 42 Maple Street, Apt 7', hide: true},
    {t: 'Rent due: 1st of every month', hide: false},
    {t: 'Bank account: 0042 1987 5531', hide: true},
    {t: 'Signed: 12 December 2026', hide: false},
  ];
  let k = 0;
  return (
    <ToolCard tool="Redact PDF" cat="PDF" tint={['#a184f8', '#6d44e4']} dur={dur}>
      <div style={center}>
        <div style={{width: 760, padding: '44px 56px', borderRadius: 16, border: `1.5px solid ${line}`, boxShadow: '0 20px 50px rgba(20,30,50,.12)', display: 'grid', gap: 26}}>
          <b style={{fontSize: 34, letterSpacing: '-0.02em'}}>Lease agreement</b>
          {rows.map((r) => {
            const i = r.hide ? k++ : -1;
            const w = i >= 0 ? lerp(frame, 14 + i * 12, 26 + i * 12) : 0;
            const [label, value] = r.t.split(': ');
            return (
              <div key={r.t} style={{fontSize: 28, color: ink, position: 'relative'}}>
                <span style={{color: sub}}>{label}: </span>
                <span style={{position: 'relative'}}>
                  {value}
                  {r.hide && <span style={{position: 'absolute', left: -6, top: -2, bottom: -2, width: `calc(${w * 100}% + 12px)`, opacity: w > 0 ? 1 : 0, background: '#111', borderRadius: 4}} />}
                </span>
              </div>
            );
          })}
        </div>
      </div>
    </ToolCard>
  );
};

