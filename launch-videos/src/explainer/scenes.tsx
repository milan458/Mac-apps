import React from 'react';
import {AbsoluteFill, interpolate, useCurrentFrame} from 'remotion';
import {AppIcon} from '../components';
import {
  card,
  CheckIcon,
  Chip,
  clamp,
  Enter,
  FileTile,
  gradBlue,
  gradGreen,
  gradWarm,
  Headline,
  ink,
  Kind,
  lerp,
  line,
  red,
  SceneOut,
  sub,
  Tick,
  ToolHeader,
  useSp,
} from './kit';
import {ToolIcon, wall} from './icons';

type S = {dur: number};

const Center: React.FC<{children: React.ReactNode; top?: number; scale?: number}> = ({children, top = 120, scale = 1.14}) => (
  <div style={{position: 'absolute', inset: 0, paddingTop: top, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
    <div style={{transform: `scale(${scale})`}}>{children}</div>
  </div>
);

// ───────────────────────── Act 1: the problem ─────────────────────────

// A plain "new message" window. `state` 0 = typing, 1 = attached, 2 = too big.
const Compose: React.FC<{attachAt: number; errorAt?: number}> = ({attachAt, errorAt = 9999}) => {
  const frame = useCurrentFrame();
  const a = useSp(attachAt, 14);
  const err = useSp(errorAt, 12);
  const isErr = frame >= errorAt;
  const shake = frame >= errorAt && frame < errorAt + 14 ? Math.sin((frame - errorAt) * 2.3) * (14 - (frame - errorAt)) * 1.4 : 0;
  const body = 'Hi Sam, here is the final cut of the launch video.';
  const typed = body.slice(0, Math.floor(interpolate(frame, [10, 10 + body.length * 1.1], [0, body.length], clamp)));
  return (
    <div style={{...card, width: 1040, overflow: 'hidden', transform: `translateX(${shake}px)`}}>
      <div style={{display: 'flex', alignItems: 'center', gap: 10, padding: '18px 26px', borderBottom: `1.5px solid ${line}`, background: '#f7f8fa'}}>
        {['#ff5f57', '#febc2e', '#28c840'].map((c) => (
          <i key={c} style={{width: 14, height: 14, borderRadius: 7, background: c, display: 'block'}} />
        ))}
        <b style={{marginLeft: 16, fontSize: 22}}>New message</b>
      </div>
      {[
        ['To', 'Sam (client)'],
        ['Subject', 'Launch video, final cut'],
      ].map(([k, v]) => (
        <div key={k} style={{display: 'flex', gap: 16, padding: '18px 32px', borderBottom: `1.5px solid ${line}`, fontSize: 24}}>
          <span style={{color: sub, width: 100}}>{k}</span>
          <span style={{fontWeight: 600}}>{v}</span>
        </div>
      ))}
      <div style={{padding: '28px 32px', fontSize: 26, minHeight: 90}}>
        {typed}
        <span style={{opacity: frame % 30 < 15 ? 1 : 0}}>|</span>
      </div>
      <div style={{padding: '0 32px 26px', display: 'flex', alignItems: 'center', gap: 20}}>
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            gap: 16,
            padding: '14px 22px',
            borderRadius: 18,
            border: `2px solid ${isErr ? 'rgba(229,72,77,.6)' : line}`,
            background: isErr ? 'rgba(229,72,77,.06)' : '#fafbfc',
            opacity: Math.min(1, a * 1.4),
            transform: `translateY(${(1 - a) * -60}px) scale(${0.8 + a * 0.2})`,
          }}
        >
          <FileTile kind="video" size={48} />
          <div style={{display: 'grid'}}>
            <b style={{fontSize: 22}}>launch-demo.mov</b>
            <span style={{fontSize: 19, color: isErr ? red : sub, fontWeight: isErr ? 700 : 500}}>412 MB</span>
          </div>
        </div>
        <div style={{flex: 1}} />
        <div style={{padding: '14px 34px', borderRadius: 999, background: isErr ? '#c9ccd2' : '#2f6ff2', color: '#fff', fontWeight: 700, fontSize: 24}}>Send</div>
      </div>
      <div
        style={{
          height: interpolate(err, [0, 1], [0, 74]),
          overflow: 'hidden',
          background: 'rgba(229,72,77,.1)',
          color: '#c8333a',
          display: 'flex',
          alignItems: 'center',
          gap: 14,
          padding: '0 32px',
          fontSize: 23,
          fontWeight: 700,
        }}
      >
        <div style={{width: 34, height: 34, borderRadius: 17, background: red, color: '#fff', display: 'grid', placeItems: 'center', fontWeight: 900}}>!</div>
        Attachments over 25 MB can't be sent.
      </div>
    </div>
  );
};

