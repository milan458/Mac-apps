import React from "react";
import { OffthreadVideo, staticFile } from "remotion";
import { Backdrop, Frame, Headline, Sub, useIn } from "../ui";

export const CHOOSER_DURATION = 120;

export const Chooser: React.FC = () => {
  const card = useIn(0);
  const S = 0.82;
  return (
    <Backdrop>
      <div style={{ position: "absolute", left: 140, top: 360, width: 900 }}>
        <Headline delay={8} size={88}>
          Drop any file.
        </Headline>
        <Sub delay={22} style={{ marginTop: 22, fontSize: 40 }}>
          FileCaddy offers the tools that fit it. Press 1 to 9 to pick one.
        </Sub>
      </div>
      <Frame
        style={{
          left: 1230,
          top: 70,
          width: 620 * S,
          height: 940,
          opacity: card,
          transform: `translateY(${(1 - card) * 80}px)`,
        }}
      >
        <OffthreadVideo
          muted
          src={staticFile("app/chooser.mp4")}
          style={{ width: 620 * S, height: 2034 * S }}
        />
      </Frame>
    </Backdrop>
  );
};
