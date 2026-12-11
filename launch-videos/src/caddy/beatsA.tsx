import React from 'react';
import {AbsoluteFill, interpolate, useCurrentFrame} from 'remotion';
import {ToolIcon} from '../explainer/icons';
import {
  Beat,
  Bubble,
  Caddy,
  Chat,
  Check,
  clamp,
  Count,
  Cursor,
  DocIcon,
  ease,
  easeInOut,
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

const center: React.CSSProperties = {position: 'absolute', left: '50%', top: '50%', transform: 'translate(-50%,-50%)'};

// ---------- 1. Tee off ----------
export const B01: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const drag = easeInOut(interpolate(frame, [26, 78], [0, 1], clamp));
  const fx = interpolate(drag, [0, 1], [1560, 930]);
  const fy = interpolate(drag, [0, 1], [980, 742]);
  const over = frame > 66 && frame < 92;
  const dropped = frame >= 86;
  const drop = lerp(frame, 86, 96);
  const zoneIn = useSp(14);
  return (
    <Beat dur={dur} inF={14}>
      <Stage gy={40}>
        <Title text="Tee off, **Maya**." at={8} top={90} size={64} />
        <Caddy texts={[{at: 0, text: 'CADDY'}]} size={250} style={{position: 'absolute', left: 960, top: 220, transform: 'translateX(-50%)'}} />
        <div
          style={{
            ...glass,
            position: 'absolute',
            left: 960 - 430,
            top: 690,
            width: 860,
            height: 130,
            borderRadius: 34,
            display: 'flex',
            alignItems: 'center',
            gap: 22,
            padding: '0 34px',
            boxSizing: 'border-box',
            outline: over ? `4px solid ${green}` : '2px dashed rgba(31,157,87,.35)',
            outlineOffset: -10,
            opacity: zoneIn,
            transform: `translateY(${(1 - zoneIn) * 30}px) scale(${over ? 1.03 : 1})`,
          }}
        >
          {dropped ? (
            <>
              <FolderIcon size={74} style={{transform: `scale(${0.6 + drop * 0.4})`}} />
              <div style={{fontSize: 34, fontWeight: 650}}>Downloads</div>
              <div style={{flex: 1}} />
              <div style={{width: 64, height: 64, borderRadius: 32, background: green, display: 'grid', placeItems: 'center', boxShadow: '0 10px 24px rgba(31,157,87,.4)'}}>
                <svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round">
                  <path d="M5 12h14M13 6l6 6-6 6" />
                </svg>
              </div>
            </>
          ) : (
            <div style={{fontSize: 32, color: sub, fontWeight: 500, width: '100%', textAlign: 'center'}}>Drop a file or folder</div>
          )}
        </div>
        {!dropped && (
          <div style={{position: 'absolute', left: fx - 55, top: fy - 50, transform: `rotate(${(1 - drag) * -8}deg) scale(${over ? 0.9 : 1})`}}>
            <FolderIcon size={110} />
            <div style={{fontSize: 20, fontWeight: 600, textAlign: 'center', marginTop: 4}}>Downloads</div>
          </div>
        )}
        <Cursor x={dropped ? 1000 + (frame - 86) * 2 : fx + 10} y={dropped ? 760 + (frame - 86) * 1.2 : fy} />
      </Stage>
    </Beat>
  );
};

// ---------- 2. Reading ----------
const flyers: {kind: Kind; name: string}[] = [
  {kind: 'pdf', name: 'lease-final.pdf'},
  {kind: 'mov', name: 'screen-rec.mov'},
  {kind: 'heic', name: 'IMG_4211.HEIC'},
  {kind: 'zip', name: 'fonts.zip'},
  {kind: 'docx', name: 'CV-2026.docx'},
  {kind: 'png', name: 'Screenshot.png'},
  {kind: 'm4a', name: 'memo-03.m4a'},
  {kind: 'jpg', name: 'passport.jpg'},
  {kind: 'mp4', name: 'podcast-ep4.mp4'},
  {kind: 'pdf', name: 'invoice-0312.pdf'},
  {kind: 'gif', name: 'reaction.gif'},
  {kind: 'heic', name: 'IMG_5120.HEIC'},
  {kind: 'docx', name: 'notes.docx'},
  {kind: 'mov', name: 'trip.mov'},
  {kind: 'pdf', name: 'tax-2025.pdf'},
  {kind: 'zip', name: 'export.zip'},
];

export const FileCard: React.FC<{kind: Kind; name: string; size?: string; scale?: number; style?: React.CSSProperties}> = ({kind, name, size, scale = 1, style}) => (
  <div style={{...glass, borderRadius: 24 * scale, padding: `${16 * scale}px ${22 * scale}px`, display: 'flex', alignItems: 'center', gap: 16 * scale, ...style}}>
    <DocIcon kind={kind} size={52 * scale} />
    <div>
      <div style={{fontSize: 24 * scale, fontWeight: 650, whiteSpace: 'nowrap'}}>{name}</div>
      {size && <div style={{fontSize: 20 * scale, color: sub, fontVariantNumeric: 'tabular-nums'}}>{size}</div>}
    </div>
  </div>
);

