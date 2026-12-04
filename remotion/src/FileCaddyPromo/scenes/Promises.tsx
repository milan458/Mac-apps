import React from "react";
import { AbsoluteFill, Sequence } from "remotion";
import { Backdrop, Headline } from "../ui";
import { C } from "../theme";

const LINE = 30;
const LINES: React.ReactNode[] = [
  "Nothing is uploaded.",
  "No account. No subscription.",
  <>
    Pay once. <span style={{ color: C.green }}>$19.</span>
  </>,
];
export const PROMISES_DURATION = LINE * LINES.length;

export const Promises: React.FC = () => (
  <Backdrop>
    {LINES.map((line, i) => (
      <Sequence key={i} from={i * LINE} durationInFrames={LINE}>
        <AbsoluteFill style={{ alignItems: "center", justifyContent: "center" }}>
          <Headline size={124}>{line}</Headline>
        </AbsoluteFill>
      </Sequence>
    ))}
  </Backdrop>
);