export const SendOne: React.FC<S> = ({dur}) => (
  <SceneOut dur={dur}>
    <Headline parts={[{t: 'You just need to send'}, {t: 'one file.', g: gradBlue}]} at={2} />
    <Enter dur={dur + 20} at={6}>
      <Center>
        <Compose attachAt={46} />
      </Center>
    </Enter>
  </SceneOut>
);

export const TooBig: React.FC<S> = ({dur}) => (
  <SceneOut dur={dur}>
    <Headline parts={[{t: 'But it’s'}, {t: 'too big.', g: gradWarm}]} at={0} />
    <Center>
      <Compose attachAt={-100} errorAt={14} />
    </Center>
  </SceneOut>
);

const chores = [
  {t: 'Find a converter site', x: -560, y: -120, r: -4},
  {t: 'Upload 412 MB', x: -120, y: -190, r: 3},
  {t: 'Close three pop-ups', x: 380, y: -130, r: -3},
  {t: 'Make an account', x: -430, y: 110, r: 3},
  {t: 'Start a free trial', x: 20, y: 60, r: -2},
  {t: 'Download it again', x: 470, y: 110, r: 4},
  {t: 'It looks blurry', x: -80, y: 230, r: 2},
];

export const TakesTime: React.FC<S> = ({dur}) => {
  const frame = useCurrentFrame();
  const mins = Math.round(interpolate(frame, [20, 90], [0, 45], clamp));
  const clock = useSp(14, 16);
  return (
    <SceneOut dur={dur}>
      <Headline parts={[{t: 'Fixing it takes'}, {t: 'forever.', g: gradWarm}]} at={0} />
      <div style={{position: 'absolute', top: 250, left: 0, right: 0, display: 'flex', justifyContent: 'center', alignItems: 'center', gap: 18, opacity: clock}}>
        <svg width={46} height={46} viewBox="0 0 24 24" fill="none" stroke={sub} strokeWidth={2}>
          <circle cx="12" cy="12" r="9" />
          <path d={`M12 12 L${12 + 6 * Math.sin(frame / 6)} ${12 - 6 * Math.cos(frame / 6)}`} strokeLinecap="round" />
        </svg>
        <span style={{fontSize: 92, fontWeight: 800, letterSpacing: '-0.04em', fontVariantNumeric: 'tabular-nums', width: 110, textAlign: 'right'}}>{mins}</span>
        <span style={{fontSize: 26, color: sub, fontWeight: 600, lineHeight: 1.1}}>
          minutes,
          <br />
          every time
        </span>
      </div>
      <Center top={260}>
        <div style={{position: 'relative', width: 10, height: 10}}>
          {chores.map((c, i) => {
            const p = lerp(frame, 18 + i * 7, 34 + i * 7);
            const drift = Math.sin((frame + i * 20) / 22) * 6;
            return (
              <div
                key={c.t}
                style={{
                  ...card,
                  position: 'absolute',
                  left: c.x,
                  top: c.y + drift,
                  transform: `translate(-50%,-50%) rotate(${c.r}deg) scale(${0.7 + p * 0.3})`,
                  opacity: p,
                  padding: '16px 24px',
                  borderRadius: 18,
                  whiteSpace: 'nowrap',
                  display: 'flex',
                  alignItems: 'center',
                  gap: 14,
                  fontSize: 24,
                  fontWeight: 700,
                }}
              >
                <div style={{width: 30, height: 30, borderRadius: 8, background: 'rgba(240,102,43,.14)', color: '#e0582a', display: 'grid', placeItems: 'center', fontSize: 18}}>{i + 1}</div>
                {c.t}
              </div>
            );
          })}
        </div>
      </Center>
    </SceneOut>
  );
};

// ───────────────────────── Act 2: meet FileCaddy ─────────────────────────