export const B02: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  return (
    <Beat dur={dur} inF={6}>
      <Stage glow={1.2} gy={42}>
        <AbsoluteFill style={{perspective: 900}}>
          {flyers.map((f, i) => {
            const t = (frame + i * 7) / 60;
            const z = interpolate(t % 1, [0, 1], [-1800, 700]);
            const ang = (i / flyers.length) * Math.PI * 2 + i;
            const r = 520 + (i % 3) * 120;
            const x = 960 + Math.cos(ang) * r * 1.3;
            const y = 470 + Math.sin(ang) * r * 0.7;
            const blur = z > 200 ? (z - 200) / 40 : z < -1000 ? (-1000 - z) / 120 : 0;
            const op = interpolate(z, [-1800, -1300, 500, 700], [0, 1, 1, 0], clamp);
            return (
              <div key={i} style={{position: 'absolute', left: x, top: y, transform: `translate(-50%,-50%) translateZ(${z}px)`, filter: blur ? `blur(${blur}px)` : undefined, opacity: op}}>
                <FileCard kind={f.kind} name={f.name} />
              </div>
            );
          })}
        </AbsoluteFill>
        <Caddy
          texts={[
            {at: 0, text: 'DOWNLOADS'},
            {at: 48, text: 'READY'},
          ]}
          size={260}
          style={{position: 'absolute', left: 960, top: 190, transform: 'translateX(-50%)'}}
        />
        <div style={{position: 'absolute', top: 760, left: 0, right: 0, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 14}}>
          <div style={{fontFamily: '"SF Mono", Menlo, monospace', fontSize: 26, color: sub, whiteSpace: 'nowrap'}}>
            Reading ~/Downloads · <Count from={0} to={2431} at={0} dur={48} style={{color: ink, fontWeight: 700}} /> files
          </div>
          <div style={{width: 420, height: 8, borderRadius: 4, background: 'rgba(0,0,0,.07)', overflow: 'hidden'}}>
            <div style={{width: `${lerp(frame, 0, 48) * 100}%`, height: '100%', background: green}} />
          </div>
        </div>
      </Stage>
    </Beat>
  );
};

// ---------- 3. What's in there ----------
const Box: React.FC = () => (
  <div style={{position: 'absolute', left: 960 - 330, top: 760, width: 660, height: 260}}>
    <div style={{position: 'absolute', inset: 0, borderRadius: 30, background: 'linear-gradient(180deg,#2bb468,#137a40)', boxShadow: '0 40px 70px rgba(14,90,45,.35), inset 0 2px 0 rgba(255,255,255,.4)'}} />
    <div style={{position: 'absolute', left: 40, top: 34, color: '#fff', fontSize: 40, fontWeight: 800, letterSpacing: -0.5}}>Downloads</div>
    <div style={{position: 'absolute', left: 40, top: 92, color: 'rgba(255,255,255,.8)', fontSize: 24}}>2,431 files · read by Caddy</div>
  </div>
);

const RiseCard: React.FC<{at: number; until: number; children: React.ReactNode}> = ({at, until, children}) => {
  const frame = useCurrentFrame();
  const p = useSp(at, 15, 0.7);
  const gone = lerp(frame, until, until + 10);
  if (frame < at) return null;
  return (
    <div
      style={{
        ...glass,
        position: 'absolute',
        left: 960 - 330,
        top: 170,
        width: 660,
        height: 560,
        boxSizing: 'border-box',
        padding: 40,
        transform: `translateY(${(1 - p) * 420 - gone * 120}px) scale(${1 - gone * 0.15}) rotateX(${(1 - p) * 20}deg)`,
        opacity: Math.min(1, p * 2) * (1 - gone),
        filter: gone ? `blur(${gone * 10}px)` : undefined,
      }}
    >
      {children}
    </div>
  );
};

const CardHead: React.FC<{title: string}> = ({title}) => (
  <div style={{display: 'flex', alignItems: 'center', gap: 12, fontSize: 30, fontWeight: 750, marginBottom: 28}}>
    <span style={{width: 12, height: 12, borderRadius: 6, background: green}} />
    {title}
  </div>
);

const Row: React.FC<{left: React.ReactNode; right: React.ReactNode}> = ({left, right}) => (
  <div style={{display: 'flex', alignItems: 'center', gap: 16, padding: '13px 0', borderBottom: '1px solid rgba(0,0,0,.06)', fontSize: 27}}>
    {left}
    <div style={{flex: 1}} />
    <div style={{fontWeight: 700, fontVariantNumeric: 'tabular-nums'}}>{right}</div>
  </div>
);

