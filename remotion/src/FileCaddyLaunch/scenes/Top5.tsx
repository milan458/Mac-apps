import React from "react";
import { AbsoluteFill, useCurrentFrame } from "remotion";
import { Backdrop } from "../../FileCaddyPromo/ui";
import { C, font } from "../../FileCaddyPromo/theme";
import { Say, Tile, TOP5, usePop } from "../kit";
import { wf } from "../timeline";

const S = "top5" as const;

const Slot: React.FC<{ i: number; at: number }> = ({ i, at }) => {
  const frame = useCurrentFrame();
  const p = usePop(at + i * 4, 13, 180);
  if (frame < at + i * 4) return null;
  return (
    <div
      style={{
        display: "flex",
        flexDirection: "column",
        alignItems: "center",
        gap: 18,
        opacity: Math.min(1, p * 1.5),
        transform: `translateY(${(1 - p) * 120}px) rotate(${(i - 2) * 2 * (1 - p)}deg)`,
      }}
    >
      <Tile name={TOP5[i].tile} width={316} />
      <div
        style={{
          display: "flex",
          alignItems: "center",
          gap: 12,
          fontFamily: font,
        }}
      >
        <div
          style={{
            width: 42,
            height: 42,
            borderRadius: 21,
            background: C.green,
            color: "#04210f",
            fontWeight: 800,
            fontSize: 24,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
          }}
        >
          {i + 1}
        </div>
        <div style={{ color: C.ink, fontWeight: 650, fontSize: 28 }}>
          {TOP5[i].name}
        </div>
      </div>
    </div>
  );
};

export const Top5: React.FC = () => {
  const here = wf(S, "vo04", "Here");
  const five = wf(S, "vo04", "five");
  return (
    <Backdrop>
      <AbsoluteFill style={{ alignItems: "center", paddingTop: 170 }}>
        <Say at={here} size={130}>
          The top <span style={{ color: C.green }}>5</span>.
        </Say>
        <Say
          at={here + 8}
          size={44}
          color={C.soft}
          weight={550}
          style={{ marginTop: 18 }}
        >
          The tools people reach for first.
        </Say>
      </AbsoluteFill>
      <AbsoluteFill
        style={{
          flexDirection: "row",
          justifyContent: "center",
          alignItems: "flex-end",
          gap: 32,
          paddingBottom: 150,
        }}
      >
        {TOP5.map((_, i) => (
          <Slot key={i} i={i} at={five} />
        ))}
      </AbsoluteFill>
    </Backdrop>
  );
};
