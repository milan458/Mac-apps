import React from "react";
import { AbsoluteFill, interpolate, staticFile, useCurrentFrame } from "remotion";
import { Shot } from "../Shot";
import { Backdrop, Headline } from "../ui";
import { C } from "../theme";

export const DONE_DURATION = 99;
const DONE_AT = 54; // the clip shows "Done" from here

export const Done: React.FC = () => {
  const frame = useCurrentFrame();
  const scrim = interpolate(frame, [DONE_AT, DONE_AT + 12], [0, 1], {
    extrapolateLeft: "clamp",
    extrapolateRight: "clamp",
  });
  return (
    <Backdrop>
      <Shot
        video
        src={staticFile("app/pdf-done.mp4")}
        w={2904}
        h={2030}
        keys={[
          { f: 0, cx: 0.7, cy: 0.7, s: 0.95 },
          { f: 16, cx: 0.5, cy: 0.5, s: 0.5 },
          { f: DONE_AT - 2, cx: 0.5, cy: 0.5, s: 0.5 },
          { f: DONE_AT + 14, cx: 0.37, cy: 0.745, s: 0.92 },
          { f: DONE_DURATION, cx: 0.37, cy: 0.745, s: 0.96 },
        ]}
      />
      <AbsoluteFill
        style={{
          background: "linear-gradient(180deg, rgba(10,10,12,1) 0%, rgba(10,10,12,1) 36%, rgba(10,10,12,0) 47%)",
          opacity: scrim,
        }}
      />
      {frame >= DONE_AT + 4 ? (
        <AbsoluteFill style={{ alignItems: "center", paddingTop: 90 }}>
          <Headline delay={DONE_AT + 4} size={100}>
            63.9 MB → 1.3 MB.{" "}
            <span style={{ color: C.green }}>Done.</span>
          </Headline>
        </AbsoluteFill>
      ) : null}
    </Backdrop>
  );
};