export const B03: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const segs = [
    {c: '#2d7fe0', w: 0.34, l: 'Photos'},
    {c: '#e0502f', w: 0.4, l: 'Videos'},
    {c: '#6d44e4', w: 0.12, l: 'PDFs'},
    {c: '#16a085', w: 0.14, l: 'Other'},
  ];
  return (
    <Beat dur={dur}>
      <Stage gy={60}>
        <RiseCard at={4} until={36}>
          <CardHead title="File types" />
          <Row left={<><DocIcon kind="heic" size={40} /> Photos</>} right="1,204" />
          <Row left={<><DocIcon kind="pdf" size={40} /> PDFs</>} right="412" />
          <Row left={<><DocIcon kind="docx" size={40} /> Docs</>} right="388" />
          <Row left={<><DocIcon kind="mov" size={40} /> Videos</>} right="96" />
        </RiseCard>
        <RiseCard at={38} until={68}>
          <CardHead title="Space" />
          <div style={{fontSize: 120, fontWeight: 800, letterSpacing: -4}}>
            <Count from={0} to={38.6} decimals={1} at={40} dur={22} suffix=" GB" />
          </div>
          <div style={{display: 'flex', height: 30, borderRadius: 15, overflow: 'hidden', margin: '30px 0 22px'}}>
            {segs.map((s, i) => (
              <div key={i} style={{width: `${s.w * 100 * lerp(frame, 44 + i * 3, 60 + i * 3)}%`, background: s.c}} />
            ))}
          </div>
          <div style={{display: 'flex', gap: 22, fontSize: 22, color: sub}}>
            {segs.map((s, i) => (
              <span key={i} style={{display: 'flex', alignItems: 'center', gap: 8}}>
                <span style={{width: 12, height: 12, borderRadius: 4, background: s.c}} />
                {s.l}
              </span>
            ))}
          </div>
        </RiseCard>
        <RiseCard at={70} until={dur + 20}>
          <CardHead title="Your Mac" />
          <Row left={<><ToolIcon cat="files" glyph="checksum" size={44} /> Duplicates</>} right="3.1 GB" />
          <Row left={<><ToolIcon cat="video" glyph="shrink" size={44} /> Large files</>} right="22.0 GB" />
          <Row left={<><ToolIcon cat="files" glyph="zip" size={44} /> Old installers</>} right="4.4 GB" />
          <Row left={<><ToolIcon cat="images" glyph="snip" size={44} /> Screenshots</>} right="212" />
        </RiseCard>
        <Box />
      </Stage>
    </Beat>
  );
};

// ---------- 5. The heavy ones ----------
const heavy: {kind: Kind; name: string; size: string}[] = [
  {kind: 'mov', name: 'trip-4k.mov', size: '3.2 GB'},
  {kind: 'zip', name: 'Xcode_old.xip', size: '2.9 GB'},
  {kind: 'mp4', name: 'podcast-ep4.mp4', size: '1.6 GB'},
  {kind: 'mov', name: 'pitch-video.mov', size: '1.2 GB'},
  {kind: 'pdf', name: 'lease-scan.pdf', size: '48 MB'},
  {kind: 'zip', name: 'photos-backup.zip', size: '6.1 GB'},
  {kind: 'mov', name: 'wedding-raw.mov', size: '5.4 GB'},
  {kind: 'heic', name: 'IMG_4211.HEIC', size: '3.4 MB'},
];

const Thumb: React.FC<{variant: 'screen' | 'video' | 'photo' | 'pdf'; w: number; h: number; style?: React.CSSProperties}> = ({variant, w, h, style}) => {
  const base: React.CSSProperties = {width: w, height: h, borderRadius: 18, overflow: 'hidden', position: 'relative', flexShrink: 0, ...style};
  if (variant === 'pdf')
    return (
      <div style={{...base, background: '#fff', border: '1px solid #e6e3dc', padding: w * 0.1, boxSizing: 'border-box'}}>
        <div style={{height: h * 0.07, width: '60%', background: '#2b2f33', borderRadius: 4, marginBottom: h * 0.05}} />
        {Array.from({length: 9}).map((_, i) => (
          <div key={i} style={{height: h * 0.035, width: `${[96, 88, 92, 70, 94, 85, 90, 60, 80][i]}%`, background: '#d9d6cf', borderRadius: 3, marginBottom: h * 0.035}} />
        ))}
      </div>
    );
  if (variant === 'photo')
    return (
      <div style={{...base, background: 'linear-gradient(180deg,#9fd3ff 0%,#ffe2b8 60%)'}}>
        <div style={{position: 'absolute', left: '62%', top: '18%', width: w * 0.16, height: w * 0.16, borderRadius: '50%', background: '#ffd26a'}} />
        <svg width={w} height={h} viewBox="0 0 100 100" preserveAspectRatio="none" style={{position: 'absolute', inset: 0}}>
          <path d="M0 78 L28 42 L46 64 L64 36 L100 80 L100 100 L0 100z" fill="#3f8f6a" />
          <path d="M0 88 L30 66 L60 84 L100 70 L100 100 L0 100z" fill="#2c6e50" />
        </svg>
      </div>
    );
  // screen recording / video
  return (
    <div style={{...base, background: variant === 'screen' ? 'linear-gradient(135deg,#2b3a55,#141b2b)' : 'linear-gradient(135deg,#ff9a6b,#7b4ae2)'}}>
      {variant === 'screen' && (
        <div style={{position: 'absolute', left: '8%', top: '12%', right: '8%', bottom: '12%', borderRadius: 10, background: 'rgba(255,255,255,.1)', border: '1px solid rgba(255,255,255,.2)'}}>
          <div style={{display: 'flex', gap: 6, padding: 10}}>
            {['#ff5f57', '#febc2e', '#28c840'].map((c) => (
              <span key={c} style={{width: 10, height: 10, borderRadius: 5, background: c}} />
            ))}
          </div>
        </div>
      )}
      <div style={{position: 'absolute', left: '50%', top: '50%', width: w * 0.18, height: w * 0.18, transform: 'translate(-50%,-50%)', borderRadius: '50%', background: 'rgba(255,255,255,.9)', display: 'grid', placeItems: 'center'}}>
        <svg width={w * 0.07} height={w * 0.07} viewBox="0 0 10 10">
          <path d="M2 1l7 4-7 4z" fill="#222" />
        </svg>
      </div>
    </div>
  );
};