export const Meet: React.FC<S> = ({dur}) => {
  const frame = useCurrentFrame();
  const a = useSp(0, 16);
  const b = useSp(10, 16);
  const c = useSp(26, 18);
  const wipe = lerp(frame, dur - 26, dur);
  return (
    <AbsoluteFill>
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', gap: 26}}>
        <div style={{fontSize: 32, color: sub, fontWeight: 600, opacity: a}}>Meet</div>
        <div style={{display: 'flex', alignItems: 'center', gap: 28, opacity: b, transform: `scale(${0.85 + b * 0.15})`}}>
          <AppIcon size={150} style={{filter: 'drop-shadow(0 24px 40px rgba(20,90,50,.3))'}} />
          <div style={{fontSize: 132, fontWeight: 800, letterSpacing: '-0.05em'}}>FileCaddy</div>
        </div>
        <div style={{fontSize: 46, fontWeight: 700, letterSpacing: '-0.02em', opacity: c, transform: `translateY(${(1 - c) * 20}px)`}}>
          Every file tool your Mac is{' '}
          <span style={{backgroundImage: gradGreen, WebkitBackgroundClip: 'text', backgroundClip: 'text', color: 'transparent'}}>missing.</span>
        </div>
      </AbsoluteFill>
      {/* Colour wipe into the walkthrough, like the reference's brand-colour panels. */}
      <div style={{position: 'absolute', left: 0, right: 0, bottom: 0, height: `${wipe * 100}%`, background: 'linear-gradient(160deg,#43d483,#13a05a)', borderTopRightRadius: 80}} />
      <div style={{position: 'absolute', right: 0, top: 0, width: `${lerp(frame, dur - 20, dur) * 100}%`, height: '100%', background: '#fbfcfd', borderBottomLeftRadius: 80, opacity: frame > dur - 20 ? 1 : 0}} />
    </AbsoluteFill>
  );
};

// ───────────────────────── Act 3: the walkthrough ─────────────────────────

export const tabs = ['Video', 'Audio', 'Images', 'PDF', 'Files'] as const;

export const TabBar: React.FC<{active: number; from: number; p: number}> = ({active, from, p}) => {
  const frame = useCurrentFrame();
  const slide = lerp(frame, 0, 12);
  const pos = from + (active - from) * slide;
  const w = 148;
  return (
    <div style={{position: 'absolute', top: 40, left: 0, right: 0, display: 'flex', justifyContent: 'center', opacity: p}}>
      <div style={{position: 'relative', display: 'flex', padding: 6, borderRadius: 999, background: 'rgba(255,255,255,.75)', border: `1.5px solid ${line}`, boxShadow: '0 8px 24px rgba(30,50,70,.08)'}}>
        <div style={{position: 'absolute', top: 6, left: 6 + pos * w, width: w, bottom: 6, borderRadius: 999, background: 'linear-gradient(180deg,#25b66c,#13a05a)', boxShadow: '0 6px 14px rgba(19,160,90,.3)'}} />
        {tabs.map((t, i) => (
          <div key={t} style={{position: 'relative', width: w, textAlign: 'center', padding: '10px 0', fontSize: 21, fontWeight: 700, color: Math.round(pos) === i ? '#fff' : sub}}>
            {t}
          </div>
        ))}
      </div>
    </div>
  );
};

const HEAD_TOP = 118;

export const VideoFit: React.FC<S> = ({dur}) => {
  const frame = useCurrentFrame();
  const t = lerp(frame, 40, 100);
  const v = 412 + (21.4 - 412) * t;
  const fits = useSp(102, 12);
  const presets = ['Email · 25 MB', 'Chat · 20 MB', 'Custom'];
  return (
    <SceneOut dur={dur}>
      <Headline parts={[{t: 'Any video,'}, {t: 'made to fit.', g: gradGreen}]} top={HEAD_TOP} />
      <Enter dur={dur + 20} at={4}>
        <Center top={150}>
          <div style={{...card, width: 1100, overflow: 'hidden'}}>
            <ToolHeader tool="Compress Video" kind="video" icon={<ToolIcon cat="video" glyph="shrink" size={44} />} right={<Chip tone="grey">On your Mac</Chip>} />
            <div style={{padding: '34px 40px', display: 'grid', gap: 30}}>
              <div style={{display: 'flex', alignItems: 'center', gap: 20}}>
                <FileTile kind="video" size={64} />
                <div style={{display: 'grid'}}>
                  <b style={{fontSize: 30}}>launch-demo.mov</b>
                  <span style={{fontSize: 22, color: sub}}>4K · 2 min 14 s</span>
                </div>
              </div>
              <div style={{display: 'flex', gap: 14}}>
                {presets.map((p, i) => (
                  <div
                    key={p}
                    style={{
                      padding: '12px 24px',
                      borderRadius: 14,
                      fontSize: 22,
                      fontWeight: 700,
                      border: `2px solid ${i === 0 && frame > 24 ? '#13a05a' : line}`,
                      background: i === 0 && frame > 24 ? 'rgba(19,160,90,.08)' : '#fff',
                      color: i === 0 && frame > 24 ? '#0f8a4c' : sub,
                    }}
                  >
                    {p}
                  </div>
                ))}
              </div>
              <div style={{height: 14, borderRadius: 7, background: 'rgba(17,20,24,.06)', overflow: 'hidden'}}>
                <div style={{width: `${t * 100}%`, height: '100%', background: 'linear-gradient(90deg,#25b66c,#1bb39b)'}} />
              </div>
              <div style={{display: 'flex', alignItems: 'baseline', gap: 26}}>
                <span style={{fontSize: 80, fontWeight: 800, letterSpacing: '-0.04em', color: '#b3b9c1', whiteSpace: 'nowrap'}}>412 MB</span>
                <span style={{fontSize: 60, color: '#b3b9c1'}}>→</span>
                <span style={{fontSize: 80, fontWeight: 800, letterSpacing: '-0.04em', color: t >= 1 ? '#0f8a4c' : ink, whiteSpace: 'nowrap', fontVariantNumeric: 'tabular-nums', width: 300, flexShrink: 0}}>{v >= 100 ? v.toFixed(0) : v.toFixed(1)} MB</span>
                <div style={{flex: 1}} />
                <div style={{opacity: Math.min(1, fits * 1.4), transform: `scale(${0.6 + fits * 0.4})`}}>
                  <Chip tone="green" style={{fontSize: 28, padding: '12px 24px', whiteSpace: 'nowrap'}}>
                    <CheckIcon size={26} /> Fits in an email
                  </Chip>
                </div>
              </div>
            </div>
          </div>
        </Center>
      </Enter>
    </SceneOut>
  );
};

