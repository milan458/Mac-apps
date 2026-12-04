import React from "react";
import { AbsoluteFill, interpolate, useCurrentFrame } from "remotion";
import { Backdrop } from "../../FileCaddyPromo/ui";
import { C, font } from "../../FileCaddyPromo/theme";
import {
  Card,
  CheckMark,
  clamp,
  Flash,
  Pill,
  Say,
  ToolChrome,
  usePop,
  When,
} from "../kit";
import { wf } from "../timeline";

const S = "heic" as const;

// Little stand-in photos: sky, sun and hills in different light.
const SKIES = [
  ["#ff9a5a", "#ffd29a", "#5b3b5f"],
  ["#5aa9ff", "#bfe3ff", "#2f6b4f"],
  ["#2b2d6e", "#7b5ea7", "#1b1d3a"],
  ["#ffb3c7", "#ffe0e9", "#7a4b6a"],
  ["#68d3c5", "#d4fff6", "#2d5f6b"],
  ["#f6c453", "#fff1c1", "#8a5a2b"],
  ["#9bb7ff", "#e8eeff", "#3d4a7a"],
  ["#ff7a7a", "#ffc4a3", "#4a2b3a"],
  ["#7ad18b", "#dfffe5", "#2f5a3a"],
  ["#c39bff", "#f0e4ff", "#4b3a6e"],
  ["#ffa94d", "#ffe3bf", "#3a4a5f"],
  ["#4dc3ff", "#d6f3ff", "#1f4a5f"],
];