export const B05: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const slide = interpolate(frame, [0, 60], [300, -1500], clamp);
  const hero = useSp(46, 15, 0.8);
  const rowOut = lerp(frame, 44, 58);
  return (
    <Beat dur={dur}>
      <Stage>
        <Title text="Finding the **heavy ones**" at={2} top={100} />
        <div style={{position: 'absolute', top: 400, left: slide, display: 'flex', gap: 34, opacity: 1 - rowOut, filter: `blur(${rowOut * 14 + Math.abs(interpolate(frame, [0, 30, 60], [6, 0, 6], clamp))}px)`}}>
          {heavy.map((h, i) => (
            <div key={i} style={{...glass, width: 330, padding: 18, boxSizing: 'border-box', transform: `perspective(900px) rotateY(${(i % 2 ? -1 : 1) * 10}deg)`}}>
              <Thumb variant={h.kind === 'pdf' ? 'pdf' : h.kind === 'heic' ? 'photo' : 'video'} w={294} h={180} />
              <div style={{display: 'flex', alignItems: 'center', gap: 10, marginTop: 14}}>
                <DocIcon kind={h.kind} size={30} />
                <div style={{fontSize: 21, fontWeight: 650}}>{h.name}</div>
              </div>
              <div style={{fontSize: 20, color: sub, marginTop: 4}}>{h.size}</div>
            </div>
          ))}
        </div>
        {frame >= 46 && (
          <div style={{position: 'absolute', left: 960, top: 560, transform: `translate(-50%,-50%) scale(${0.7 + hero * 0.3})`, opacity: hero, display: 'flex', gap: 40, alignItems: 'center'}}>
            <div style={{...glass, padding: 22}}>
              <Thumb variant="screen" w={560} h={340} />
              <div style={{display: 'flex', alignItems: 'center', gap: 12, marginTop: 18}}>
                <DocIcon kind="mov" size={40} />
                <div style={{fontSize: 27, fontWeight: 700}}>screen-recording-final-FINAL.mov</div>
              </div>
            </div>
            <div style={{...glass, padding: '30px 38px', width: 380, boxSizing: 'border-box'}}>
              <div style={{fontSize: 22, color: sub, fontWeight: 600}}>Size on disk</div>
              <div style={{fontSize: 92, fontWeight: 800, letterSpacing: -3, margin: '4px 0'}}>
                <Count from={4.61} to={4.82} decimals={2} at={52} dur={50} suffix=" GB" />
              </div>
              <div style={{fontSize: 24, fontWeight: 600}}>
                <Rich text="This one's **eating your disk**." />
              </div>
            </div>
          </div>
        )}
      </Stage>
    </Beat>
  );
};

// ---------- 6. Upload limits ----------
const limits = [
  {name: 'Gmail attachment', limit: '25 MB', icon: 'mail', c: ['#ff8a7a', '#e5484d']},
  {name: 'Discord upload', limit: '10 MB', icon: 'chat', c: ['#9b8cff', '#5b4ae0']},
  {name: 'WhatsApp video', limit: '2 GB', icon: 'phone', c: ['#5fe08f', '#1fae5a']},
  {name: 'Visa portal photo', limit: '2 MB', icon: 'bank', c: ['#ffc65a', '#e89a12']},
];
const LimitGlyph: React.FC<{icon: string}> = ({icon}) => {
  const S = {fill: 'none', stroke: '#fff', strokeWidth: 2, strokeLinecap: 'round', strokeLinejoin: 'round'} as const;
  const g: Record<string, React.ReactNode> = {
    mail: (
      <>
        <rect x="3" y="5" width="18" height="14" rx="3" {...S} />
        <path d="M4 7l8 6 8-6" {...S} />
      </>
    ),
    chat: <path d="M4 5h16v11H9l-5 4z" {...S} />,
    phone: <rect x="7" y="2.5" width="10" height="19" rx="2.5" {...S} />,
    bank: <path d="M3 9l9-5 9 5M5 10v8M10 10v8M14 10v8M19 10v8M3 20h18" {...S} />,
  };
  return (
    <svg width="40" height="40" viewBox="0 0 24 24">
      {g[icon]}
    </svg>
  );
};

export const B06: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const saved = useSp(58);
  return (
    <Beat dur={dur}>
      <Stage>
        <Title text="Checking **40+** upload limits" at={2} top={100} />
        <div style={{position: 'absolute', top: 330, left: 0, right: 0, display: 'flex', justifyContent: 'center', gap: 28}}>
          {limits.map((l, i) => {
            const p = useSp(8 + i * 8);
            const hi = i === 0 && frame > 44;
            return (
              <div
                key={i}
                style={{
                  ...glass,
                  width: 330,
                  padding: 30,
                  boxSizing: 'border-box',
                  opacity: p,
                  transform: `translateY(${(1 - p) * 80 + (hi ? -18 : 0)}px) rotate(${(i - 1.5) * 2.5 * (1 - p)}deg) scale(${hi ? 1.06 : 1})`,
                  outline: hi ? `3px solid ${green}` : undefined,
                }}
              >
                <div style={{width: 72, height: 72, borderRadius: 20, background: `linear-gradient(180deg,${l.c[0]},${l.c[1]})`, display: 'grid', placeItems: 'center', boxShadow: 'inset 0 1px 0 rgba(255,255,255,.4)'}}>
                  <LimitGlyph icon={l.icon} />
                </div>
                <div style={{fontSize: 26, fontWeight: 650, marginTop: 22, color: sub}}>{l.name}</div>
                <div style={{fontSize: 64, fontWeight: 800, letterSpacing: -2}}>{l.limit}</div>
                <div style={{fontSize: 21, color: sub}}>max size</div>
              </div>
            );
          })}
        </div>
        <div style={{position: 'absolute', top: 790, left: 0, right: 0, display: 'flex', justifyContent: 'center', opacity: saved, transform: `translateY(${(1 - saved) * 20}px)`}}>
          <Pill>
            <Check size={30} /> Saved as presets
          </Pill>
        </div>
      </Stage>
    </Beat>
  );
};

