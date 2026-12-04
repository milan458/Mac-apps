import React from "react";
import {
  AbsoluteFill,
  Img,
  interpolate,
  staticFile,
  useCurrentFrame,
} from "remotion";
import { Backdrop } from "../../FileCaddyPromo/ui";
import { Shot } from "../../FileCaddyPromo/Shot";
import { C, font } from "../../FileCaddyPromo/theme";
import {
  Card,
  clamp,
  Flash,
  project,
  Say,
  ToolChrome,
  usePop,
  useEase,
  When,
} from "../kit";
import { wf } from "../timeline";

const S = "video" as const;
const MAX = 40; // MB across the full bar

/** A file's size against a limit line. */
const LimitBar: React.FC<{
  size: number;
  limit: number;
  label: string;
  width?: number;
}> = ({ size, limit, label, width = 1000 }) => {
  const over = size > limit;
  return (
    <div style={{ position: "relative", width, height: 120, fontFamily: font }}>
      <div
        style={{
          position: "absolute",
          top: 50,
          left: 0,
          right: 0,
          height: 34,
          borderRadius: 17,
          background: "rgba(255,255,255,0.1)",
        }}
      />
      <div
        style={{
          position: "absolute",
          top: 50,
          left: 0,
          width: (Math.min(size, MAX) / MAX) * width,
          height: 34,
          borderRadius: 17,
          background: over
            ? `linear-gradient(90deg, ${C.red}, #ff8a7a)`
            : `linear-gradient(90deg, ${C.greenDeep}, ${C.green})`,
        }}
      />
      <div
        style={{
          position: "absolute",
          top: 30,
          left: (limit / MAX) * width - 2,
          width: 4,
          height: 74,
          background: C.ink,
          borderRadius: 2,
        }}
      />
      <div
        style={{
          position: "absolute",
          top: 0,
          left: (limit / MAX) * width,
          transform: "translateX(-50%)",
          color: C.ink,
          fontWeight: 650,
          fontSize: 24,
          whiteSpace: "nowrap",
        }}
      >
        {label}
      </div>
    </div>
  );
};

// home.png: the Discord · Video · 20 MB preset card.
const HOME = { w: 2908, h: 2034 };
const CAM = { cx: 0.8, cy: 0.12, s: 1.35 };
const DISCORD = { x: 0.787, y: 0.093 };

export const VideoTool: React.FC = () => {
  const frame = useCurrentFrame();
  const video = wf(S, "vo05", "Video");
  const pick = wf(S, "vo05", "Pick");
  const rest = wf(S, "vo05", "works") - 4;
  const in34 = wf(S, "vo05", "34");
  const out9 = wf(S, "vo05", "9");

  const grow = interpolate(frame, [video, video + 22], [0, 33.8], clamp);
  const shrink = interpolate(frame, [out9 - 4, out9 + 14], [33.8, 9.3], clamp);
  const click = usePop(pick + 6, 10, 260);
  const ring = project(HOME.w, HOME.h, CAM, DISCORD.x, DISCORD.y);
  const panel = usePop(rest, 18, 150);
  const leftIn = useEase(rest, rest + 12);

  return (
    <Backdrop>
      {/* 1. The file is over the limit. */}
      <When from={0} to={pick}>
        <AbsoluteFill
          style={{ alignItems: "center", justifyContent: "center", gap: 50 }}
        >
          <Card
            style={{
              display: "flex",
              alignItems: "center",
              gap: 26,
              padding: "26px 40px",
            }}
          >
            <div
              style={{
                width: 70,
                height: 70,
                borderRadius: 16,
                background: `linear-gradient(180deg, ${C.videoTop}, ${C.video})`,
              }}
            />
            <div>
              <div style={{ fontSize: 40, fontWeight: 700 }}>
                screen-recording.mp4
              </div>
              <div style={{ fontSize: 30, color: C.soft }}>
                {grow.toFixed(1)} MB
              </div>
            </div>
          </Card>
          <LimitBar size={grow} limit={20} label="Discord limit · 20 MB" />
        </AbsoluteFill>
      </When>

      {/* 2. Pick the limit: the real "Make it fit" presets. */}
      <When from={pick} to={rest}>
        <Flash at={pick} />
        <Shot
          src={staticFile("app/home.png")}
          w={HOME.w}
          h={HOME.h}
          keys={[{ f: 0, ...CAM }]}
        />
        <div
          style={{
            position: "absolute",
            left: ring.x - 190,
            top: ring.y - 125,
            width: 380,
            height: 250,
            borderRadius: 40,
            border: `6px solid ${C.green}`,
            boxShadow: `0 0 60px ${C.green}`,
            opacity: click,
            transform: `scale(${1.25 - 0.25 * click})`,
          }}
        />
        <AbsoluteFill
          style={{ justifyContent: "flex-end", padding: "0 0 90px 110px" }}
        >
          <div
            style={{
              padding: "18px 36px",
              borderRadius: 22,
              background: "rgba(10,10,12,0.9)",
              alignSelf: "flex-start",
            }}
          >
            <Say at={pick} size={84}>
              Pick the limit.
            </Say>
          </div>
        </AbsoluteFill>
      </When>

      {/* 3. FileCaddy works out the rest. */}
      <When from={rest}>
        <Flash at={rest} />
        <div
          style={{
            position: "absolute",
            left: 110,
            top: 250,
            width: 980,
            opacity: leftIn,
            fontFamily: font,
          }}
        >
          <Say at={rest} size={70} color={C.soft} weight={600}>
            FileCaddy works out the rest.
          </Say>
          <div
            style={{
              marginTop: 70,
              display: "flex",
              alignItems: "baseline",
              gap: 34,
            }}
          >
            <Say
              at={in34}
              size={112}
              color={frame >= out9 ? C.soft : C.ink}
              style={{ whiteSpace: "nowrap" }}
            >
              33.8 MB
            </Say>
            <Say
              at={out9}
              size={112}
              color={C.green}
              style={{ whiteSpace: "nowrap" }}
            >
              → 9.3 MB
            </Say>
          </div>
          <div style={{ marginTop: 60 }}>
            <LimitBar
              size={frame >= out9 - 4 ? shrink : 33.8}
              limit={20}
              label="Discord · 20 MB"
              width={920}
            />
          </div>
        </div>
        <div
          style={{
            position: "absolute",
            right: 110,
            top: 200,
            width: 600,
            height: 720,
            borderRadius: 26,
            overflow: "hidden",
            border: `1px solid ${C.line}`,
            boxShadow: "0 40px 120px -20px rgba(0,0,0,0.9)",
            opacity: panel,
            transform: `translateX(${(1 - panel) * 140}px)`,
          }}
        >
          <Img
            src={staticFile("app/stills/result-video.png")}
            style={{ width: 600, height: 720 }}
          />
        </div>
      </When>
      <ToolChrome n={1} />
    </Backdrop>
  );
};
