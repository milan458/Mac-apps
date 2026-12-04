import React from "react";
import {
  AbsoluteFill,
  Easing,
  Img,
  interpolate,
  staticFile,
  useCurrentFrame,
} from "remotion";
import { Backdrop, Check, Headline, useIn } from "../ui";
import { C, font } from "../theme";

// Real numbers from the app: a 177.6 MB screen recording fitted under Discord's 20 MB.
const FROM_MB = 177.6;
const TO_MB = 18.4;
const LIMIT_MB = 20;

const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;

const CARD_W = 460;
const CARD_H = 330;
const PANEL_X = 1360;
const ROW_Y = 620;

export const HOOK_DURATION = 225;

export const Hook: React.FC = () => {
  const frame = useCurrentFrame();

  const cardIn = useIn(0);
  const panelIn = useIn(6);
  const pillIn = useIn(92);

  // Card x: enter, try to upload, bounce back, then glide into the panel.
  const tryX = interpolate(frame, [28, 48], [0, 1], {
    ...clamp,
    easing: Easing.in(Easing.cubic),
  });
  const backX = interpolate(frame, [50, 72], [0, 1], {
    ...clamp,
    easing: Easing.out(Easing.back(1.6)),
  });
  const intoX = interpolate(frame, [168, 192], [0, 1], {
    ...clamp,
    easing: Easing.inOut(Easing.cubic),
  });
  const startX = 560 - (1 - cardIn) * 500;
  const hitX = PANEL_X - 240 - CARD_W / 2 + 10;
  let x = startX + (hitX - 560) * tryX * (1 - backX);
  x = x + (PANEL_X - x) * intoX;

  // Shrinking: size counts down on a log scale; the card gets smaller.
  const shrink = interpolate(frame, [108, 162], [0, 1], {
    ...clamp,
    easing: Easing.inOut(Easing.cubic),
  });
  const mb = Math.exp(
    Math.log(FROM_MB) + (Math.log(TO_MB) - Math.log(FROM_MB)) * shrink,
  );
  const scale = 1 - 0.24 * shrink;

  const rejected = frame >= 50 && frame < 100;
  const accepted = frame >= 190;
  const shake =
    frame >= 50 && frame < 72 ? Math.sin((frame - 50) * 1.9) * (72 - frame) * 1.1 : 0;

  const panelBorder = accepted ? C.green : rejected ? C.red : C.line;
  const okIn = useIn(190);

  const headline1Out = interpolate(frame, [128, 140], [1, 0], clamp);

  return (
    <Backdrop>
      {/* Headlines */}
      <AbsoluteFill
        style={{ alignItems: "center", paddingTop: 120, opacity: headline1Out }}
      >
        <Headline delay={8} size={96}>
          Too big to send?
        </Headline>
      </AbsoluteFill>
      <AbsoluteFill style={{ alignItems: "center", paddingTop: 120 }}>
        {frame >= 136 ? (
          <Headline delay={136} size={96}>
            Fit any file under any limit.
          </Headline>
        ) : null}
      </AbsoluteFill>

      {/* Upload panel (a generic chat app with Discord's free limit) */}
      <div
        style={{
          position: "absolute",
          left: PANEL_X - 240 + shake,
          top: ROW_Y - 210,
          width: 480,
          height: 420,
          borderRadius: 28,
          background: "rgba(255,255,255,0.06)",
          border: `2px solid ${panelBorder}`,
          boxShadow: accepted
            ? `0 0 80px -10px ${C.green}66`
            : rejected
              ? `0 0 80px -10px ${C.red}55`
              : "none",
          opacity: panelIn,
          transform: `translateX(${(1 - panelIn) * 300}px)`,
          fontFamily: font,
          color: C.ink,
        }}
      >
        <div style={{ padding: "26px 30px", display: "flex", alignItems: "center", gap: 14 }}>
          <div style={{ width: 14, height: 14, borderRadius: 7, background: "#5865f2" }} />
          <div style={{ fontWeight: 700, fontSize: 30 }}>Discord</div>
          <div style={{ marginLeft: "auto", fontSize: 24, color: C.soft, fontWeight: 600 }}>
            {LIMIT_MB} MB max
          </div>
        </div>
        <div
          style={{
            position: "absolute",
            left: 30,
            right: 30,
            top: 92,
            bottom: 30,
            borderRadius: 20,
            border: `2px dashed ${accepted ? C.green : rejected ? C.red : "rgba(255,255,255,0.22)"}`,
            display: "flex",
            alignItems: "flex-end",
            justifyContent: "center",
            paddingBottom: 18,
          }}
        >
          {rejected ? (
            <div style={{ color: C.red, fontWeight: 700, fontSize: 28 }}>
              File too large
            </div>
          ) : accepted ? (
            <div
              style={{
                display: "flex",
                alignItems: "center",
                gap: 10,
                color: C.green,
                fontWeight: 700,
                fontSize: 28,
                opacity: okIn,
              }}
            >
              <Check size={30} /> Sent
            </div>
          ) : (
            <div style={{ color: C.soft, fontWeight: 600, fontSize: 26 }}>
              Drop a file to upload
            </div>
          )}
        </div>
      </div>

      {/* FileCaddy pill: appears over the card while it works */}
      <div
        style={{
          position: "absolute",
          left: 560 - 250,
          top: ROW_Y - CARD_H / 2 - 110,
          width: 500,
          display: "flex",
          justifyContent: "center",
          opacity: pillIn * interpolate(frame, [166, 176], [1, 0], clamp),
          transform: `translateY(${(1 - pillIn) * -20}px)`,
        }}
      >
        <div
          style={{
            display: "flex",
            alignItems: "center",
            gap: 14,
            padding: "12px 22px 12px 12px",
            borderRadius: 999,
            background: "rgba(255,255,255,0.1)",
            border: `1px solid ${C.line}`,
            fontFamily: font,
            fontSize: 26,
            fontWeight: 600,
            color: C.ink,
          }}
        >
          <Img src={staticFile("brand/icon.svg")} style={{ width: 48, height: 48 }} />
          Fit under Discord, {LIMIT_MB} MB
        </div>
      </div>

      {/* The file */}
      <div
        style={{
          position: "absolute",
          left: x - CARD_W / 2,
          top: ROW_Y - CARD_H / 2,
          width: CARD_W,
          height: CARD_H,
          transform: `scale(${scale}) translateY(${accepted ? 0 : 0}px)`,
          opacity: cardIn,
          borderRadius: 24,
          background: "#1b1b1f",
          border: `1px solid ${C.line}`,
          boxShadow: "0 30px 80px -20px rgba(0,0,0,0.9)",
          overflow: "hidden",
          fontFamily: font,
          color: C.ink,
        }}
      >
        {/* thumbnail: a tiny screen recording */}
        <div
          style={{
            height: 220,
            background:
              "linear-gradient(135deg, #2a2a31 0%, #1d1d22 100%)",
            position: "relative",
          }}
        >
          <div
            style={{
              position: "absolute",
              left: 40,
              top: 30,
              right: 40,
              bottom: 24,
              borderRadius: 10,
              background: "#3a3a42",
              overflow: "hidden",
            }}
          >
            <div style={{ height: 18, background: "#4a4a54", display: "flex", gap: 6, alignItems: "center", paddingLeft: 8 }}>
              {["#ff5f57", "#febc2e", "#28c840"].map((c) => (
                <div key={c} style={{ width: 8, height: 8, borderRadius: 4, background: c }} />
              ))}
            </div>
            {[0, 1, 2].map((i) => (
              <div
                key={i}
                style={{
                  margin: "14px 16px 0",
                  height: 14,
                  width: `${80 - i * 18}%`,
                  borderRadius: 7,
                  background: "#55555f",
                }}
              />
            ))}
          </div>
          <div
            style={{
              position: "absolute",
              left: 16,
              top: 14,
              padding: "4px 10px",
              borderRadius: 8,
              background: C.video,
              fontSize: 18,
              fontWeight: 800,
            }}
          >
            MP4
          </div>
        </div>
        <div style={{ padding: "18px 24px" }}>
          <div style={{ fontSize: 26, fontWeight: 600 }}>ScreenRecording.mp4</div>
          <div
            style={{
              marginTop: 6,
              display: "flex",
              alignItems: "baseline",
              gap: 12,
            }}
          >
            <div
              style={{
                fontSize: 34,
                fontWeight: 800,
                fontVariantNumeric: "tabular-nums",
                color: mb <= LIMIT_MB ? C.green : frame >= 50 && shrink === 0 ? C.red : C.ink,
              }}
            >
              {mb.toFixed(1)} MB
            </div>
            {shrink > 0 && shrink < 1 ? (
              <div style={{ fontSize: 22, color: C.soft }}>was {FROM_MB} MB</div>
            ) : null}
          </div>
        </div>
        {/* progress bar while working */}
        <div
          style={{
            position: "absolute",
            left: 0,
            bottom: 0,
            height: 6,
            width: `${shrink * 100}%`,
            background: C.green,
            opacity: frame < 168 ? 1 : 0,
          }}
        />
      </div>
    </Backdrop>
  );
};
