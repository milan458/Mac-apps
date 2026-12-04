import React from "react";
import { AbsoluteFill, staticFile } from "remotion";
import { Shot } from "../Shot";
import { Backdrop, Headline, Sub } from "../ui";

export const PICK_DURATION = 75;

// Real recording: a 63.9 MB PDF; FileCaddy measures each strength, then "Under 5 MB" is picked.
export const Pick: React.FC = () => (
  <Backdrop>
    <Shot
      video
      src={staticFile("app/pdf-pick.mp4")}
      w={2904}
      h={2030}
      keys={[
        { f: 0, cx: 0.7, cy: 0.4, s: 0.92 },
        { f: 75, cx: 0.7, cy: 0.43, s: 1.0 },
      ]}
    />
    <AbsoluteFill
      style={{
        background:
          "linear-gradient(90deg, rgba(10,10,12,1) 0%, rgba(10,10,12,1) 44%, rgba(10,10,12,0) 54%)",
      }}
    />
    <div style={{ position: "absolute", left: 110, top: 380, width: 760 }}>
      <Headline delay={0} size={92}>
        Pick a limit.
      </Headline>
      <Sub delay={10} style={{ marginTop: 20, fontSize: 40 }}>
        A 63.9 MB PDF. FileCaddy tries every strength on it, then fits it under 5 MB.
      </Sub>
    </div>
  </Backdrop>
);
