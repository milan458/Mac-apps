import React from "react";
import { AbsoluteFill, staticFile } from "remotion";
import { Shot } from "../Shot";
import { Backdrop, Headline } from "../ui";

export const TOOLS_DURATION = 75;

export const Tools: React.FC = () => (
  <Backdrop>
    <Shot
      video
      src={staticFile("app/tools-filter.mp4")}
      w={2908}
      h={2034}
      centerY={720}
      keys={[
        { f: 0, cx: 0.5, cy: 0.5, s: 0.52 },
        { f: 75, cx: 0.5, cy: 0.5, s: 0.56 },
      ]}
    />
    <AbsoluteFill
      style={{ background: "linear-gradient(180deg, rgba(10,10,12,1) 0%, rgba(10,10,12,0.9) 16%, rgba(10,10,12,0) 30%)" }}
    />
    <AbsoluteFill style={{ alignItems: "center", paddingTop: 50 }}>
      <Headline size={96}>And 43 more.</Headline>
    </AbsoluteFill>
  </Backdrop>
);
