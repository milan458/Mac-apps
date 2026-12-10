import React from 'react';
import {linearTiming, TransitionSeries} from '@remotion/transitions';
import {fade} from '@remotion/transitions/fade';
import {slide} from '@remotion/transitions/slide';
import {brand} from './brand';
import {TitleCard} from './scenes/TitleCard';
import {ScreenScene} from './scenes/ScreenScene';
import {EndCard} from './scenes/EndCard';

// Sample: a 12-second 1080p teaser. Copy here is placeholder until the real launch script is agreed.
const T = linearTiming({durationInFrames: 15});

export const LaunchSample: React.FC = () => (
  <TransitionSeries>
    <TransitionSeries.Sequence durationInFrames={75}>
      <TitleCard kicker={`New in ${brand.version}`} title="FileCaddy" subtitle="Every file tool your Mac needs." />
    </TransitionSeries.Sequence>
    <TransitionSeries.Transition presentation={fade()} timing={T} />
    <TransitionSeries.Sequence durationInFrames={90}>
      <ScreenScene screen="home" kicker="Home" headline="Make any file fit." body="Discord, WhatsApp, email: pick the limit and FileCaddy hits it." />
    </TransitionSeries.Sequence>
    <TransitionSeries.Transition presentation={slide({direction: 'from-right'})} timing={T} />
    <TransitionSeries.Sequence durationInFrames={90}>
      <ScreenScene screen="tools" kicker="Tools" headline={`${brand.tools} tools, one app.`} body="Compress, convert, PDF, image, audio and video tools." />
    </TransitionSeries.Sequence>
    <TransitionSeries.Transition presentation={slide({direction: 'from-right'})} timing={T} />
    <TransitionSeries.Sequence durationInFrames={90}>
      <ScreenScene screen="files" kicker="Files" headline="Everything you made, in one place." body="All on-device. Nothing leaves your Mac." />
    </TransitionSeries.Sequence>
    <TransitionSeries.Transition presentation={fade()} timing={T} />
    <TransitionSeries.Sequence durationInFrames={75}>
      <EndCard line={`Pay once. ${brand.price}.`} cta={brand.site} />
    </TransitionSeries.Sequence>
  </TransitionSeries>
);

// 75 + 90*3 + 75 - 4 transitions * 15
export const LAUNCH_SAMPLE_FRAMES = 75 + 90 * 3 + 75 - 4 * 15;
