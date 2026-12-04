import React from "react";
import {
  AbsoluteFill,
  Easing,
  Img,
  interpolate,
  spring,
  staticFile,
  useCurrentFrame,
  useVideoConfig,
} from "remotion";
import { C, font } from "../FileCaddyPromo/theme";

export const clamp = {
  extrapolateLeft: "clamp",
  extrapolateRight: "clamp",
} as const;

/** Spring 0→1 from frame `at`. */
export const usePop = (at: number, damping = 14, stiffness = 170) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return spring({ frame: frame - at, fps, config: { damping, stiffness } });
};

/** Eased 0→1 from `a` to `b`. */
export const useEase = (a: number, b: number) => {
  const frame = useCurrentFrame();
  return interpolate(frame, [a, b], [0, 1], {
    ...clamp,
    easing: Easing.inOut(Easing.cubic),
  });
};

/** Shown from frame `from` (and before `to`, if given). */
export const When: React.FC<{
  from: number;
  to?: number;
  children: React.ReactNode;
}> = ({ from, to, children }) => {
  const frame = useCurrentFrame();
  if (frame < from || (to !== undefined && frame >= to)) return null;
  return <>{children}</>;
};

/** Big text that springs up into place at frame `at`. */
export const Say: React.FC<{
  at: number;
  size?: number;
  color?: string;
  weight?: number;
  style?: React.CSSProperties;
  children: React.ReactNode;
}> = ({ at, size = 96, color = C.ink, weight = 750, style, children }) => {
  const p = usePop(at, 16, 190);
  const frame = useCurrentFrame();
  if (frame < at) return null;
  return (
    <div
      style={{
        fontFamily: font,
        fontWeight: weight,
        fontSize: size,
        lineHeight: 1.05,
        letterSpacing: "-0.035em",
        color,
        opacity: Math.min(1, p * 1.6),
        transform: `translateY(${(1 - p) * 34}px) scale(${0.96 + 0.04 * p})`,
        ...style,
      }}
    >
      {children}
    </div>
  );
};

export const Pill: React.FC<{
  children: React.ReactNode;
  color?: string;
  bg?: string;
  style?: React.CSSProperties;
}> = ({ children, color = "#04210f", bg = C.green, style }) => (
  <div
    style={{
      display: "inline-flex",
      alignItems: "center",
      gap: 12,
      padding: "12px 26px",
      borderRadius: 999,
      background: bg,
      color,
      fontFamily: font,
      fontWeight: 700,
      fontSize: 32,
      ...style,
    }}
  >
    {children}
  </div>
);

export const CheckMark: React.FC<{ size?: number; color?: string }> = ({
  size = 44,
  color = C.green,
}) => (
  <svg width={size} height={size} viewBox="0 0 24 24" style={{ flex: "none" }}>
    <circle cx="12" cy="12" r="12" fill={color} />
    <path
      d="M7 12.5l3.2 3.2L17 9"
      fill="none"
      stroke="#04210f"
      strokeWidth={2.6}
      strokeLinecap="round"
      strokeLinejoin="round"
    />
  </svg>
);

export const Card: React.FC<{
  children: React.ReactNode;
  style?: React.CSSProperties;
}> = ({ children, style }) => (
  <div
    style={{
      borderRadius: 26,
      background: "rgba(30,30,35,0.96)",
      border: `1px solid ${C.line}`,
      boxShadow: "0 40px 110px -24px rgba(0,0,0,0.9)",
      fontFamily: font,
      color: C.ink,
      ...style,
    }}
  >
    {children}
  </div>
);

/** A tile from the app's own tool grid. */
export const Tile: React.FC<{
  name: string;
  width: number;
  style?: React.CSSProperties;
}> = ({ name, width, style }) => (
  <Img
    src={staticFile(`app/tiles/${name}.png`)}
    style={{
      width,
      height: width * 0.7,
      objectFit: "cover",
      borderRadius: width * 0.06,
      boxShadow: "0 30px 80px -20px rgba(0,0,0,0.85)",
      border: `1px solid ${C.line}`,
      ...style,
    }}
  />
);

export const TOP5 = [
  { name: "Compress Video", tile: "compress-video" },
  { name: "Compress PDF", tile: "compress-pdf" },
  { name: "HEIC to JPG", tile: "heic-to-jpg" },
  { name: "Remove Background", tile: "remove-background" },
  { name: "Transcribe", tile: "transcribe" },
];

/** "01 Compress Video" label and the 1–5 progress dots, on every top-5 scene. */
export const ToolChrome: React.FC<{ n: number }> = ({ n }) => {
  const p = usePop(0, 18, 200);
  const t = TOP5[n - 1];
  return (
    <AbsoluteFill style={{ pointerEvents: "none" }}>
      <div
        style={{
          position: "absolute",
          left: 70,
          top: 56,
          display: "flex",
          alignItems: "center",
          gap: 22,
          opacity: p,
          transform: `translateX(${(1 - p) * -40}px)`,
          fontFamily: font,
          padding: "12px 28px 12px 14px",
          borderRadius: 999,
          background: "rgba(20,20,24,0.82)",
          border: `1px solid ${C.line}`,
        }}
      >
        <div
          style={{
            width: 64,
            height: 64,
            borderRadius: 32,
            background: C.green,
            color: "#04210f",
            fontWeight: 800,
            fontSize: 32,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
          }}
        >
          {n}
        </div>
        <div
          style={{
            color: C.ink,
            fontWeight: 700,
            fontSize: 38,
            letterSpacing: "-0.02em",
          }}
        >
          {t.name}
        </div>
      </div>
      <div
        style={{
          position: "absolute",
          right: 80,
          top: 82,
          display: "flex",
          gap: 12,
          opacity: p,
        }}
      >
        {TOP5.map((_, i) => (
          <div
            key={i}
            style={{
              width: i === n - 1 ? 44 : 14,
              height: 14,
              borderRadius: 7,
              background: i < n ? C.green : "rgba(255,255,255,0.22)",
            }}
          />
        ))}
      </div>
    </AbsoluteFill>
  );
};

/** Screen position of image point (px, py in 0–1) under the same camera maths as Shot. */
export const project = (
  w: number,
  h: number,
  cam: { cx: number; cy: number; s: number },
  px: number,
  py: number,
  centerY = 540,
) => {
  const W = w * cam.s;
  const H = h * cam.s;
  const fit = (c: number, size: number, half: number) =>
    size > half * 2 ? Math.min(Math.max(c, half / size), 1 - half / size) : c;
  const cx = fit(cam.cx, W, 960);
  const cy = fit(cam.cy, H, Math.min(centerY, 1080 - centerY));
  return { x: 960 - cx * W + px * W, y: centerY - cy * H + py * H };
};

/** A white "flash" when a scene opens, to sell the hard cut on the beat. */
export const Flash: React.FC<{ at?: number }> = ({ at = 0 }) => {
  const frame = useCurrentFrame();
  const o = interpolate(frame, [at, at + 6], [0.22, 0], clamp);
  if (frame < at || frame > at + 6) return null;
  return <AbsoluteFill style={{ backgroundColor: `rgba(255,255,255,${o})` }} />;
};
