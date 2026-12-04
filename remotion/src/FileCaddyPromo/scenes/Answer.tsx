import React from "react";
import { AbsoluteFill, Img, staticFile } from "remotion";
import { Backdrop, Headline, useIn } from "../ui";
import { C } from "../theme";

export const ANSWER_DURATION = 75;

export const Answer: React.FC = () => {
  const icon = useIn(0, 12);
  return (
    <Backdrop>
      <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", flexDirection: "column" }}>
        <Img
          src={staticFile("brand/icon.svg")}
          style={{ width: 230, height: 230, transform: `scale(${0.5 + 0.5 * icon})`, opacity: Math.min(1, icon * 1.5) }}
        />
        <Headline delay={6} size={120} style={{ marginTop: 18 }}>
          FileCaddy
        </Headline>
        <Headline delay={16} size={60} color={C.green} style={{ marginTop: 14, fontWeight: 600 }}>
          Fit any file under any limit.
        </Headline>
      </AbsoluteFill>
    </Backdrop>
  );
};
