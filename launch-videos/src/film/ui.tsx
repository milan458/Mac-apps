import React from 'react';
import {interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {brand} from '../brand';

export const glassCard: React.CSSProperties = {
  background: 'rgba(30,40,46,.72)',
  border: '1.5px solid rgba(255,255,255,.22)',
  backdropFilter: 'blur(30px) saturate(1.3)',
  borderRadius: 28,
  boxShadow: '0 30px 70px rgba(0,0,0,.45)',
  color: '#fff',
  fontFamily: brand.font,
};

export const useSpringAt = (atFrame: number, damping = 16, mass = 0.8) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: frame - atFrame, fps, config: {damping, mass}});
};

export const pop = (p: number): React.CSSProperties => ({
  opacity: Math.min(1, p * 1.4),
  transform: `scale(${interpolate(p, [0, 1], [0.6, 1])})`,
});

export const Check: React.FC<{size?: number}> = ({size = 26}) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={3.2} strokeLinecap="round" strokeLinejoin="round">
    <path d="M5 12.5l4.5 4.5L19 7.5" />
  </svg>
);

export const FitsPill: React.FC<{label: string; p: number; size?: number}> = ({label, p, size = 30}) => (
  <div
    style={{
      ...pop(p),
      display: 'inline-flex',
      alignItems: 'center',
      gap: 10,
      padding: `${size * 0.3}px ${size * 0.7}px`,
      borderRadius: 999,
      background: 'rgba(52,211,153,.2)',
      color: '#7ee2ad',
      fontWeight: 700,
      fontSize: size,
    }}
  >
    <Check size={size * 0.9} />
    {label}
  </div>
);

// "412 MB → 18.6 MB" with the second number counting down.
export const SizeCounter: React.FC<{from: number; to: number; startAt: number; frames?: number; size?: number}> = ({
  from,
  to,
  startAt,
  frames = 36,
  size = 64,
}) => {
  const frame = useCurrentFrame();
  const t = interpolate(frame, [startAt, startAt + frames], [0, 1], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
  const eased = 1 - Math.pow(1 - t, 3);
  const v = from + (to - from) * eased;
  return (
    <div style={{fontSize: size, fontWeight: 800, letterSpacing: '-0.02em', display: 'flex', gap: size * 0.3, alignItems: 'baseline'}}>
      <span style={{opacity: 0.55}}>{from} MB</span>
      <span style={{opacity: 0.55}}>→</span>
      <span style={{color: t >= 1 ? '#7ee2ad' : '#fff'}}>{v >= 100 ? v.toFixed(0) : v.toFixed(1)} MB</span>
    </div>
  );
};

export const FileChip: React.FC<{name: string; size: string; kind: 'video' | 'pdf'; style?: React.CSSProperties}> = ({name, size, kind, style}) => (
  <div style={{...glassCard, display: 'flex', alignItems: 'center', gap: 18, padding: '18px 26px', borderRadius: 22, ...style}}>
    <div
      style={{
        width: 56,
        height: 56,
        borderRadius: 14,
        background: kind === 'video' ? 'linear-gradient(180deg,#f2876a,#d9482b)' : 'linear-gradient(180deg,#9a7cf6,#6a3fe0)',
        display: 'grid',
        placeItems: 'center',
        fontSize: 18,
        fontWeight: 800,
      }}
    >
      {kind === 'video' ? 'MOV' : 'PDF'}
    </div>
    <div style={{display: 'grid'}}>
      <b style={{fontSize: 28}}>{name}</b>
      <span style={{fontSize: 22, opacity: 0.7}}>{size}</span>
    </div>
  </div>
);