// ---------- 7. Top 3 chores ----------
const chores = [
  {title: 'Shrink for email', cat: 'video' as const, glyph: 'shrink', a: 'Done 14 times this month', b: 'Usually a 1 GB video'},
  {title: 'Turn into PDF', cat: 'pdf' as const, glyph: 'doc', a: 'Scans, Word docs, photos', b: 'Every Friday'},
  {title: 'Sign and send', cat: 'files' as const, glyph: 'sign', a: 'Leases, invoices, forms', b: 'No printer needed'},
];

const ChoreCard: React.FC<{c: (typeof chores)[number]; big: boolean}> = ({c, big}) => (
  <div style={{...glass, width: 300, height: 380, boxSizing: 'border-box', padding: 30, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: 26, boxShadow: big ? '0 40px 90px rgba(31,157,87,.35), 0 0 0 3px rgba(67,212,131,.7)' : glass.boxShadow}}>
    <ToolIcon cat={c.cat} glyph={c.glyph} size={150} />
    <div style={{fontSize: 32, fontWeight: 750, textAlign: 'center'}}>{c.title}</div>
  </div>
);

export const B07: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const spot = frame < 30 ? -1 : Math.min(2, Math.floor((frame - 30) / 48));
  return (
    <Beat dur={dur}>
      <Stage>
        <Title text="Your top 3 **chores**" at={2} top={100} />
        {chores.map((c, i) => {
          const isSpot = spot === i;
          const sp = isSpot ? ease((frame - 30 - i * 48) / 12) : spot > i ? 1 - ease((frame - 30 - (i + 1) * 48) / 12) : 0;
          const baseX = 960 + (i - 1) * 380;
          const x = interpolate(sp, [0, 1], [baseX, 960]);
          const y = interpolate(sp, [0, 1], [560, 540]);
          const s = interpolate(sp, [0, 1], [0.72, 1.15]);
          const enter = useSp(6 + i * 6);
          const others = spot >= 0 && !isSpot ? 0.55 : 1;
          return (
            <div key={i} style={{position: 'absolute', left: x, top: y, transform: `translate(-50%,-50%) scale(${s * (0.6 + enter * 0.4)})`, opacity: enter * others, zIndex: isSpot ? 5 : 1, filter: spot >= 0 && !isSpot ? 'blur(3px)' : undefined}}>
              <ChoreCard c={c} big={isSpot} />
            </div>
          );
        })}
        {spot >= 0 && (
          <>
            {[chores[spot].a, chores[spot].b].map((t, j) => {
              const p = ease((frame - 36 - spot * 48 - j * 5) / 10);
              return (
                <div key={`${spot}-${j}`} style={{position: 'absolute', top: j ? 790 : 300, left: j ? 1050 : undefined, right: j ? undefined : 1050, opacity: p, transform: `translateX(${(1 - p) * (j ? -30 : 30)}px)`}}>
                  <Pill dot={j ? '#f0a020' : green}>{t}</Pill>
                </div>
              );
            })}
          </>
        )}
      </Stage>
    </Beat>
  );
};

// ---------- 8. First plan (chat) ----------
export const B08: React.FC<{dur: number}> = ({dur}) => (
  <Beat dur={dur}>
    <Stage glow={0.9}>
      <Chat
        top={260}
        lines={[
          {who: 'caddy', text: 'Your Downloads is **38 GB** of chaos.', at: 6},
          {who: 'caddy', text: "Let's shrink the **30** biggest files. Same quality, half the size.", at: 40},
          {who: 'maya', text: 'Yes pls!', at: 98},
          {who: 'caddy', text: 'On it. All on your Mac, **nothing uploaded**.', at: 124},
        ]}
      />
    </Stage>
  </Beat>
);

// ---------- 9. Before and after ----------
const pairs = [
  {kind: 'mov' as Kind, after: 'mp4' as Kind, thumb: 'video' as const, name: 'pitch-video', from: 1.2, fromU: 'GB', to: 180, toU: 'MB', tag: 'Same 4K look'},
  {kind: 'pdf' as Kind, after: 'pdf' as Kind, thumb: 'pdf' as const, name: 'lease-scan', from: 48, fromU: 'MB', to: 3.9, toU: 'MB', tag: 'Same pages'},
  {kind: 'heic' as Kind, after: 'jpg' as Kind, thumb: 'photo' as const, name: 'IMG_4211', from: 3.4, fromU: 'MB', to: 1.1, toU: 'MB', tag: 'Opens anywhere'},
];

