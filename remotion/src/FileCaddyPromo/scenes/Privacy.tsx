import React from "react";
import { AbsoluteFill, Img, staticFile } from "remotion";
import { Backdrop, Frame, Headline, Sub, useIn } from "../ui";

export const PRIVACY_DURATION = 165;

const S = 0.66;

export const Privacy: React.FC = () => {
  const a = useIn(6);
  const b = useIn(50);
  return (
    <Backdrop>
      <AbsoluteFill style={{ alignItems: "center", paddingTop: 90 }}>
        <Headline delay={0} size={84}>
          Nothing leaves your Mac.
        </Headline>
        <Sub delay={14} style={{ marginTop: 14, fontSize: 38 }}>
          No uploads, no account. AI apps can use every tool, on your Mac.
        </Sub>
      </AbsoluteFill>
      <Frame
        style={{
          left: 110,
          top: 330,
          width: 1270 * S,
          height: 924 * S,
          opacity: a,
          transform: `translateY(${(1 - a) * 80}px) rotate(${-1.2 * a}deg)`,
        }}
      >
        <Img src={staticFile("app/privacy.png")} style={{ width: "100%", height: "100%" }} />
      </Frame>
      <Frame
        style={{
          left: 1810 - 1270 * S,
          top: 360,
          width: 1270 * S,
          height: 924 * S,
          opacity: b,
          transform: `translateY(${(1 - b) * 80}px) rotate(${1.2 * b}deg)`,
        }}
      >
        <Img src={staticFile("app/ai-apps.png")} style={{ width: "100%", height: "100%" }} />
      </Frame>
    </Backdrop>
  );
};
