import React from "react";
import {
  AbsoluteFill,
  Img,
  interpolate,
  staticFile,
  useCurrentFrame,
} from "remotion";
import { Backdrop } from "../../FileCaddyPromo/ui";
import { C, font } from "../../FileCaddyPromo/theme";
import { clamp, Pill, Say, ToolChrome, usePop, When } from "../kit";
import { wf } from "../timeline";

const S = "bg" as const;
const PICS = ["plant", "headphones", "mug"];
const W = 520;
const H = Math.round(W * (658 / 1220));

const checker =
  "repeating-conic-gradient(#2c2c32 0% 25%, #3a3a42 0% 50%) 50% / 36px 36px";

const Pic: React.FC<{ name: string; i: number; gone: number; at: number }> = ({
  name,
  i,
  gone,
  at,
}) => {
  const frame = useCurrentFrame();
  const p = usePop(at + i * 4, 14, 180);
  const start = gone + i * 4;
  const wipe = interpolate(frame, [start, start + 16], [0, 100], clamp);
  return (
    <div
      style={{
        width: W,
        height: H,
        borderRadius: 24,
        overflow: "hidden",
        position: "relative",
        background: checker,
        border: `1px solid ${C.line}`,
        boxShadow: "0 40px 100px -24px rgba(0,0,0,0.9)",
        opacity: p,
        transform: `translateY(${(1 - p) * 60}px)`,
      }}
    >
      <Img
        src={staticFile(`app/bg/${name}.jpg`)}
        style={{
          position: "absolute",
          inset: 0,
          width: W,
          height: H,
          clipPath: `inset(0 0 0 ${wipe}%)`,
        }}
      />
      <Img
        src={staticFile(`app/bg/${name}-cut.png`)}
        style={{
          position: "absolute",
          inset: 0,
          width: W,
          height: H,
          clipPath: `inset(0 ${100 - wipe}% 0 0)`,
        }}
      />
      {wipe > 0 && wipe < 100 ? (
        <div
          style={{
            position: "absolute",
            top: 0,
            bottom: 0,
            left: `${wipe}%`,
            width: 4,
            background: C.green,
            boxShadow: `0 0 30px 6px ${C.green}`,
          }}
        />
      ) : null}
    </div>
  );
};

export const BgTool: React.FC = () => {
  const frame = useCurrentFrame();
  const bgs = wf(S, "vo08", "Backgrounds");
  const gone = wf(S, "vo08", "Gone");
  const whole = wf(S, "vo08", "A");
  const count = Math.round(
    interpolate(frame, [whole, whole + 30], [3, 24], clamp),
  );
  const pill = usePop(whole, 12, 200);
  return (
    <Backdrop>
      <AbsoluteFill style={{ alignItems: "center", paddingTop: 190 }}>
        <When from={bgs} to={gone}>
          <Say at={bgs} size={96}>
            Backgrounds?
          </Say>
        </When>
        <When from={gone}>
          <Say at={gone} size={96} color={C.green}>
            Gone.
          </Say>
        </When>
      </AbsoluteFill>
      <AbsoluteFill
        style={{
          flexDirection: "row",
          justifyContent: "center",
          alignItems: "center",
          gap: 36,
          paddingTop: 90,
        }}
      >
        {PICS.map((p, i) => (
          <Pic key={p} name={p} i={i} gone={gone} at={0} />
        ))}
      </AbsoluteFill>
      <When from={whole}>
        <AbsoluteFill
          style={{
            justifyContent: "flex-end",
            alignItems: "center",
            paddingBottom: 120,
          }}
        >
          <div
            style={{
              opacity: pill,
              transform: `scale(${0.7 + 0.3 * pill})`,
              fontFamily: font,
            }}
          >
            <Pill style={{ fontSize: 42, padding: "16px 36px" }}>
              A whole folder at once · {count} of 24 done
            </Pill>
          </div>
        </AbsoluteFill>
      </When>
      <ToolChrome n={4} />
    </Backdrop>
  );
};
