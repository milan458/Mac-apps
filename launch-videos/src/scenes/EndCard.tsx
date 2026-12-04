import React from 'react';
import {AbsoluteFill} from 'remotion';
import {brand} from '../brand';
import {AppIcon, Backdrop, Pill, rise, useEnter} from '../components';

export const EndCard: React.FC<{line: string; cta: string}> = ({line, cta}) => {
  const a = useEnter(0, 14);
  const b = useEnter(10);
  const c = useEnter(18);
  return (
    <AbsoluteFill style={{fontFamily: brand.font, color: brand.ink}}>
      <Backdrop />
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', gap: 30}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 28, opacity: a, transform: `scale(${0.85 + a * 0.15})`}}>
          <AppIcon size={130} />
          <div style={{fontSize: 96, fontWeight: 800, letterSpacing: '-0.035em'}}>FileCaddy</div>
        </div>
        <div style={{...rise(b), fontSize: 44, fontWeight: 600}}>{line}</div>
        <div style={rise(c)}>
          <Pill style={{fontSize: 34, padding: '16px 34px', background: '#fff', color: '#15181c', border: 'none'}}>{cta}</Pill>
        </div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
