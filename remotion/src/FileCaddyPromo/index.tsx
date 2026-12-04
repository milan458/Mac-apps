import React from "react";
import { Html5Audio, interpolate, staticFile, useVideoConfig } from "remotion";
import { TransitionSeries, linearTiming } from "@remotion/transitions";
import { fade } from "@remotion/transitions/fade";
import { z } from "zod";
import "./theme";
import { Hook, HOOK_DURATION } from "./scenes/Hook";
import { Home, HOME_DURATION } from "./scenes/Home";
import { Result, RESULT_DURATION } from "./scenes/Result";
import { Chooser, CHOOSER_DURATION } from "./scenes/Chooser";
import { Tools, TOOLS_DURATION } from "./scenes/Tools";
import { Privacy, PRIVACY_DURATION } from "./scenes/Privacy";
import { End, END_DURATION } from "./scenes/End";

export const promoSchema = z.object({
  /** A music file in public/music/, e.g. "track.mp3". Empty: no music. */
  music: z.string(),
});

const T = 15; // frames per crossfade

const SCENES: [React.FC, number][] = [
  [Hook, HOOK_DURATION],
  [Home, HOME_DURATION],
  [Result, RESULT_DURATION],
  [Chooser, CHOOSER_DURATION],
  [Tools, TOOLS_DURATION],
  [Privacy, PRIVACY_DURATION],
  [End, END_DURATION],
];

export const PROMO_DURATION =
  SCENES.reduce((sum, [, d]) => sum + d, 0) - T * (SCENES.length - 1);

export const FileCaddyPromo: React.FC<z.infer<typeof promoSchema>> = ({ music }) => {
  const { durationInFrames, fps } = useVideoConfig();
  return (
    <>
      <TransitionSeries>
        {SCENES.flatMap(([Scene, d], i) => [
          ...(i > 0
            ? [
                <TransitionSeries.Transition
                  key={`t${i}`}
                  presentation={fade()}
                  timing={linearTiming({ durationInFrames: T })}
                />,
              ]
            : []),
          <TransitionSeries.Sequence key={`s${i}`} durationInFrames={d}>
            <Scene />
          </TransitionSeries.Sequence>,
        ])}
      </TransitionSeries>
      {music ? (
        <Html5Audio
          src={staticFile(`music/${music}`)}
          volume={(f) =>
            interpolate(f, [0, fps, durationInFrames - 2 * fps, durationInFrames], [0, 0.8, 0.8, 0], {
              extrapolateLeft: "clamp",
              extrapolateRight: "clamp",
            })
          }
        />
      ) : null}
    </>
  );
};