const Photo: React.FC<{ i: number; w: number }> = ({ i, w }) => {
  const [a, b, hill] = SKIES[i % SKIES.length];
  const h = w * 0.75;
  return (
    <svg
      width={w}
      height={h}
      viewBox="0 0 160 120"
      style={{ display: "block", borderRadius: 14 }}
    >
      <defs>
        <linearGradient id={`sky${i}`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor={a} />
          <stop offset="1" stopColor={b} />
        </linearGradient>
      </defs>
      <rect width="160" height="120" fill={`url(#sky${i})`} />
      <circle
        cx={40 + ((i * 23) % 80)}
        cy={42}
        r={14}
        fill="#fff7d6"
        opacity={0.9}
      />
      <path
        d={`M0 ${90 - (i % 3) * 6} L50 60 L90 ${86 - (i % 4) * 4} L130 58 L160 80 L160 120 L0 120 Z`}
        fill={hill}
        opacity={0.85}
      />
      <path d="M0 100 L60 82 L110 98 L160 88 L160 120 L0 120 Z" fill={hill} />
    </svg>
  );
};

const PhotoCard: React.FC<{
  i: number;
  pop: number;
  flip: number;
  dates: number;
}> = ({ i, pop, flip, dates }) => {
  const frame = useCurrentFrame();
  const p = usePop(pop + i * 2, 13, 200);
  const f = usePop(flip + i * 2, 12, 220);
  const isJpg = frame >= flip + i * 2;
  const n = 4021 + i;
  if (frame < pop + i * 2) return null;
  return (
    <div
      style={{
        width: 250,
        padding: 10,
        borderRadius: 20,
        background: "rgba(30,30,35,0.96)",
        border: `1px solid ${C.line}`,
        opacity: Math.min(1, p * 1.5),
        transform: `translateY(${(1 - p) * 40}px)`,
        fontFamily: font,
        position: "relative",
      }}
    >
      <Photo i={i} w={230} />
      <div
        style={{
          position: "absolute",
          top: 18,
          right: 18,
          padding: "4px 12px",
          borderRadius: 8,
          fontWeight: 800,
          fontSize: 18,
          background: isJpg ? C.green : "#f59e0b",
          color: isJpg ? "#04210f" : "#3a2500",
          transform: `rotateY(${isJpg ? (1 - f) * 90 : 0}deg)`,
        }}
      >
        {isJpg ? "JPG" : "HEIC"}
      </div>
      <div
        style={{ marginTop: 8, fontSize: 20, fontWeight: 650, color: C.ink }}
      >
        IMG_{n}.{isJpg ? "jpg" : "HEIC"}
      </div>
      <div
        style={{
          fontSize: 17,
          color: frame >= dates ? C.green : C.soft,
          fontWeight: frame >= dates ? 700 : 500,
        }}
      >
        {12 + (i % 9)} Aug 2025 · {9 + (i % 10)}:
        {(17 + i * 7) % 60 < 10 ? "0" : ""}
        {(17 + i * 7) % 60}
      </div>
    </div>
  );
};

export const HeicTool: React.FC = () => {
  const frame = useCurrentFrame();
  const iphone = wf(S, "vo07", "iPhone");
  const refuses = wf(S, "vo07", "refuses");
  const folder = wf(S, "vo07", "A");
  const jpg = wf(S, "vo07", "JPG");
  const dates = wf(S, "vo07", "Dates");
  const dlg = usePop(iphone + 4, 13, 180);
  const shake =
    frame >= refuses && frame < refuses + 12
      ? Math.sin(frame * 2.6) * (12 - (frame - refuses))
      : 0;
  const datesPill = usePop(dates, 12, 200);

  return (
    <Backdrop>
      <When from={0} to={folder}>
        <AbsoluteFill
          style={{ alignItems: "center", justifyContent: "center" }}
        >
          <div
            style={{
              display: "flex",
              gap: 26,
              marginBottom: 60,
              opacity: 0.55,
            }}
          >
            {[0, 1, 2, 3].map((i) => (
              <div key={i} style={{ filter: "grayscale(0.6) blur(1px)" }}>
                <Photo i={i} w={200} />
              </div>
            ))}
          </div>
          <Card
            style={{
              width: 760,
              padding: "34px 40px",
              transform: `translateX(${shake}px) scale(${0.8 + 0.2 * dlg})`,
              opacity: dlg,
              display: "flex",
              gap: 28,
              alignItems: "flex-start",
            }}
          >
            <div
              style={{
                width: 70,
                height: 70,
                borderRadius: 16,
                background: "#3a3a40",
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                fontSize: 40,
                color: C.soft,
                flex: "none",
              }}
            >
              ?
            </div>
            <div>
              <div style={{ fontSize: 36, fontWeight: 750 }}>
                Can’t open IMG_4021.HEIC
              </div>
              <div style={{ fontSize: 26, color: C.soft, marginTop: 8 }}>
                This file type isn’t supported on this PC.
              </div>
              <div
                style={{
                  marginTop: 24,
                  display: "inline-block",
                  padding: "10px 34px",
                  borderRadius: 12,
                  background: "#3a3a40",
                  fontSize: 24,
                  fontWeight: 650,
                }}
              >
                OK
              </div>
            </div>
          </Card>
        </AbsoluteFill>
      </When>

      <When from={folder}>
        <Flash at={folder} />
        <AbsoluteFill
          style={{
            alignItems: "center",
            justifyContent: "center",
            paddingTop: 60,
          }}
        >
          <div
            style={{
              display: "grid",
              gridTemplateColumns: "repeat(6, 250px)",
              gap: 22,
            }}
          >
            {SKIES.map((_, i) => (
              <PhotoCard key={i} i={i} pop={folder} flip={jpg} dates={dates} />
            ))}
          </div>
        </AbsoluteFill>
        <AbsoluteFill
          style={{
            justifyContent: "flex-end",
            alignItems: "center",
            paddingBottom: 70,
          }}
        >
          <When from={jpg} to={dates}>
            <Say at={jpg} size={72}>
              A whole folder. <span style={{ color: C.green }}>Now JPG.</span>
            </Say>
          </When>
          <When from={dates}>
            <div
              style={{
                transform: `scale(${0.7 + 0.3 * datesPill})`,
                opacity: datesPill,
              }}
            >
              <Pill style={{ fontSize: 46, padding: "16px 36px" }}>
                <CheckMark size={46} color="#04210f" /> Dates kept.
              </Pill>
            </div>
          </When>
        </AbsoluteFill>
        <AbsoluteFill
          style={{
            background: `linear-gradient(90deg, transparent, rgba(60,207,122,0.25), transparent)`,
            width: 400,
            left: interpolate(frame, [jpg - 4, jpg + 30], [-400, 1920], clamp),
            opacity: frame >= jpg - 4 && frame < jpg + 30 ? 1 : 0,
          }}
        />
      </When>
      <ToolChrome n={3} />
    </Backdrop>
  );
};