const SideCard: React.FC<{label: string; kind: Kind; thumb: 'video' | 'pdf' | 'photo'; name: string; size: React.ReactNode; tilt: number; done?: boolean}> = ({label, kind, thumb, name, size, tilt, done}) => (
  <div style={{transform: `perspective(1200px) rotateY(${tilt}deg)`}}>
    <div style={{fontSize: 22, fontWeight: 650, color: sub, marginBottom: 12, display: 'flex', alignItems: 'center', gap: 10}}>
      <span style={{width: 10, height: 10, borderRadius: 5, background: done ? green : '#c9c4b8'}} />
      {label}
    </div>
    <div style={{...glass, padding: 20, width: 440, boxSizing: 'border-box', boxShadow: done ? '0 30px 70px rgba(31,157,87,.25), 0 0 0 3px rgba(67,212,131,.6)' : glass.boxShadow}}>
      <Thumb variant={thumb} w={400} h={thumb === 'pdf' ? 460 : 300} />
      <div style={{display: 'flex', alignItems: 'center', gap: 12, marginTop: 16}}>
        <DocIcon kind={kind} size={40} />
        <div style={{fontSize: 25, fontWeight: 650, flex: 1}}>
          {name}.{kind === 'heic' ? 'HEIC' : kind}
        </div>
        <div style={{fontSize: 28, fontWeight: 800, color: done ? green : ink, fontVariantNumeric: 'tabular-nums'}}>{size}</div>
      </div>
    </div>
  </div>
);

export const B09: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const per = 70;
  const idx = Math.min(2, Math.floor(frame / per));
  const local = frame - idx * per;
  const pr = pairs[idx];
  const inP = ease(local / 12);
  const outP = idx < 2 ? ease((local - (per - 10)) / 10) : 0;
  const shrink = lerp(local, 18, 42);
  const fmt = (v: number) => (v >= 10 ? Math.round(v).toString() : v.toFixed(1));
  const afterVal = pr.fromU === pr.toU ? pr.from + (pr.to - pr.from) * shrink : null;
  return (
    <Beat dur={dur}>
      <Stage>
        <AbsoluteFill style={{opacity: inP * (1 - outP), transform: `translateX(${(1 - inP) * 200 - outP * 200}px)`, filter: inP < 1 || outP > 0 ? `blur(${(1 - inP) * 12 + outP * 12}px)` : undefined}}>
          <div style={{position: 'absolute', left: 260, top: pr.thumb === 'pdf' ? 150 : 250}}>
            <SideCard label="Before" kind={pr.kind} thumb={pr.thumb} name={pr.name} size={`${fmt(pr.from)} ${pr.fromU}`} tilt={14} />
          </div>
          <div style={{position: 'absolute', right: 260, top: pr.thumb === 'pdf' ? 150 : 250}}>
            <SideCard
              label="After"
              kind={pr.after}
              thumb={pr.thumb}
              name={pr.name}
              done={shrink >= 1}
              tilt={-14}
              size={afterVal !== null ? `${fmt(afterVal)} ${pr.toU}` : shrink < 0.5 ? `${fmt(pr.from * (1 - shrink))} ${pr.fromU}` : `${fmt(pr.to)} ${pr.toU}`}
            />
          </div>
          <div style={{position: 'absolute', left: 960, top: 520, transform: `translate(-50%,-50%) scale(${0.8 + useSp(idx * per + 22) * 0.2})`, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 18, opacity: lerp(local, 20, 30)}}>
            <svg width="90" height="40" viewBox="0 0 90 40">
              <path d="M4 20h76M66 8l14 12-14 12" fill="none" stroke={green} strokeWidth="5" strokeLinecap="round" strokeLinejoin="round" strokeDasharray="4 10" />
            </svg>
            <Tag style={{fontSize: 26, color: green}}>{pr.tag}</Tag>
          </div>
        </AbsoluteFill>
      </Stage>
    </Beat>
  );
};

