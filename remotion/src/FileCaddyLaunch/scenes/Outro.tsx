import React from "react";
import { AbsoluteFill, Img, staticFile } from "remotion";
import { font } from "../../FileCaddyPromo/theme";
import { Say, usePop } from "../kit";
import { cueF, wf } from "../timeline";

const S = "outro" as const;

// Light, like filecaddy.app.
export const Outro: React.FC = () => {
  const name = cueF(S, "vo12");
  const fit = wf(S, "vo12", "Fit");
  const get = wf(S, "vo12", "Get");
  const icon = usePop(name - 4, 12, 140);
  const cta = usePop(get, 14, 180);
  return (
    <AbsoluteFill
      style={{
        background:
          "radial-gradient(1100px 700px at 50% 30%, #ecf8f0, #f7f8f7 70%)",
        alignItems: "center",
        justifyContent: "center",
        flexDirection: "column",
        fontFamily: font,
      }}
    >
      <Img
        src={staticFile("brand/icon.svg")}
        style={{
          width: 240,
          height: 240,
          transform: `scale(${0.5 + 0.5 * icon})`,
          opacity: Math.min(1, icon * 1.5),
        }}
      />
      <Say at={name} size={128} color="#111111" style={{ marginTop: 14 }}>
        FileCaddy
      </Say>
      <Say
        at={fit}
        size={50}
        color="#4b5563"
        weight={550}
        style={{ marginTop: 10 }}
      >
        Fit any file under any limit.
      </Say>
      <div
        style={{
          marginTop: 50,
          padding: "20px 50px",
          borderRadius: 16,
          background: "linear-gradient(180deg, #2bb863, #15803d)",
          color: "#ffffff",
          fontWeight: 700,
          fontSize: 44,
          boxShadow: "0 14px 30px -10px rgba(21,128,61,0.55)",
          opacity: cta,
          transform: `translateY(${(1 - cta) * 20}px) scale(${0.9 + 0.1 * cta})`,
        }}
      >
        filecaddy.app
      </div>
      <Say
        at={get + 12}
        size={28}
        color="#6b7280"
        weight={500}
        style={{ marginTop: 30 }}
      >
        $19 once · macOS 14 or later · Apple silicon and Intel · 7-day refund
      </Say>
    </AbsoluteFill>
  );
};
