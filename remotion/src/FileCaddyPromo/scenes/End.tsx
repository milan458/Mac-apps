import React from "react";
import { AbsoluteFill, Img, staticFile } from "remotion";
import { Backdrop, Headline, Sub, useIn } from "../ui";
import { C, font } from "../theme";

export const END_DURATION = 150;

const Chip: React.FC<{ children: React.ReactNode; delay: number }> = ({ children, delay }) => {
  const p = useIn(delay);
  return (
    <div
      style={{
        padding: "14px 26px",
        borderRadius: 999,
        border: `1px solid ${C.line}`,
        background: C.glass,
        fontFamily: font,
        fontWeight: 600,
        fontSize: 30,
        color: C.ink,
        opacity: p,
        transform: `translateY(${(1 - p) * 16}px)`,
      }}
    >
      {children}
    </div>
  );
};

export const End: React.FC = () => {
  const icon = useIn(0, 14);
  const url = useIn(48);
  return (
    <Backdrop>
      <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", flexDirection: "column" }}>
        <Img
          src={staticFile("brand/icon.svg")}
          style={{
            width: 230,
            height: 230,
            transform: `scale(${0.6 + 0.4 * icon})`,
            opacity: icon,
            filter: "drop-shadow(0 30px 60px rgba(60,207,122,0.25))",
          }}
        />
        <Headline delay={8} size={120} style={{ marginTop: 22 }}>
          FileCaddy
        </Headline>
        <Sub delay={18} style={{ marginTop: 8, fontSize: 44 }}>
          Fit any file under any limit.
        </Sub>
        <div style={{ display: "flex", gap: 16, marginTop: 44 }}>
          <Chip delay={30}>51 tools</Chip>
          <Chip delay={36}>Pay once, $19</Chip>
          <Chip delay={42}>macOS 14 or later</Chip>
        </div>
        <div
          style={{
            marginTop: 44,
            padding: "18px 44px",
            borderRadius: 16,
            background: `linear-gradient(180deg, #4ade80, ${C.green})`,
            color: "#04210f",
            fontFamily: font,
            fontWeight: 800,
            fontSize: 44,
            letterSpacing: "-0.01em",
            opacity: url,
            transform: `scale(${0.9 + 0.1 * url})`,
          }}
        >
          filecaddy.app
        </div>
      </AbsoluteFill>
    </Backdrop>
  );
};