// ---------- 10. Extras carousel ----------
const extras: {title: string; cat: 'video' | 'audio' | 'images' | 'pdf' | 'files'; glyph: string; art: React.ReactNode}[] = [
  {
    title: 'Background removed',
    cat: 'images',
    glyph: 'wand',
    art: (
      <div style={{width: '100%', height: '100%', backgroundImage: 'conic-gradient(#e9e6df 25%, #fff 0 50%, #e9e6df 0 75%, #fff 0)', backgroundSize: '28px 28px', display: 'grid', placeItems: 'end center'}}>
        <svg width="220" height="250" viewBox="0 0 100 114">
          <circle cx="50" cy="36" r="22" fill="#f2b48e" />
          <path d="M28 30 q22 -30 44 0 q-4 -20 -22 -20 q-18 0 -22 20z" fill="#3b2a24" />
          <path d="M8 114 q4 -46 42 -46 q38 0 42 46z" fill="#2f6fd8" />
        </svg>
      </div>
    ),
  },
  {
    title: 'Voice memo to text',
    cat: 'audio',
    glyph: 'transcript',
    art: (
      <div style={{padding: 28, boxSizing: 'border-box', height: '100%', background: '#fff'}}>
        <svg width="100%" height="70" viewBox="0 0 100 20" preserveAspectRatio="none">
          {Array.from({length: 40}).map((_, i) => {
            const h = 3 + Math.abs(Math.sin(i * 1.7)) * 14;
            return <rect key={i} x={i * 2.5} y={10 - h / 2} width="1.4" height={h} rx="0.7" fill="#ec9a1c" />;
          })}
        </svg>
        <div style={{fontSize: 22, lineHeight: 1.5, marginTop: 18, color: ink}}>“Okay so the plan for Monday is, we send the deck first, then…”</div>
      </div>
    ),
  },
  {
    title: 'Signed PDF',
    cat: 'pdf',
    glyph: 'sign',
    art: (
      <div style={{padding: 28, boxSizing: 'border-box', height: '100%', background: '#fff'}}>
        {[90, 80, 95, 70, 85].map((w, i) => (
          <div key={i} style={{height: 12, width: `${w}%`, background: '#dedbd4', borderRadius: 4, marginBottom: 14}} />
        ))}
        <svg width="260" height="100" viewBox="0 0 130 50" style={{marginTop: 20}}>
          <path d="M5 35 C 15 5, 25 5, 22 30 S 40 40, 48 20 S 60 10, 62 30 S 80 35, 90 18 S 110 20, 125 26" fill="none" stroke="#2747b8" strokeWidth="3" strokeLinecap="round" />
        </svg>
        <div style={{height: 2, background: '#bbb', width: '70%'}} />
      </div>
    ),
  },
  {
    title: 'GIF from a clip',
    cat: 'video',
    glyph: 'gif',
    art: (
      <div style={{width: '100%', height: '100%', background: 'linear-gradient(135deg,#ffb36b,#e2508f)', display: 'grid', placeItems: 'center', color: '#fff', fontSize: 80, fontWeight: 900}}>GIF</div>
    ),
  },
  {
    title: 'Subtitles added',
    cat: 'audio',
    glyph: 'subtitles',
    art: (
      <div style={{width: '100%', height: '100%', background: 'linear-gradient(135deg,#2b3a55,#141b2b)', position: 'relative'}}>
        <div style={{position: 'absolute', bottom: 30, left: 20, right: 20, textAlign: 'center', color: '#fff', fontSize: 24, fontWeight: 700, background: 'rgba(0,0,0,.55)', borderRadius: 8, padding: '8px 10px'}}>and that's why we moved to Lisbon</div>
      </div>
    ),
  },
];

export const B10: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const spin = interpolate(frame, [30, dur], [40, -150]);
  const appear = useSp(28);
  return (
    <Beat dur={dur}>
      <Stage>
        <div style={{position: 'absolute', top: 110, left: 0, right: 0, display: 'flex', justifyContent: 'center'}}>
          <Bubble line={{who: 'caddy', text: "Plus a few things you **didn't ask for**.", at: 4}} size={34} />
        </div>
        <AbsoluteFill style={{perspective: 1800, opacity: appear}}>
          <div style={{position: 'absolute', left: 960, top: 590, transformStyle: 'preserve-3d', transform: `rotateY(${spin}deg)`}}>
            {extras.map((e, i) => {
              const a = (i * 360) / extras.length;
              return (
                <div
                  key={i}
                  style={{
                    ...glass,
                    position: 'absolute',
                    width: 380,
                    height: 470,
                    left: -190,
                    top: -235,
                    padding: 16,
                    boxSizing: 'border-box',
                    transform: `rotateY(${a}deg) translateZ(560px)`,
                    backfaceVisibility: 'hidden',
                    display: 'flex',
                    flexDirection: 'column',
                    gap: 14,
                  }}
                >
                  <div style={{flex: 1, borderRadius: 18, overflow: 'hidden'}}>{e.art}</div>
                  <div style={{display: 'flex', alignItems: 'center', gap: 12}}>
                    <ToolIcon cat={e.cat} glyph={e.glyph} size={46} />
                    <div style={{fontSize: 25, fontWeight: 700}}>{e.title}</div>
                  </div>
                </div>
              );
            })}
          </div>
        </AbsoluteFill>
      </Stage>
    </Beat>
  );
};

// ---------- 11. Swirl ----------
export const B11: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const kinds: Kind[] = ['mov', 'pdf', 'heic', 'zip', 'docx', 'jpg', 'm4a', 'gif', 'mp4', 'png'];
  const flare = interpolate(frame, [30, 44, dur], [0, 1, 0.3], clamp);
  return (
    <Beat dur={dur} inF={4} outF={8}>
      <Stage glow={1 + flare * 1.2}>
        {Array.from({length: 30}).map((_, i) => {
          const t = ease((frame - (i % 10) * 1.5) / 40);
          const ang = i * 0.9 + t * 4.2;
          const r = (1 - t) * (500 + (i % 5) * 120);
          const x = 960 + Math.cos(ang) * r * 1.4;
          const y = 540 + Math.sin(ang) * r * 0.8;
          const s = interpolate(t, [0, 1], [1.1, 0]);
          return (
            <div key={i} style={{position: 'absolute', left: x, top: y, transform: `translate(-50%,-50%) scale(${s}) rotate(${ang * 20}deg)`, filter: `blur(${(1 - t) * 4}px)`}}>
              <div style={{...glass, padding: 14, borderRadius: 18}}>
                <DocIcon kind={kinds[i % kinds.length]} size={60} />
              </div>
            </div>
          );
        })}
        <div style={{...center, width: 60 + flare * 300, height: 60 + flare * 300, borderRadius: '50%', background: 'radial-gradient(circle, rgba(255,255,255,1), rgba(255,255,255,0) 70%)', opacity: flare}} />
      </Stage>
    </Beat>
  );
};

