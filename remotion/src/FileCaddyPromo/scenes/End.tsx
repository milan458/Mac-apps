import React from "react";
import { AbsoluteFill, Img, staticFile } from "remotion";
import { Headline, Sub, useIn } from "../ui";
import { font } from "../theme";

export const END_DURATION = 135;

// Light, like filecaddy.app.
export const End: React.FC = () => {
  const icon = useIn(0, 13);
  const cta = useIn(26);
  return (
    <AbsoluteFill
      style={{
        backgroundColor: "#f7f8f7",
        background: "radial-gradient(1100px 700px at 50% 30%, #ecf8f0, #f7f8f7 70%)",
        alignItems: "center",
        justifyContent: "center",
        flexDirection: "column",
        fontFamily: font,
      }}
    >
      <Img
        src={staticFile("brand/icon.svg")}
        style={{ width: 240, height: 240, transform: `scale(${0.6 + 0.4 * icon})`, opacity: icon }}
      />
      <Headline delay={6} size={128} color="#111111" style={{ marginTop: 14 }}>
        FileCaddy
      </Headline>
      <Sub delay={14} style={{ marginTop: 6, fontSize: 48, color: "#4b5563" }}>
        Fit any file under any limit.
      </Sub>
      <div
        style={{
          marginTop: 48,
          padding: "20px 46px",
          borderRadius: 16,
          background: "linear-gradient(180deg, #2bb863, #15803d)",
          color: "#ffffff",
          fontWeight: 700,
          fontSize: 42,
          boxShadow: "0 14px 30px -10px rgba(21,128,61,0.55)",
          opacity: cta,
          transform: `translateY(${(1 - cta) * 16}px)`,
        }}
      >
        Download at filecaddy.app
      </div>
      <Sub delay={34} style={{ marginTop: 28, fontSize: 28, color: "#6b7280" }}>
        macOS 14 or later · Apple silicon and Intel · 7-day refund
      </Sub>
    </AbsoluteFill>
  );
};
