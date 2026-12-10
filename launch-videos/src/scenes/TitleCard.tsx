import React from 'react';
import {AbsoluteFill} from 'remotion';
import {brand} from '../brand';
import {AppIcon, Backdrop, Pill, rise, useEnter} from '../components';

export const TitleCard: React.FC<{kicker: string; title: string; subtitle: string}> = ({kicker, title, subtitle}) => {
  const icon = useEnter(0, 14);
  const t1 = useEnter(10);
  const t2 = useEnter(18);
  const t3 = useEnter(26);
  return (
    <AbsoluteFill style={{fontFamily: brand.font, color: brand.ink}}>
      <Backdrop />
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', gap: 34}}>
        <AppIcon size={220} style={{transform: `scale(${0.6 + icon * 0.4})`, opacity: icon}} />
        <div style={rise(t1)}>
          <Pill style={{fontSize: 28}}>{kicker}</Pill>
        </div>
        <div style={{...rise(t2), fontSize: 120, fontWeight: 800, letterSpacing: '-0.035em', lineHeight: 1}}>{title}</div>
        <div style={{...rise(t3), fontSize: 40, color: brand.mute, fontWeight: 500}}>{subtitle}</div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