// ---------- 12. Save ----------
const finderRows: {kind: Kind; name: string; size: string}[] = [
  {kind: 'mp4', name: 'pitch-video.mp4', size: '180 MB'},
  {kind: 'mp4', name: 'trip-4k.mp4', size: '610 MB'},
  {kind: 'pdf', name: 'lease-scan.pdf', size: '3.9 MB'},
  {kind: 'mp4', name: 'wedding-raw.mp4', size: '1.1 GB'},
  {kind: 'jpg', name: 'IMG_4211.jpg', size: '1.1 MB'},
  {kind: 'mp4', name: 'podcast-ep4.mp4', size: '290 MB'},
  {kind: 'zip', name: 'photos-backup.zip', size: '2.4 GB'},
  {kind: 'pdf', name: 'tax-2025.pdf', size: '2.2 MB'},
];

export const FinderWindow: React.FC<{title: string; rows: {kind: Kind; name: React.ReactNode; size: string}[]; width?: number; style?: React.CSSProperties; tagAt?: number}> = ({title, rows, width = 1000, style, tagAt = 0}) => {
  const frame = useCurrentFrame();
  return (
    <div style={{...glass, width, borderRadius: 22, overflow: 'hidden', padding: 0, ...style}}>
      <div style={{height: 64, display: 'flex', alignItems: 'center', gap: 10, padding: '0 22px', borderBottom: '1px solid rgba(0,0,0,.07)', background: 'rgba(255,255,255,.6)'}}>
        {['#ff5f57', '#febc2e', '#28c840'].map((c) => (
          <span key={c} style={{width: 15, height: 15, borderRadius: 8, background: c}} />
        ))}
        <div style={{marginLeft: 20, fontSize: 24, fontWeight: 700}}>{title}</div>
      </div>
      <div style={{display: 'flex', padding: '10px 26px', fontSize: 19, color: sub, fontWeight: 600, borderBottom: '1px solid rgba(0,0,0,.05)'}}>
        <div style={{flex: 1}}>Name</div>
        <div style={{width: 160, textAlign: 'right'}}>Size</div>
      </div>
      {rows.map((r, i) => {
        const tg = ease((frame - tagAt - i * 3) / 8);
        return (
          <div key={i} style={{display: 'flex', alignItems: 'center', gap: 14, padding: '10px 26px', fontSize: 23, background: i % 2 ? 'rgba(0,0,0,.025)' : undefined}}>
            <DocIcon kind={r.kind} size={30} />
            <div style={{flex: 1, whiteSpace: 'nowrap'}}>{r.name}</div>
            <span style={{width: 14, height: 14, borderRadius: 7, background: green, transform: `scale(${tg})`}} />
            <div style={{width: 140, textAlign: 'right', fontVariantNumeric: 'tabular-nums', color: sub}}>{r.size}</div>
          </div>
        );
      })}
    </div>
  );
};

export const B12: React.FC<{dur: number}> = ({dur}) => {
  const frame = useCurrentFrame();
  const click = frame >= 38;
  const press = frame >= 36 && frame < 42 ? 1 : 0;
  const barOut = lerp(frame, 44, 56);
  const win = useSp(48, 16, 0.9);
  const toast = useSp(66);
  const cx = interpolate(lerp(frame, 6, 34), [0, 1], [1300, 1155]);
  const cy = interpolate(lerp(frame, 6, 34), [0, 1], [760, 548]);
  return (
    <Beat dur={dur}>
      <Stage>
        <div style={{position: 'absolute', left: 960, top: 540, transform: `translate(-50%,-50%) scale(${1 - barOut * 0.3})`, opacity: 1 - barOut, filter: barOut ? `blur(${barOut * 10}px)` : undefined}}>
          <div style={{...glass, borderRadius: 999, padding: '18px 18px 18px 40px', display: 'flex', alignItems: 'center', gap: 40, fontSize: 36, fontWeight: 600}}>
            <span style={{whiteSpace: 'nowrap'}}>
              <Rich text="All **30** are ready." />
            </span>
            <div style={{background: click ? '#137a40' : green, color: '#fff', borderRadius: 999, padding: '16px 40px', fontWeight: 750, transform: `scale(${press ? 0.94 : 1})`, boxShadow: '0 12px 26px rgba(31,157,87,.4)'}}>Save</div>
          </div>
        </div>
        {frame < 50 && <Cursor x={cx} y={cy} press={press} />}
        {frame >= 48 && (
          <div style={{position: 'absolute', left: 960, top: 520, transform: `translate(-50%,-50%) perspective(1600px) rotateX(${(1 - win) * 30 + 8}deg) rotateY(-10deg) scale(${0.75 + win * 0.2})`, opacity: win}}>
            <FinderWindow title="Downloads" rows={finderRows} tagAt={56} />
          </div>
        )}
        {frame >= 66 && (
          <div style={{position: 'absolute', left: 960, top: 930, transform: `translate(-50%,-50%) translateY(${(1 - toast) * 30}px)`, opacity: toast}}>
            <Pill style={{fontSize: 34, padding: '16px 32px'}}>
              Done. <Count from={0} to={21.4} decimals={1} at={68} dur={30} suffix=" GB" style={{color: green, fontWeight: 800}} /> freed.
            </Pill>
          </div>
        )}
      </Stage>
    </Beat>
  );
};
