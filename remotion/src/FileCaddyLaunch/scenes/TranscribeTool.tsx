import React from "react";
import { AbsoluteFill, interpolate, useCurrentFrame } from "remotion";
import { Backdrop } from "../../FileCaddyPromo/ui";
import { C, font } from "../../FileCaddyPromo/theme";
import { Card, CheckMark, clamp, Pill, ToolChrome, usePop, When } from "../kit";
import { wf } from "../timeline";

const S = "transcribe" as const;
const TEXT =
  "Okay, note to self. Send the slides on Monday, shrink that video before Discord complains, and stop uploading taxes to random websites.";

const Wave: React.FC<{ playing: boolean }> = ({ playing }) => {
  const frame = useCurrentFrame();
  return (
    <div style={{ display: "flex", alignItems: "center", gap: 6, height: 120 }}>
      {Array.from({ length: 34 }).map((_, i) => {
        const base =
          0.25 + 0.75 * Math.abs(Math.sin(i * 1.7) * Math.cos(i * 0.6));
        const live = playing
          ? 0.55 + 0.45 * Math.abs(Math.sin(frame / 4 + i * 0.9))
          : 1;
        return (
          <div
            key={i}
            style={{
              width: 9,
              height: 110 * base * live,
              borderRadius: 5,
              background: C.green,
              opacity: 0.85,
            }}
          />
        );
      })}
    </div>
  );
};

export const TranscribeTool: React.FC = () => {
  const frame = useCurrentFrame();
  const voice = wf(S, "vo09", "voice");
  const text = wf(S, "vo09", "text");
  const subs = wf(S, "vo09", "subtitles");
  const without = wf(S, "vo09", "without");
  const memo = usePop(voice - 6, 14, 180);
  const tx = usePop(text - 4, 14, 180);
  const sr = usePop(subs, 14, 180);
  const local = usePop(without, 12, 200);
  const chars = Math.round(
    interpolate(frame, [text, text + 55], [0, TEXT.length], clamp),
  );

  return (
    <Backdrop>
      <AbsoluteFill
        style={{
          flexDirection: "row",
          alignItems: "center",
          justifyContent: "center",
          gap: 60,
          paddingBottom: 40,
        }}
      >
        <Card
          style={{
            width: 560,
            padding: 36,
            opacity: memo,
            transform: `translateY(${(1 - memo) * 50}px)`,
          }}
        >
          <div style={{ display: "flex", alignItems: "center", gap: 18 }}>
            <div
              style={{
                width: 60,
                height: 60,
                borderRadius: 30,
                background: C.red,
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
              }}
            >
              <div
                style={{
                  width: 18,
                  height: 30,
                  borderRadius: 9,
                  background: "#fff",
                }}
              />
            </div>
            <div>
              <div style={{ fontSize: 34, fontWeight: 750 }}>Voice memo</div>
              <div style={{ fontSize: 24, color: C.soft }}>
                Monday thoughts.m4a · 2:14
              </div>
            </div>
          </div>
          <div style={{ marginTop: 30 }}>
            <Wave playing={frame < without} />
          </div>
        </Card>
        <div
          style={{
            display: "flex",
            flexDirection: "column",
            gap: 28,
            width: 760,
          }}
        >
          <Card
            style={{
              padding: 34,
              opacity: tx,
              transform: `translateX(${(1 - tx) * 60}px)`,
            }}
          >
            <div
              style={{
                fontSize: 22,
                fontWeight: 700,
                color: C.green,
                letterSpacing: "0.08em",
              }}
            >
              TEXT
            </div>
            <div
              style={{
                fontSize: 32,
                lineHeight: 1.4,
                marginTop: 10,
                minHeight: 180,
              }}
            >
              {TEXT.slice(0, chars)}
              <span
                style={{
                  opacity: frame % 20 < 10 && chars < TEXT.length ? 1 : 0,
                  color: C.green,
                }}
              >
                ▍
              </span>
            </div>
          </Card>
          <When from={subs}>
            <Card
              style={{
                padding: "26px 34px",
                opacity: sr,
                transform: `translateX(${(1 - sr) * 60}px)`,
                fontFamily: "Menlo, monospace",
              }}
            >
              <div
                style={{
                  fontSize: 22,
                  fontWeight: 700,
                  color: C.green,
                  letterSpacing: "0.08em",
                  fontFamily: font,
                }}
              >
                SUBTITLES · .SRT
              </div>
              <div style={{ fontSize: 24, color: C.soft, marginTop: 10 }}>
                1
              </div>
              <div style={{ fontSize: 24, color: C.soft }}>
                00:00:00,400 --&gt; 00:00:02,900
              </div>
              <div
                style={{
                  fontSize: 26,
                  color: C.ink,
                  fontFamily: font,
                  fontWeight: 600,
                }}
              >
                Okay, note to self.
              </div>
            </Card>
          </When>
        </div>
      </AbsoluteFill>
      <When from={without}>
        <AbsoluteFill
          style={{
            justifyContent: "flex-end",
            alignItems: "center",
            paddingBottom: 70,
          }}
        >
          <div
            style={{ opacity: local, transform: `scale(${0.7 + 0.3 * local})` }}
          >
            <Pill style={{ fontSize: 40, padding: "14px 34px" }}>
              <CheckMark size={42} color="#04210f" /> Done on your Mac. Nothing
              uploaded.
            </Pill>
          </div>
        </AbsoluteFill>
      </When>
      <ToolChrome n={5} />
    </Backdrop>
  );
};