const frameColors = ['#2d4a5e', '#3e6b7a', '#5e8f86', '#c98a5a', '#e2a86a', '#8b6bb5', '#5a5fa8', '#2f7a8a', '#4c9a74', '#d07a5c', '#a6597a', '#3b5c8a'];

export const MakeClips: React.FC<S> = ({dur}) => {
  const frame = useCurrentFrame();
  const ranges = [
    {a: 1, b: 3, at: 30},
    {a: 5, b: 7, at: 46},
    {a: 9, b: 11, at: 62},
  ];
  const playhead = interpolate(frame, [10, dur], [0, 1], clamp);
  return (
    <SceneOut dur={dur}>
      <Headline parts={[{t: 'The best moments,'}, {t: 'cut into clips.', g: gradGreen}]} top={HEAD_TOP} />
      <Enter dur={dur + 20} at={4}>
        <Center top={150}>
          <div style={{...card, width: 1240, overflow: 'hidden'}}>
            <ToolHeader tool="Make Clips" kind="video" icon={<ToolIcon cat="video" glyph="scissors" size={44} />} right={<Chip tone="blue">9:16 for Reels &amp; Shorts</Chip>} />
            <div style={{padding: '30px 36px', display: 'grid', gap: 30}}>
              <div style={{position: 'relative', display: 'flex', gap: 4, height: 96}}>
                {frameColors.map((c, i) => (
                  <div key={i} style={{flex: 1, borderRadius: 8, background: `linear-gradient(160deg,${c},${c}aa)`}} />
                ))}
                {ranges.map((r, i) => {
                  const p = lerp(frame, r.at, r.at + 12);
                  const unit = 100 / 12;
                  return (
                    <div
                      key={i}
                      style={{
                        position: 'absolute',
                        top: -6,
                        bottom: -6,
                        left: `${r.a * unit}%`,
                        width: `${(r.b - r.a + 1) * unit * p}%`,
                        border: '4px solid #f5c542',
                        borderRadius: 12,
                        background: 'rgba(245,197,66,.18)',
                        opacity: p > 0 ? 1 : 0,
                      }}
                    />
                  );
                })}
                <div style={{position: 'absolute', top: -14, bottom: -14, left: `${playhead * 100}%`, width: 4, borderRadius: 2, background: '#fff', boxShadow: '0 0 0 2px #111'}} />
              </div>
              <div style={{display: 'flex', gap: 30, justifyContent: 'center'}}>
                {ranges.map((r, i) => {
                  const p = useSp(r.at + 30, 13);
                  return (
                    <div key={i} style={{display: 'grid', gap: 10, justifyItems: 'center', opacity: Math.min(1, p * 1.4), transform: `translateY(${(1 - p) * 40}px)`}}>
                      <div style={{width: 150, height: 266, borderRadius: 18, background: `linear-gradient(170deg,${frameColors[r.a]},${frameColors[r.b]})`, position: 'relative', overflow: 'hidden'}}>
                        <div style={{position: 'absolute', left: '50%', top: '50%', transform: 'translate(-50%,-50%)', width: 0, height: 0, borderLeft: '26px solid rgba(255,255,255,.9)', borderTop: '16px solid transparent', borderBottom: '16px solid transparent'}} />
                      </div>
                      <b style={{fontSize: 21}}>clip-{i + 1}.mp4</b>
                    </div>
                  );
                })}
              </div>
            </div>
          </div>
        </Center>
      </Enter>
    </SceneOut>
  );
};

