import React from "react";
import { Img, staticFile } from "remotion";
import { Backdrop, Frame, Headline, Sub, useIn } from "../ui";
import { C } from "../theme";

export const RESULT_DURATION = 135;

export const Result: React.FC = () => {
  const card = useIn(4);
  return (
    <Backdrop>
      <div style={{ position: "absolute", left: 140, top: 330, width: 780 }}>
        <Headline delay={10} size={88}>
          Under the limit.
        </Headline>
        <Headline delay={22} size={88} color={C.green}>
          Every time.
        </Headline>
        <Sub delay={40} style={{ marginTop: 26, fontSize: 38 }}>
          33.8 MB in, 9.3 MB out. The original stays untouched, and a file never comes out bigger.
        </Sub>
      </div>
      <Frame
        style={{
          left: 1060,
          top: 96,
          width: 650 * 1.14,
          height: 780 * 1.14,
          opacity: card,
          transform: `translateX(${(1 - card) * 200}px)`,
        }}
      >
        <Img src={staticFile("app/result.png")} style={{ width: "100%", height: "100%" }} />
      </Frame>
    </Backdrop>
  );
};
