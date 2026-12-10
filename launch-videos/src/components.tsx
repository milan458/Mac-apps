import React from 'react';
import {AbsoluteFill, Img, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {brand, screens, ScreenName} from './brand';

// Deep green wallpaper with slowly drifting light, like the desktop showing through the app's glass.
export const Backdrop: React.FC<{drift?: boolean}> = ({drift = true}) => {
  const frame = useCurrentFrame();
  const t = drift ? frame / 30 : 0;
  const blob = (x: number, y: number, size: number, color: string, speed: number) => (
    <div
      style={{
        position: 'absolute',
        left: `${x + Math.sin(t * speed) * 4}%`,
        top: `${y + Math.cos(t * speed * 0.8) * 4}%`,
        width: `${size}%`,
        aspectRatio: '1',
        borderRadius: '50%',
        background: color,
        filter: 'blur(120px)',
        transform: 'translate(-50%,-50%)',
      }}
    />
  );
  return (
    <AbsoluteFill style={{background: 'linear-gradient(160deg,#0b2a22 0%,#0a1a1d 55%,#07110f 100%)', overflow: 'hidden'}}>
      {blob(18, 22, 55, 'rgba(67,212,131,.45)', 0.35)}
      {blob(85, 30, 45, 'rgba(56,140,220,.35)', 0.28)}
      {blob(60, 95, 60, 'rgba(14,122,58,.55)', 0.22)}
      {blob(8, 90, 35, 'rgba(240,120,70,.25)', 0.4)}
      <AbsoluteFill style={{background: 'radial-gradient(ellipse at 50% 40%,transparent 40%,rgba(0,0,0,.45) 100%)'}} />
    </AbsoluteFill>
  );
};

export const AppIcon: React.FC<{size: number; style?: React.CSSProperties}> = ({size, style}) => (
  <Img
    src={staticFile('brand/icon.svg')}
    style={{width: size, height: size, filter: 'drop-shadow(0 18px 40px rgba(0,0,0,.45))', ...style}}
  />
);

// A real 1.0.4 window screenshot (2640x1680, transparent corners) with a soft shadow.
export const AppWindow: React.FC<{screen: ScreenName; width: number; style?: React.CSSProperties}> = ({screen, width, style}) => (
  <Img
    src={staticFile(screens[screen])}
    style={{
      width,
      height: (width * 1680) / 2640,
      filter: 'drop-shadow(0 40px 80px rgba(0,0,0,.5))',
      ...style,
    }}
  />
);

export const Pill: React.FC<{children: React.ReactNode; style?: React.CSSProperties}> = ({children, style}) => (
  <div
    style={{
      display: 'inline-flex',
      alignItems: 'center',
      gap: 12,
      padding: '12px 26px',
      borderRadius: 999,
      background: brand.glass,
      border: `1.5px solid ${brand.glassLine}`,
      backdropFilter: 'blur(30px) saturate(1.3)',
      color: brand.ink,
      fontWeight: 600,
      ...style,
    }}
  >
    {children}
  </div>
);

// 0 -> 1 spring starting at `delay` frames.
export const useEnter = (delay = 0, damping = 200) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: frame - delay, fps, config: {damping}});
};

export const rise = (p: number, distance = 40): React.CSSProperties => ({
  opacity: p,
  transform: `translateY(${interpolate(p, [0, 1], [distance, 0])}px)`,
});