const transcript = [
  {t: '00:04', who: 'Sam', text: 'Love the new cut. Can we open on the drag-and-drop?'},
  {t: '00:11', who: 'You', text: 'Yes, and I’ll trim the intro to six seconds.'},
  {t: '00:17', who: 'Sam', text: 'Perfect. Send it over tonight.'},
];

export const Transcribe: React.FC<S> = ({dur}) => {
  const frame = useCurrentFrame();
  return (
    <SceneOut dur={dur}>
      <Headline parts={[{t: 'Every call,'}, {t: 'transcribed.', g: gradGreen}]} top={HEAD_TOP} />
      <Enter dur={dur + 20} at={4}>
        <Center top={150}>
          <div style={{...card, width: 1180, overflow: 'hidden'}}>
            <ToolHeader tool="Transcribe" kind="audio" icon={<ToolIcon cat="audio" glyph="transcript" size={44} />} right={<Chip tone="green">On-device AI · offline</Chip>} />
            <div style={{padding: '28px 36px', display: 'grid', gap: 24}}>
              <div style={{display: 'flex', alignItems: 'center', gap: 4, height: 80}}>
                {Array.from({length: 84}).map((_, i) => {
                  const played = i / 84 < interpolate(frame, [10, dur - 10], [0, 1], clamp);
                  const h = 14 + Math.abs(Math.sin(i * 0.7) * Math.cos(i * 0.23)) * 62;
                  return <div key={i} style={{flex: 1, height: h, borderRadius: 3, background: played ? '#f0a020' : 'rgba(17,20,24,.12)'}} />;
                })}
              </div>
              <div style={{display: 'grid', gap: 18}}>
                {transcript.map((l, i) => {
                  const start = 24 + i * 34;
                  const n = Math.floor(interpolate(frame, [start, start + l.text.length * 0.55], [0, l.text.length], clamp));
                  return (
                    <div key={i} style={{display: 'flex', gap: 22, fontSize: 27, opacity: frame >= start ? 1 : 0}}>
                      <span style={{color: '#9aa1ab', fontVariantNumeric: 'tabular-nums', width: 80}}>{l.t}</span>
                      <b style={{width: 64, color: l.who === 'You' ? '#0f8a4c' : '#2f5ed8'}}>{l.who}</b>
                      <span>{l.text.slice(0, n)}</span>
                    </div>
                  );
                })}
              </div>
              <div style={{display: 'flex', gap: 12}}>
                {['TXT', 'SRT', 'VTT'].map((x) => (
                  <Chip key={x}>{x}</Chip>
                ))}
                <Chip tone="grey">50+ languages</Chip>
              </div>
            </div>
          </div>
        </Center>
      </Enter>
    </SceneOut>
  );
};

const photoColors = [
  ['#f6b26b', '#e06666'],
  ['#6fa8dc', '#3d85c6'],
  ['#93c47d', '#38761d'],
  ['#ffd966', '#f1c232'],
  ['#8e7cc3', '#674ea7'],
  ['#76a5af', '#45818e'],
  ['#ea9999', '#cc4125'],
  ['#b6d7a8', '#6aa84f'],
];

export const Images: React.FC<S> = ({dur}) => {
  const frame = useCurrentFrame();
  const done = photoColors.filter((_, i) => frame >= 34 + i * 8).length;
  return (
    <SceneOut dur={dur}>
      <Headline parts={[{t: 'A whole folder of photos,'}, {t: 'in one go.', g: gradGreen}]} top={HEAD_TOP} />
      <Enter dur={dur + 20} at={4}>
        <Center top={150}>
          <div style={{...card, width: 1180, overflow: 'hidden'}}>
            <ToolHeader
              tool="HEIC to JPG"
              kind="image" icon={<ToolIcon cat="images" glyph="photo" size={44} />}
              right={
                <Chip tone={done === 8 ? 'green' : 'grey'}>
                  {done === 8 && <CheckIcon size={20} />}
                  {done} of 8 converted
                </Chip>
              }
            />
            <div style={{padding: 32, display: 'grid', gridTemplateColumns: 'repeat(4,1fr)', gap: 22}}>
              {photoColors.map(([a, b], i) => {
                const at = 34 + i * 8;
                const p = useSp(at, 12);
                const isDone = frame >= at;
                return (
                  <div key={i} style={{position: 'relative'}}>
                    <div style={{height: 160, borderRadius: 16, background: `linear-gradient(150deg,${a},${b})`, position: 'relative', overflow: 'hidden'}}>
                      <div style={{position: 'absolute', left: '18%', bottom: -30, width: '70%', height: 110, borderRadius: '50% 50% 0 0', background: 'rgba(255,255,255,.28)'}} />
                      <div style={{position: 'absolute', right: '18%', top: '18%', width: 34, height: 34, borderRadius: 17, background: 'rgba(255,255,255,.55)'}} />
                    </div>
                    <div style={{display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginTop: 10}}>
                      <span style={{fontSize: 19, fontWeight: 600}}>IMG_48{21 + i}</span>
                      <FileTile kind={isDone ? 'jpg' : 'image'} size={38} />
                    </div>
                    <div style={{position: 'absolute', top: 10, right: 10}}>
                      <Tick p={p} size={36} />
                    </div>
                  </div>
                );
              })}
            </div>
          </div>
        </Center>
      </Enter>
    </SceneOut>
  );
};

