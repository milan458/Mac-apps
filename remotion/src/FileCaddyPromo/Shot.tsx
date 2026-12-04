import React from "react";
import { Easing, Img, OffthreadVideo, interpolate, useCurrentFrame } from "remotion";

export type Cam = { f: number; cx: number; cy: number; s: number };

/**
 * A screenshot with a moving camera. Each key sets which point of the image
 * (cx, cy, 0–1) sits at the centre of the 1920×1080 screen, at scale s.
 * When the image is bigger than the screen, the camera never shows past its edge.
 */
export const Shot: React.FC<{
  src: string;
  w: number;
  h: number;
  keys: Cam[];
  centerY?: number;
  video?: boolean;
  /** Playback speed for video. */
  rate?: number;
}> = ({ src, w, h, keys, centerY = 540, video = false, rate = 1 }) => {
  const frame = useCurrentFrame();
  const fs = keys.map((k) => k.f);
  const opts = {
    extrapolateLeft: "clamp",
    extrapolateRight: "clamp",
    easing: Easing.inOut(Easing.cubic),
  } as const;
  const at = (pick: (k: Cam) => number) =>
    keys.length === 1 ? pick(keys[0]) : interpolate(frame, fs, keys.map(pick), opts);

  const s = at((k) => k.s);
  const W = w * s;
  const H = h * s;
  const fit = (c: number, size: number, half: number) =>
    size > half * 2 ? Math.min(Math.max(c, half / size), 1 - half / size) : c;
  const cx = fit(at((k) => k.cx), W, 960);
  const cy = fit(at((k) => k.cy), H, Math.min(centerY, 1080 - centerY));

  const style: React.CSSProperties = {
        position: "absolute",
        left: 960 - cx * W,
        top: centerY - cy * H,
        width: W,
        height: H,
        borderRadius: 18 * Math.max(1, s * 2),
        boxShadow: "0 40px 120px -20px rgba(0,0,0,0.85)",
        border: "1px solid rgba(255,255,255,0.1)",
  };
  return video ? <OffthreadVideo muted src={src} style={style} playbackRate={rate} /> : <Img src={src} style={style} />;
};
