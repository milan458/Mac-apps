import React from 'react';
import {AbsoluteFill, interpolate, useCurrentFrame, useVideoConfig} from 'remotion';
import {brand, ScreenName} from '../brand';
import {Backdrop, AppWindow, rise, useEnter} from '../components';

// Headline on the left, the real app window sliding in on the right with a slow push-in.
export const ScreenScene: React.FC<{screen: ScreenName; kicker: string; headline: string; body: string}> = ({
  screen,
  kicker,
  headline,
  body,
}) => {
  const frame = useCurrentFrame();
  const {durationInFrames} = useVideoConfig();
  const win = useEnter(4, 22);
  const k = useEnter(8);
  const h = useEnter(14);
  const b = useEnter(22);
  const push = interpolate(frame, [0, durationInFrames], [1, 1.06]);
  return (
    <AbsoluteFill style={{fontFamily: brand.font, color: brand.ink}}>
      <Backdrop />
      <div style={{position: 'absolute', left: 110, top: 0, bottom: 0, width: 560, display: 'flex', flexDirection: 'column', justifyContent: 'center', gap: 22}}>
        <div style={{...rise(k), fontSize: 28, fontWeight: 700, color: brand.greenLight, textTransform: 'uppercase', letterSpacing: '.08em'}}>{kicker}</div>
        <div style={{...rise(h), fontSize: 76, fontWeight: 800, letterSpacing: '-0.03em', lineHeight: 1.02}}>{headline}</div>
        <div style={{...rise(b), fontSize: 32, color: brand.mute, lineHeight: 1.35}}>{body}</div>
      </div>
      <div
        style={{
          position: 'absolute',
          left: 700,
          top: 150,
          transformOrigin: 'left center',
          opacity: win,
          transform: `translateX(${interpolate(win, [0, 1], [260, 0])}px) scale(${push})`,
        }}
      >
        <AppWindow screen={screen} width={1300} />
      </div>
    </AbsoluteFill>
  );
};
