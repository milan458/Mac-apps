import React from 'react';
import {AbsoluteFill, Audio, interpolate, Sequence, staticFile, useCurrentFrame} from 'remotion';
import {brand} from '../brand';
import {AppIcon, Backdrop} from '../components';
import {Check, glassCard, pop, useSpringAt} from '../film/ui';

// 12 s square clip for gamers: a 2-hour console capture becomes three vertical clips and one that fits Discord.
// No game footage or art: the "gameplay" is an abstract night-drive drawn here.

export const GAME_FRAMES = 360;
const font: React.CSSProperties = {fontFamily: brand.font, color: '#fff'};
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

// Abstract stand-in for gameplay: sunset sky, moving road lines, skyline blocks.
const FakeGameplay: React.FC<{w: number; h: number; t0?: number; hue?: number}> = ({w, h, t0 = 0, hue = 0}) => {
  const frame = useCurrentFrame() + t0;
  const lines = Array.from({length: 6}, (_, i) => ((i * 0.18 + frame * 0.02) % 1));
  return (
    <div style={{width: w, height: h, position: 'relative', overflow: 'hidden', background: `linear-gradient(180deg, hsl(${300 + hue},70%,30%) 0%, hsl(${330 + hue},85%,55%) 42%, hsl(${25 + hue},95%,60%) 52%, #12081c 53%, #07040c 100%)`}}>
      {Array.from({length: 12}, (_, i) => (
        <div key={i} style={{position: 'absolute', bottom: '47%', left: `${i * 8.6}%`, width: '7%', height: `${10 + ((i * 37) % 23)}%`, background: 'rgba(15,6,30,.9)'}} />
      ))}
      <div style={{position: 'absolute', left: '50%', bottom: 0, width: 0, height: '47%', borderLeft: `${w * 0.42}px solid transparent`, borderRight: `${w * 0.42}px solid transparent`, borderBottom: `${h * 0.47}px solid #1b1026`, transform: 'translateX(-50%)'}} />
      {lines.map((p, i) => (
        <div key={i} style={{position: 'absolute', left: '50%', bottom: `${47 * (1 - p)}%`, width: 4 + p * w * 0.012, height: 6 + p * h * 0.06, background: '#ffd86b', transform: 'translateX(-50%)', opacity: p}} />
      ))}
      <div style={{position: 'absolute', left: '50%', bottom: '6%', width: w * 0.16, height: h * 0.09, borderRadius: 10, background: 'linear-gradient(180deg,#ff4f8b,#a1124a)', transform: `translateX(-50%) translateX(${Math.sin(frame / 14) * w * 0.03}px)`, boxShadow: '0 0 30px rgba(255,79,139,.7)'}} />
    </div>
  );
};

const Hook: React.FC = () => {
  const a = useSpringAt(4, 14);
  const b = useSpringAt(26, 14);
  const c = useSpringAt(50, 16);
  const out = interpolate(useCurrentFrame(), [92, 104], [1, 0], clamp);
  return (
    <AbsoluteFill style={{...font, background: '#050607', alignItems: 'center', justifyContent: 'center', opacity: out}}>
      <div style={{display: 'grid', gap: 34, justifyItems: 'center'}}>
        <div style={{...pop(a), borderRadius: 20, overflow: 'hidden', boxShadow: '0 30px 70px rgba(0,0,0,.6)', position: 'relative'}}>
          <FakeGameplay w={760} h={428} />
          <div style={{position: 'absolute', left: 18, bottom: 16, padding: '8px 16px', borderRadius: 10, background: 'rgba(0,0,0,.6)', fontSize: 26, fontWeight: 700}}>● REC 1:58:42</div>
        </div>
        <div style={{...pop(b), fontSize: 58, fontWeight: 800, letterSpacing: '-0.03em', textAlign: 'center'}}>2 hours of gameplay.</div>
        <div style={{...pop(c), fontSize: 44, fontWeight: 700, color: '#ff7b7b'}}>The good part is 20 seconds.</div>
      </div>
    </AbsoluteFill>
  );
};