export const Pdf: React.FC<S> = ({dur}) => {
  const frame = useCurrentFrame();
  const pages = ['Proposal', 'Pricing', 'Contract'];
  const merge = lerp(frame, 26, 56);
  const sign = interpolate(frame, [64, 100], [0, 1], clamp);
  const shrink = lerp(frame, 104, 134);
  const size = 14.2 + (1.6 - 14.2) * shrink;
  const badge = useSp(136, 12);
  return (
    <SceneOut dur={dur}>
      <Headline parts={[{t: 'Merge, sign and shrink'}, {t: 'PDFs.', g: gradGreen}]} top={HEAD_TOP} />
      <Enter dur={dur + 20} at={4}>
        <Center top={170}>
          <div style={{position: 'relative', width: 1200, height: 600}}>
            {pages.map((p, i) => {
              const x0 = (i - 1) * 330;
              const x = x0 * (1 - merge) + (i - 1) * 14 * merge;
              const rot = (i - 1) * 6 * (1 - merge) + (i - 1) * 2 * merge;
              return (
                <div
                  key={p}
                  style={{
                    ...card,
                    position: 'absolute',
                    left: '50%',
                    top: -10,
                    width: 380,
                    height: 470,
                    marginLeft: -190 + x,
                    transform: `rotate(${rot}deg)`,
                    padding: 36,
                    display: 'grid',
                    alignContent: 'start',
                    gap: 16,
                    zIndex: i === 1 ? 3 : 1,
                  }}
                >
                  <div style={{display: 'flex', alignItems: 'center', gap: 14}}>
                    <FileTile kind="pdf" size={44} />
                    <b style={{fontSize: 28}}>{p}</b>
                  </div>
                  {Array.from({length: 7}).map((_, k) => (
                    <div key={k} style={{height: 12, borderRadius: 6, width: `${90 - (k % 3) * 18}%`, background: 'rgba(17,20,24,.07)'}} />
                  ))}
                </div>
              );
            })}
            {/* The signature, drawn on the top page once they're merged. */}
            <svg width={300} height={110} viewBox="0 0 300 110" style={{position: 'absolute', left: '50%', top: 360, marginLeft: -150, zIndex: 5}}>
              <path
                d="M10 70 C 40 10, 60 100, 90 55 S 130 20, 150 60 S 190 90, 210 50 S 250 30, 290 64"
                fill="none"
                stroke="#1d3fbf"
                strokeWidth={5}
                strokeLinecap="round"
                strokeDasharray={600}
                strokeDashoffset={600 * (1 - sign)}
              />
            </svg>
            <div style={{position: 'absolute', left: '50%', bottom: 0, transform: 'translateX(-50%)', zIndex: 6, display: 'flex', gap: 16, alignItems: 'center', opacity: merge}}>
              <div style={{...card, padding: '14px 26px', borderRadius: 999, display: 'flex', gap: 14, alignItems: 'center', fontSize: 26, fontWeight: 800, whiteSpace: 'nowrap'}}>
                <FileTile kind="pdf" size={36} /> launch-deal.pdf
                <span style={{color: shrink >= 1 ? '#0f8a4c' : sub, fontVariantNumeric: 'tabular-nums', width: 110, textAlign: 'right'}}>{size.toFixed(1)} MB</span>
              </div>
              <div style={{opacity: Math.min(1, badge * 1.4), transform: `scale(${0.6 + badge * 0.4})`}}>
                <Chip tone="green" style={{fontSize: 24, whiteSpace: 'nowrap'}}>
                  <CheckIcon size={22} /> Signed &amp; under 2 MB
                </Chip>
              </div>
            </div>
          </div>
        </Center>
      </Enter>
    </SceneOut>
  );
};

const renames = [
  ['IMG_4821.HEIC', 'launch-photo-01.jpg', 'Aug 14, 2026'],
  ['IMG_4822.HEIC', 'launch-photo-02.jpg', 'Aug 14, 2026'],
  ['Screen Recording 2026-…mov', 'launch-demo-short.mp4', 'Aug 15, 2026'],
  ['scan 3 (final) (2).pdf', 'launch-contract.pdf', 'Aug 16, 2026'],
  ['untitled folder 4.zip', 'launch-assets.zip', 'Aug 16, 2026'],
];

