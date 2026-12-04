import React from "react";
import { AbsoluteFill, OffthreadVideo, interpolate, staticFile, useCurrentFrame } from "remotion";
import { Backdrop, Frame, Headline, useIn } from "../ui";

export const TOOLS_DURATION = 165;

export const Tools: React.FC = () => {
  const frame = useCurrentFrame();
  const win = useIn(0);
  const s = interpolate(frame, [0, TOOLS_DURATION], [0.405, 0.43]);
  const W = 2908 * s;
  const H = 2034 * s;
  return (
    <Backdrop>
      <AbsoluteFill style={{ alignItems: "center", paddingTop: 56 }}>
        <Headline delay={4} size={68}>
          51 tools. Video, audio, images, PDF and files.
        </Headline>
      </AbsoluteFill>
      <Frame
        radius={20}
        style={{
          left: 960 - W / 2,
          top: 190 + (1 - win) * 60,
          width: W,
          height: H,
          opacity: win,
        }}
      >
        <OffthreadVideo muted src={staticFile("app/tools-filter.mp4")} style={{ width: W, height: H }} />
      </Frame>
    </Backdrop>
  );
};
