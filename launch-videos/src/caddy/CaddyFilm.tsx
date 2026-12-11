import React from 'react';
import {AbsoluteFill, Audio, interpolate, Series, staticFile, useVideoConfig} from 'remotion';
import {B01, B02, B03, B05, B06, B07, B08, B09, B10, B11, B12} from './beatsA';
import {B13, B14, B15, B16, B17, B19, B20, B21, B22, B23, EndCard, MapHome, MapToHole1, MapToResults} from './beatsB';

// "Caddy": a music-only film that follows the Fastlane launch film's structure beat for beat
// (helper and customer chat, a course map between chapters, a loop back to the start), told with golf.
// Plan and script: https://claude.ai/artifact/MBedEHdpzh1sHucq5qiR1Z

export const beats: {id: string; dur: number; C: React.FC<{dur: number}>}[] = [
  {id: '01 tee off', dur: 120, C: B01},
  {id: '02 reading', dur: 70, C: B02},
  {id: '03 what is in there', dur: 100, C: B03},
  {id: '04 map', dur: 36, C: MapToHole1},
  {id: '05 heavy ones', dur: 114, C: B05},
  {id: '06 limits', dur: 90, C: B06},
  {id: '07 chores', dur: 180, C: B07},
  {id: '08 plan', dur: 180, C: B08},
  {id: '09 before after', dur: 210, C: B09},
  {id: '10 extras', dur: 180, C: B10},
  {id: '11 swirl', dur: 60, C: B11},
  {id: '12 save', dur: 120, C: B12},
  {id: '13 plan 2', dur: 120, C: B13},
  {id: '14 rename one', dur: 120, C: B14},
  {id: '15 renamed', dur: 150, C: B15},
  {id: '16 claude', dur: 150, C: B16},
  {id: '17 batch', dur: 90, C: B17},
  {id: '18 map', dur: 36, C: MapToResults},
  {id: '19 flag', dur: 48, C: B19},
  {id: '20 results', dur: 96, C: B20},
  {id: '21 every size', dur: 120, C: B21},
  {id: '22 tips', dur: 300, C: B22},
  {id: '23 teeing up', dur: 108, C: B23},
  {id: '24 home', dur: 102, C: MapHome},
  {id: 'end', dur: 102, C: EndCard},
];

export const CADDY_FRAMES = beats.reduce((a, b) => a + b.dur, 0);

export const CaddyFilm: React.FC<{music: boolean}> = ({music}) => {
  const {durationInFrames} = useVideoConfig();
  return (
    <AbsoluteFill style={{background: '#f3f1ec'}}>
      <Series>
        {beats.map((b) => (
          <Series.Sequence key={b.id} name={b.id} durationInFrames={b.dur}>
            <b.C dur={b.dur} />
          </Series.Sequence>
        ))}
      </Series>
      {music && (
        <>
          <Audio src={staticFile('audio/caddy/music.mp3')} volume={(f) => interpolate(f, [0, 6, durationInFrames - 30, durationInFrames], [0, 0.9, 0.9, 0], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'})} />
          <Audio src={staticFile('audio/caddy/sfx.mp3')} volume={0.7} />
        </>
      )}
    </AbsoluteFill>
  );
};
