import React from "react";
import { AbsoluteFill, interpolate, spring, useCurrentFrame, useVideoConfig } from "remotion";
import { Backdrop, Headline } from "../ui";
import { C, font } from "../theme";

export const LIMITS_DURATION = 120;

// Generic "too big" errors, one per place people hit a size limit. Limits match the app's presets.
const ALERTS = [
  { app: "Discord", title: "File too large", msg: "Uploads are limited to 20 MB.", x: 150, y: 120, r: -3 },
  { app: "Email", title: "Attachment too big", msg: "The limit is 25 MB.", x: 1190, y: 90, r: 2 },
  { app: "Job application", title: "Upload failed", msg: "Your CV must be under 2 MB.", x: 640, y: 300, r: 1 },
  { app: "WhatsApp", title: "Video too large", msg: "Videos can be up to 16 MB.", x: 90, y: 520, r: 2 },
  { app: "Claude", title: "File too large", msg: "PDFs must be under 30 MB.", x: 1250, y: 450, r: -2 },
  { app: "Visa form", title: "File rejected", msg: "Photos must be under 1 MB.", x: 700, y: 640, r: -1 },
  { app: "School portal", title: "Upload failed", msg: "Maximum file size is 5 MB.", x: 170, y: 850, r: -2 },
  { app: "Website form", title: "Too large", msg: "Please upload a file under 10 MB.", x: 1180, y: 800, r: 3 },
];
const STEP = 10;
const PUNCH = 84;

const Alert: React.FC<(typeof ALERTS)[number] & { i: number }> = ({ app, title, msg, x, y, r, i }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const p = spring({ frame: frame - i * STEP, fps, config: { damping: 14, stiffness: 180 } });
  const shake = frame > PUNCH ? Math.sin(frame * 2.3 + i) * Math.max(0, 8 - (frame - PUNCH) * 0.4) : 0;
  if (frame < i * STEP) return null;
  return (
    <div
      style={{
        position: "absolute",
        left: x + shake,
        top: y,
        width: 580,
        padding: "22px 26px",
        display: "flex",
        gap: 20,
        alignItems: "center",
        borderRadius: 22,
        background: "rgba(32,32,37,0.97)",
        border: `1px solid ${C.line}`,
        boxShadow: "0 30px 80px -20px rgba(0,0,0,0.9)",
        transform: `scale(${0.7 + 0.3 * p}) rotate(${r}deg)`,
        opacity: Math.min(1, p * 2),
        fontFamily: font,
      }}
    >
      <div
        style={{
          width: 50,
          height: 50,
          flex: "none",
          borderRadius: 25,
          background: C.red,
          color: "#fff",
          fontWeight: 900,
          fontSize: 32,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
        }}
      >
        !
      </div>
      <div>
        <div style={{ fontSize: 19, fontWeight: 600, color: C.soft, letterSpacing: "0.02em" }}>{app}</div>
        <div style={{ fontSize: 29, fontWeight: 700, color: C.ink, marginTop: 2 }}>{title}</div>
        <div style={{ fontSize: 23, color: "#c9c9d1", marginTop: 2 }}>{msg}</div>
      </div>
    </div>
  );
};

export const Limits: React.FC = () => {
  const frame = useCurrentFrame();
  const dim = interpolate(frame, [PUNCH - 4, PUNCH + 4], [0, 0.72], {
    extrapolateLeft: "clamp",
    extrapolateRight: "clamp",
  });
  return (
    <Backdrop>
      {ALERTS.map((a, i) => (
        <Alert key={a.app} {...a} i={i} />
      ))}
      <AbsoluteFill style={{ backgroundColor: `rgba(10,10,12,${dim})` }} />
      {frame >= PUNCH ? (
        <AbsoluteFill style={{ alignItems: "center", justifyContent: "center" }}>
          <Headline delay={PUNCH} size={112}>
            Every upload has a limit.
          </Headline>
        </AbsoluteFill>
      ) : null}
    </Backdrop>
  );
};
