import React from "react";
import { AbsoluteFill, interpolate, staticFile, useCurrentFrame } from "remotion";
import { Shot } from "../Shot";
import { Backdrop, Headline, Sub } from "../ui";

export const HOME_DURATION = 165;

export const Home: React.FC = () => {
  const frame = useCurrentFrame();
  const firstOut = interpolate(frame, [62, 74], [1, 0], {
    extrapolateLeft: "clamp",
    extrapolateRight: "clamp",
  });
  return (
    <Backdrop>
      <Shot
        src={staticFile("app/home.png")}
        w={2908}
        h={2034}
        centerY={520}
        keys={[
          { f: 0, cx: 0.5, cy: 0.5, s: 0.4 },
          { f: 55, cx: 0.5, cy: 0.5, s: 0.415 },
          { f: 105, cx: 0.86, cy: 0.16, s: 1.2 },
          { f: 165, cx: 0.86, cy: 0.17, s: 1.24 },
        ]}
      />
      <AbsoluteFill
        style={{
          background:
            "linear-gradient(90deg, rgba(10,10,12,1) 0%, rgba(10,10,12,0.97) 40%, rgba(10,10,12,0) 60%)",
          opacity: 1 - firstOut,
        }}
      />
      <AbsoluteFill
        style={{
          background:
            "linear-gradient(0deg, rgba(10,10,12,0.95) 0%, rgba(10,10,12,0) 22%)",
          opacity: firstOut,
        }}
      />
      <div style={{ position: "absolute", left: 0, right: 0, bottom: 34, textAlign: "center", opacity: firstOut }}>
        <Headline delay={6} size={52}>
          Every file tool your Mac needs.
        </Headline>
      </div>
      {frame >= 70 ? (
        <div style={{ position: "absolute", left: 110, top: 360, width: 720 }}>
          <Headline delay={80} size={84}>
            Pick a limit.
          </Headline>
          <Sub delay={92} style={{ marginTop: 18, fontSize: 40 }}>
            Discord, WhatsApp, email, a Claude upload, or any size you type.
          </Sub>
        </div>
      ) : null}
    </Backdrop>
  );
};