export const Files: React.FC<S> = ({dur}) => {
  const frame = useCurrentFrame();
  const kindsFor: Kind[] = ['image', 'image', 'mp4', 'pdf', 'zip'];
  return (
    <SceneOut dur={dur}>
      <Headline parts={[{t: 'Rename and tidy'}, {t: 'hundreds of files.', g: gradGreen}]} top={HEAD_TOP} />
      <Enter dur={dur + 20} at={4}>
        <Center top={150}>
          <div style={{...card, width: 1180, overflow: 'hidden'}}>
            <ToolHeader tool="Batch Rename" kind="zip" icon={<ToolIcon cat="files" glyph="tag" size={44} />} right={<Chip tone="grey">launch-{'{n}'} · dates from the photo</Chip>} />
            <div style={{padding: '10px 0'}}>
              {renames.map(([from, to, date], i) => {
                const at = 30 + i * 12;
                const p = lerp(frame, at, at + 14);
                return (
                  <div key={from} style={{display: 'flex', alignItems: 'center', gap: 22, padding: '16px 34px', borderBottom: i < renames.length - 1 ? `1.5px solid ${line}` : 'none'}}>
                    <FileTile kind={kindsFor[i]} size={42} />
                    <div style={{width: 430, position: 'relative', height: 34, fontSize: 25}}>
                      <span style={{position: 'absolute', color: '#9aa1ab', textDecoration: 'line-through', opacity: 1 - p, transform: `translateY(${-p * 20}px)`}}>{from}</span>
                      <b style={{position: 'absolute', opacity: p, transform: `translateY(${(1 - p) * 20}px)`}}>{to}</b>
                    </div>
                    <span style={{flex: 1, color: sub, fontSize: 22}}>{date}</span>
                    <Tick p={p} size={32} />
                  </div>
                );
              })}
            </div>
          </div>
        </Center>
      </Enter>
    </SceneOut>
  );
};

// ───────────────────────── Act 4: why it's different ─────────────────────────

const orbitFiles: Kind[] = ['video', 'pdf', 'image', 'audio', 'zip', 'srt', 'jpg', 'mp4'];

export const Private: React.FC<S> = ({dur}) => {
  const frame = useCurrentFrame();
  const center = useSp(6, 16);
  const cloud = useSp(70, 12);
  return (
    <SceneOut dur={dur}>
      <Headline parts={[{t: 'Nothing ever'}, {t: 'leaves your Mac.', g: gradGreen}]} top={110} />
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', paddingTop: 120}}>
        <div style={{position: 'relative', width: 10, height: 10}}>
          {[300, 420].map((r) => (
            <div key={r} style={{position: 'absolute', left: -r, top: -r * 0.62, width: r * 2, height: r * 1.24, borderRadius: '50%', border: `2px dashed rgba(17,20,24,.1)`, opacity: center}} />
          ))}
          {orbitFiles.map((k, i) => {
            const r = i % 2 ? 420 : 300;
            const ang = (i / orbitFiles.length) * Math.PI * 2 + frame / 70;
            const p = lerp(frame, 14 + i * 4, 30 + i * 4);
            return (
              <div key={i} style={{position: 'absolute', left: Math.cos(ang) * r * p, top: Math.sin(ang) * r * 0.62 * p, transform: 'translate(-50%,-50%)', opacity: p}}>
                <FileTile kind={k} size={96} style={{boxShadow: '0 16px 30px rgba(30,50,70,.18), inset 0 1px 0 rgba(255,255,255,.35)'}} />
              </div>
            );
          })}
          <div style={{position: 'absolute', transform: `translate(-50%,-50%) scale(${0.7 + center * 0.3})`, opacity: center, display: 'grid', justifyItems: 'center', gap: 14}}>
            <div style={{...card, padding: 26, borderRadius: 40}}>
              <AppIcon size={150} style={{filter: 'none'}} />
            </div>
          </div>
        </div>
      </AbsoluteFill>
      <div style={{position: 'absolute', bottom: 70, left: 0, right: 0, display: 'flex', justifyContent: 'center', gap: 16, opacity: Math.min(1, cloud * 1.4), transform: `translateY(${(1 - cloud) * 20}px)`}}>
        <Chip tone="green" style={{fontSize: 26, padding: '12px 26px'}}>
          <CheckIcon size={24} /> 0 uploads
        </Chip>
        <Chip tone="green" style={{fontSize: 26, padding: '12px 26px'}}>
          <CheckIcon size={24} /> Works offline
        </Chip>
        <Chip tone="green" style={{fontSize: 26, padding: '12px 26px'}}>
          <CheckIcon size={24} /> No account
        </Chip>
      </div>
    </SceneOut>
  );
};


