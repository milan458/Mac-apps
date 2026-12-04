import React from "react";
import {
  AbsoluteFill,
  Easing,
  interpolate,
  spring,
  useCurrentFrame,
  useVideoConfig,
} from "remotion";
import { C, font } from "./theme";

const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;

/** 0→1 spring that starts at `delay` frames. */
export const useIn = (delay = 0, damping = 200) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return spring({ frame: frame - delay, fps, config: { damping } });
};

/** Eased 0→1 between two frames. */
export const useRamp = (from: number, to: number) => {
  const frame = useCurrentFrame();
  return interpolate(frame, [from, to], [0, 1], {
    ...clamp,
    easing: Easing.inOut(Easing.cubic),
  });
};

/** The dark backdrop with the soft magenta glow of the app's wallpaper. */
export const Backdrop: React.FC<{ children?: React.ReactNode }> = ({
  children,
}) => {
  const frame = useCurrentFrame();
  const drift = Math.sin(frame / 90) * 40;
  return (
    <AbsoluteFill style={{ backgroundColor: C.bg, fontFamily: font }}>
      <AbsoluteFill
        style={{
          background: `radial-gradient(900px 600px at ${1500 + drift}px 980px, rgba(150,60,120,0.38), transparent 70%),
            radial-gradient(800px 500px at ${300 - drift}px 120px, rgba(60,207,122,0.10), transparent 70%)`,
        }}
      />
      {children}
    </AbsoluteFill>
  );
};

/** A headline that rises and fades in. */
export const Headline: React.FC<{
  children: React.ReactNode;
  delay?: number;
  size?: number;
  style?: React.CSSProperties;
  color?: string;
}> = ({ children, delay = 0, size = 84, style, color = C.ink }) => {
  const p = useIn(delay);
  return (
    <div
      style={{
        fontFamily: font,
        fontWeight: 700,
        fontSize: size,
        lineHeight: 1.06,
        letterSpacing: "-0.035em",
        color,
        opacity: p,
        transform: `translateY(${(1 - p) * 30}px)`,
        ...style,
      }}
    >
      {children}
    </div>
  );
};

export const Sub: React.FC<{
  children: React.ReactNode;
  delay?: number;
  style?: React.CSSProperties;
}> = ({ children, delay = 0, style }) => {
  const p = useIn(delay);
  return (
    <div
      style={{
        fontFamily: font,
        fontWeight: 500,
        fontSize: 36,
        lineHeight: 1.35,
        color: C.soft,
        opacity: p,
        transform: `translateY(${(1 - p) * 20}px)`,
        ...style,
      }}
    >
      {children}
    </div>
  );
};

/** A rounded, shadowed frame for app screenshots and clips. */
export const Frame: React.FC<{
  children: React.ReactNode;
  style?: React.CSSProperties;
  radius?: number;
}> = ({ children, style, radius = 22 }) => (
  <div
    style={{
      position: "absolute",
      overflow: "hidden",
      borderRadius: radius,
      border: `1px solid ${C.line}`,
      boxShadow: "0 40px 120px -20px rgba(0,0,0,0.85)",
      backgroundColor: "#141417",
      ...style,
    }}
  >
    {children}
  </div>
);

export const Check: React.FC<{ size?: number; color?: string }> = ({
  size = 40,
  color = C.green,
}) => (
  <svg width={size} height={size} viewBox="0 0 24 24">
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
