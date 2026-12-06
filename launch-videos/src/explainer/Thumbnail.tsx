import React from 'react';
import {AbsoluteFill} from 'remotion';
import {AppIcon} from '../components';
import {FileTile, gradGreen, gradWarm, ink, Page, sub} from './kit';
import {ToolIcon, wall} from './icons';

// YouTube / X thumbnails for the explainer (1280x720), in the video's light look.
// "hook": the too-big-file problem and the fix. "tools": the 101-tools wall.

const grad = (g: string): React.CSSProperties => ({backgroundImage: g, WebkitBackgroundClip: 'text', backgroundClip: 'text', color: 'transparent'});

const Brand: React.FC<{size?: number}> = ({size = 64}) => (
  <div style={{display: 'flex', alignItems: 'center', gap: size * 0.28}}>
    <AppIcon size={size} style={{filter: 'drop-shadow(0 10px 20px rgba(20,90,50,.3))'}} />
    <div style={{fontSize: size * 0.62, fontWeight: 800, letterSpacing: '-0.04em', color: ink}}>FileCaddy</div>
  </div>
);

const Size: React.FC<{kind: 'video' | 'mp4'; mb: string; bad?: boolean}> = ({kind, mb, bad}) => (
  <div style={{display: 'grid', justifyItems: 'center', gap: 14}}>
    <FileTile kind={kind} size={170} style={{filter: bad ? 'saturate(.9)' : undefined}} />
    <div
      style={{
        padding: '10px 22px',
        borderRadius: 999,
        fontSize: 44,
        fontWeight: 800,
        fontVariantNumeric: 'tabular-nums',
        whiteSpace: 'nowrap',
        color: '#fff',
        background: bad ? 'linear-gradient(180deg,#ef5b5f,#d63b40)' : 'linear-gradient(180deg,#25b66c,#13a05a)',
        boxShadow: bad ? '0 10px 24px rgba(229,72,77,.35)' : '0 10px 24px rgba(19,160,90,.35)',
      }}
    >
      {mb}
    </div>
  </div>
);

const Hook: React.FC = () => (
  <AbsoluteFill style={{padding: '64px 72px', justifyContent: 'space-between'}}>
    <div style={{fontSize: 128, fontWeight: 900, letterSpacing: '-0.045em', lineHeight: 1, marginTop: 10}}>
      File <span style={grad(gradWarm)}>too big?</span>
      <br />
      <span style={grad(gradGreen)}>Fixed.</span>
    </div>
    <div style={{position: 'absolute', right: 70, top: 300, display: 'flex', alignItems: 'center', gap: 26}}>
      <Size kind="video" mb="412 MB" bad />
      <svg width="86" height="60" viewBox="0 0 86 60" style={{marginBottom: 70}}>
        <path d="M4 30h66M50 8l24 22-24 22" stroke={ink} strokeWidth="10" fill="none" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
      <Size kind="mp4" mb="21 MB" />
    </div>
    <div style={{display: 'flex', alignItems: 'center', justifyContent: 'space-between'}}>
      <Brand size={78} />
      <div style={{fontSize: 34, fontWeight: 700, color: sub}}>101 file tools for your Mac</div>
    </div>
  </AbsoluteFill>
);

const Tools: React.FC = () => (
  <AbsoluteFill>
    {/* Tilted wall of tool icons on the right, fading into the page */}
    <div
      style={{
        position: 'absolute',
        right: -120,
        top: -140,
        width: 760,
        display: 'flex',
        flexWrap: 'wrap',
        gap: 18,
        transform: 'rotate(-12deg)',
        maskImage: 'linear-gradient(90deg, transparent 0%, #000 30%)',
        WebkitMaskImage: 'linear-gradient(90deg, transparent 0%, #000 30%)',
      }}
    >
      {Array.from({length: 64}).map((_, i) => {
        const w = wall[i % wall.length];
        return <ToolIcon key={i} cat={w.cat} glyph={w.glyph} size={96} />;
      })}
    </div>
    <AbsoluteFill style={{padding: '70px 72px', justifyContent: 'space-between'}}>
      <Brand size={74} />
      <div style={{fontWeight: 900}}>
        <div style={{fontSize: 190, letterSpacing: '-0.05em', lineHeight: 0.9}}>101</div>
        <div style={{fontSize: 84, letterSpacing: '-0.035em', lineHeight: 1.05, marginTop: 8}}>Mac file tools.</div>
        <div style={{fontSize: 84, letterSpacing: '-0.035em', lineHeight: 1.1, paddingBottom: 8, ...grad(gradGreen)}}>One app.</div>
      </div>
    </AbsoluteFill>
  </AbsoluteFill>
);

export const Thumbnail: React.FC<{variant: 'hook' | 'tools'}> = ({variant}) => (
  <Page>{variant === 'hook' ? <Hook /> : <Tools />}</Page>
);
