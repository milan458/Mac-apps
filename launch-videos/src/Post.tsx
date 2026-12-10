import React from 'react';
import {AbsoluteFill} from 'remotion';
import {brand, ScreenName} from './brand';
import {AppIcon, AppWindow, Backdrop, Pill} from './components';

export type PostProps = {
  layout: 'square' | 'portrait' | 'wide';
  kicker: string;
  headline: string;
  screen: ScreenName;
};

// One still for social posts. Square 1080x1080 (Instagram/LinkedIn), portrait 1080x1350, wide 1600x900 (X).
export const Post: React.FC<PostProps> = ({layout, kicker, headline, screen}) => {
  const wide = layout === 'wide';
  const headSize = wide ? 78 : layout === 'portrait' ? 86 : 80;
  const winWidth = wide ? 1180 : layout === 'portrait' ? 1300 : 1180;
  return (
    <AbsoluteFill style={{fontFamily: brand.font, color: brand.ink}}>
      <Backdrop drift={false} />
      <div style={{position: 'absolute', left: wide ? 90 : 80, top: wide ? 80 : 90, right: 80, display: 'flex', flexDirection: 'column', gap: 26}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 18}}>
          <AppIcon size={wide ? 76 : 84} />
          <div style={{fontSize: wide ? 40 : 44, fontWeight: 800, letterSpacing: '-0.02em'}}>FileCaddy</div>
          <Pill style={{fontSize: 24, marginLeft: 8, padding: '8px 20px'}}>{kicker}</Pill>
        </div>
        <div style={{fontSize: headSize, fontWeight: 800, letterSpacing: '-0.035em', lineHeight: 1.02, maxWidth: wide ? 900 : 920}}>{headline}</div>
      </div>
      <AppWindow
        screen={screen}
        width={winWidth}
        style={{position: 'absolute', left: wide ? 520 : 80, top: wide ? 380 : layout === 'portrait' ? 480 : 470}}
      />
    </AbsoluteFill>
  );
};