const Cut: React.FC = () => {
  const frame = useCurrentFrame();
  const panel = useSpringAt(0, 18);
  const marks = [0.18, 0.47, 0.81];
  const out = interpolate(frame, [86, 98], [1, 0], clamp);
  return (
    <AbsoluteFill style={{...font, opacity: out}}>
      <Backdrop />
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center'}}>
        <div style={{...glassCard, width: 900, padding: '36px 40px', display: 'grid', gap: 26, opacity: panel, transform: `scale(${0.94 + panel * 0.06})`}}>
          <div style={{display: 'flex', alignItems: 'center', gap: 18}}>
            <AppIcon size={60} />
            <div style={{display: 'grid'}}>
              <span style={{fontSize: 22, opacity: 0.65, fontWeight: 600}}>FileCaddy</span>
              <b style={{fontSize: 38}}>Make Clips</b>
            </div>
            <div style={{marginLeft: 'auto', fontSize: 24, opacity: 0.7}}>capture.mp4 · 1:58:42</div>
          </div>
          <div style={{borderRadius: 16, overflow: 'hidden'}}>
            <FakeGameplay w={820} h={300} t0={200} />
          </div>
          <div style={{position: 'relative', height: 54, borderRadius: 12, background: 'rgba(255,255,255,.1)'}}>
            {marks.map((m, i) => {
              const p = useSpringAt(16 + i * 14, 14);
              return (
                <div key={i} style={{position: 'absolute', left: `${m * 100}%`, top: 0, height: '100%', width: `${6 * p}%`, borderRadius: 10, background: 'rgba(67,212,131,.55)', border: '2px solid #43d483', display: 'grid', placeItems: 'center', fontSize: 22, fontWeight: 800, opacity: p}}>
                  {i + 1}
                </div>
              );
            })}
          </div>
          <div style={{display: 'flex', gap: 14, ...pop(useSpringAt(60, 16))}}>
            {['TikTok 9:16', 'Shorts 9:16', 'Square 1:1'].map((x) => (
              <div key={x} style={{padding: '10px 20px', borderRadius: 999, background: 'rgba(255,255,255,.12)', fontSize: 24, fontWeight: 700}}>{x}</div>
            ))}
          </div>
        </div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

const Result: React.FC = () => {
  const frame = useCurrentFrame();
  const out = interpolate(frame, [72, 84], [1, 0], clamp);
  const fits = useSpringAt(40, 12);
  return (
    <AbsoluteFill style={{...font, opacity: out}}>
      <Backdrop />
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', gap: 34}}>
        <div style={{display: 'flex', gap: 30}}>
          {[0, 1, 2].map((i) => {
            const p = useSpringAt(i * 8, 13);
            return (
              <div key={i} style={{...pop(p), width: 230, height: 409, borderRadius: 26, overflow: 'hidden', position: 'relative', border: '3px solid rgba(255,255,255,.25)', boxShadow: '0 30px 60px rgba(0,0,0,.5)'}}>
                <div style={{position: 'absolute', inset: 0, filter: 'blur(18px) brightness(.7)', transform: 'scale(1.3)'}}>
                  <FakeGameplay w={230} h={409} t0={i * 90} hue={i * 20} />
                </div>
                <div style={{position: 'absolute', top: 134, left: 0}}>
                  <FakeGameplay w={230} h={130} t0={i * 90} hue={i * 20} />
                </div>
                <div style={{position: 'absolute', bottom: 16, left: 0, right: 0, textAlign: 'center', fontSize: 22, fontWeight: 800}}>clip {i + 1}.mp4</div>
              </div>
            );
          })}
        </div>
        <div style={{...pop(fits), display: 'inline-flex', alignItems: 'center', gap: 12, padding: '14px 30px', borderRadius: 999, background: 'rgba(52,211,153,.2)', color: '#7ee2ad', fontWeight: 800, fontSize: 36}}>
          <Check size={34} />3 clips · ready to post · nothing uploaded
        </div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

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
          Clip it on your Mac. <span style={{color: brand.greenLight}}>Pay once.</span>
        </div>
        <div style={{...pop(c), fontSize: 30, color: 'rgba(255,255,255,.8)', fontWeight: 500}}>101 file tools · No subscription · 7-day refund</div>
        <div style={{...pop(d), display: 'flex', gap: 18, alignItems: 'center', marginTop: 8}}>
          <div style={{padding: '16px 36px', borderRadius: 999, background: '#fff', color: '#15181c', fontSize: 38, fontWeight: 800}}>{brand.site}</div>
          <div style={{padding: '16px 28px', borderRadius: 999, border: '2px solid rgba(126,226,173,.6)', color: '#7ee2ad', fontSize: 30, fontWeight: 700}}>Code LAUNCH · 20% off</div>
        </div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

export const GameClip: React.FC = () => {
  const frame = useCurrentFrame();
  const vol = interpolate(frame, [0, 15, GAME_FRAMES - 30, GAME_FRAMES], [0, 0.8, 0.8, 0], clamp);
  return (
    <AbsoluteFill style={{background: '#050607'}}>
      <Audio src={staticFile('audio/music.mp3')} startFrom={55 * 30} volume={vol} />
      <Sequence durationInFrames={104}>
        <Hook />
      </Sequence>
      <Sequence from={104} durationInFrames={98}>
        <Cut />
      </Sequence>
      <Sequence from={202} durationInFrames={84}>
        <Result />
      </Sequence>
      <Sequence from={286}>
        <End />
      </Sequence>
    </AbsoluteFill>
  );
};
