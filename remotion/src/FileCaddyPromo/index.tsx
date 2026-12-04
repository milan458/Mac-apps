import React from "react";
import { Html5Audio, Series, interpolate, staticFile, useVideoConfig } from "remotion";
import { z } from "zod";
import "./theme";
import { Limits, LIMITS_DURATION } from "./scenes/Limits";
import { Answer, ANSWER_DURATION } from "./scenes/Answer";
import { Pick, PICK_DURATION } from "./scenes/Pick";
import { Done, DONE_DURATION } from "./scenes/Done";
import { Montage, MONTAGE_DURATION } from "./scenes/Montage";
import { Tools, TOOLS_DURATION } from "./scenes/Tools";
import { Promises, PROMISES_DURATION } from "./scenes/Promises";
import { End, END_DURATION } from "./scenes/End";

export const promoSchema = z.object({
  /** A music file in public/music/, e.g. "track.mp3". Cuts land on a 120 BPM grid. Empty: no music. */
  music: z.string(),
});

// Hard cuts on the beat (120 BPM = 15 frames at 30 fps).
const SCENES: [React.FC, number][] = [
  [Limits, LIMITS_DURATION],
  [Answer, ANSWER_DURATION],
  [Pick, PICK_DURATION],
  [Done, DONE_DURATION],
  [Montage, MONTAGE_DURATION],
  [Tools, TOOLS_DURATION],
  [Promises, PROMISES_DURATION],
  [End, END_DURATION],
];

export const PROMO_DURATION = SCENES.reduce((sum, [, d]) => sum + d, 0);

export const FileCaddyPromo: React.FC<z.infer<typeof promoSchema>> = ({ music }) => {
  const { durationInFrames, fps } = useVideoConfig();
  return (
    <>
      <Series>
        {SCENES.map(([Scene, d], i) => (
          <Series.Sequence key={i} durationInFrames={d}>
            <Scene />
          </Series.Sequence>
        ))}
      </Series>
      {music ? (
        <Html5Audio
          src={staticFile(`music/${music}`)}
          volume={(f) =>
            interpolate(f, [0, 6, durationInFrames - 2 * fps, durationInFrames], [0, 0.85, 0.85, 0], {
              extrapolateLeft: "clamp",
              extrapolateRight: "clamp",
            })
          }
        />
      ) : null}
    </>
  );
};