export const Count: React.FC<S> = ({dur}) => {
  const frame = useCurrentFrame();
  return (
    <SceneOut dur={dur}>
      <Headline parts={[{t: '101 tools.'}, {t: 'One app.', g: gradGreen}]} top={96} size={84} />
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', paddingTop: 150}}>
        <div style={{display: 'flex', flexWrap: 'wrap', justifyContent: 'center', width: 13 * 72 + 12 * 14, gap: 14}}>
          {Array.from({length: 101}).map((_, i) => {
            const p = lerp(frame, 8 + i * 0.55, 22 + i * 0.55);
            const w = wall[i % wall.length];
            return <ToolIcon key={i} cat={w.cat} glyph={w.glyph} size={72} style={{opacity: p, transform: `scale(${0.4 + p * 0.6})`}} />;
          })}
        </div>
      </AbsoluteFill>
    </SceneOut>
  );
};

export const Tagline: React.FC<S> = ({dur}) => {
  const frame = useCurrentFrame();
  const rows: {t: string; g?: string; at: number}[] = [
    {t: 'Your files.', at: 4},
    {t: 'Fixed on your Mac.', g: gradGreen, at: 22},
    {t: 'In seconds.', g: gradBlue, at: 40},
  ];
  return (
    <SceneOut dur={dur}>
      {/* Soft rays behind the words */}
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', opacity: 0.5}}>
        <div style={{width: 1800, height: 1800, borderRadius: '50%', background: 'repeating-conic-gradient(from 0deg, rgba(67,212,131,.10) 0deg 3deg, transparent 3deg 12deg)', transform: `rotate(${frame / 8}deg)`, maskImage: 'radial-gradient(circle, #000 0%, transparent 60%)', WebkitMaskImage: 'radial-gradient(circle, #000 0%, transparent 60%)'}} />
      </AbsoluteFill>
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center'}}>
        <div style={{display: 'grid', justifyItems: 'center'}}>
          {rows.map((r) => {
            const p = lerp(frame, r.at, r.at + 16);
            return (
              <div
                key={r.t}
                style={{
                  fontSize: 110,
                  fontWeight: 800,
                  letterSpacing: '-0.045em',
                  lineHeight: 1.08,
                  opacity: p,
                  filter: `blur(${(1 - p) * 12}px)`,
                  transform: `translateY(${(1 - p) * 30}px)`,
                  ...(r.g ? {backgroundImage: r.g, WebkitBackgroundClip: 'text', backgroundClip: 'text', color: 'transparent', paddingBottom: 8} : {}),
                }}
              >
                {r.t}
              </div>
            );
          })}
        </div>
      </AbsoluteFill>
    </SceneOut>
  );
};

export const End: React.FC<S> = () => {
  const a = useSp(0, 16);
  const b = useSp(12, 16);
  const c = useSp(24, 18);
  const d = useSp(36, 18);
  return (
    <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', gap: 30}}>
      <div style={{display: 'flex', alignItems: 'center', gap: 28, opacity: a, transform: `scale(${0.85 + a * 0.15})`}}>
        <AppIcon size={140} style={{filter: 'drop-shadow(0 24px 40px rgba(20,90,50,.3))'}} />
        <div style={{fontSize: 120, fontWeight: 800, letterSpacing: '-0.05em'}}>FileCaddy</div>
      </div>
      <div style={{fontSize: 44, fontWeight: 700, letterSpacing: '-0.02em', opacity: b, transform: `translateY(${(1 - b) * 20}px)`}}>
        101 Mac file tools.{' '}
        <span style={{backgroundImage: gradGreen, WebkitBackgroundClip: 'text', backgroundClip: 'text', color: 'transparent'}}>Pay once.</span>
      </div>
      <div style={{display: 'flex', gap: 18, alignItems: 'center', opacity: c, transform: `translateY(${(1 - c) * 20}px)`, marginTop: 10}}>
        <div style={{padding: '18px 42px', borderRadius: 999, background: ink, color: '#fff', fontSize: 38, fontWeight: 800}}>filecaddy.app</div>
        <div style={{padding: '16px 30px', borderRadius: 999, border: '2px solid rgba(19,160,90,.45)', color: '#0f8a4c', fontSize: 30, fontWeight: 700}}>Code LAUNCH · 20% off</div>
      </div>
      <div style={{fontSize: 26, color: sub, fontWeight: 600, opacity: d}}>No subscription · Nothing uploaded · 7-day refund</div>
    </AbsoluteFill>
  );
};
