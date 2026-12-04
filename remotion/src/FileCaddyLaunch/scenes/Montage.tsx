import React from "react";
import { AbsoluteFill, Img, Sequence, staticFile } from "remotion";
import { Backdrop } from "../../FileCaddyPromo/ui";
import { Shot } from "../../FileCaddyPromo/Shot";
import { C } from "../../FileCaddyPromo/theme";
import { Flash, Say, Tile, usePop, When } from "../kit";
import { wf } from "../timeline";

const S = "montage" as const;

const VERBS: { word: string; say: string; tile: string }[] = [
  { word: "converts", say: "Converts.", tile: "convert-images" },
  { word: "trims", say: "Trims.", tile: "trim" },
  { word: "merges", say: "Merges.", tile: "merge-pdfs" },
  { word: "signs", say: "Signs.", tile: "sign-pdf" },
  { word: "redacts", say: "Redacts.", tile: "redact-pdf" },
  { word: "renames", say: "Renames.", tile: "batch-rename" },
  { word: "watermarks", say: "Watermarks.", tile: "watermark" },
  { word: "reads", say: "Reads text in screenshots.", tile: "extract-text" },
];

const Beat: React.FC<{ at: number; say: string; tile: string; i: number }> = ({
  at,
  say,
  tile,
  i,
}) => {
  const t = usePop(at, 13, 200);
  const long = say.length > 14;
  return (
    <AbsoluteFill>
      <Flash />
      <div
        style={{
          position: "absolute",
          right: 130,
          top: 230,
          transform: `translateX(${(1 - t) * 160}px) rotate(${(i % 2 ? 2 : -2) * (1 - t) + (i % 2 ? 1.5 : -1.5)}deg) scale(${0.9 + 0.1 * t})`,
          opacity: t,
        }}
      >
        <Tile name={tile} width={820} />
      </div>
      <div
        style={{
          position: "absolute",
          left: 110,
          top: long ? 360 : 420,
          width: long ? 820 : 900,
        }}
      >
        <Say at={at} size={long ? 104 : 150}>
          {say}
        </Say>
      </div>
    </AbsoluteFill>
  );
};

export const Montage: React.FC = () => {
  const beats = VERBS.map((v) => ({ ...v, at: wf(S, "vo10", v.word) }));
  const plus = wf(S, "vo10", "Plus");
  const ai = wf(S, "vo10", "Even");
  const aiIn = usePop(ai, 16, 160);
  return (
    <Backdrop>
      <Sequence durationInFrames={beats[0].at}>
        <AbsoluteFill
          style={{ alignItems: "center", justifyContent: "center" }}
        >
          <Say at={4} size={120} color={C.soft}>
            It also…
          </Say>
        </AbsoluteFill>
      </Sequence>
      {beats.map((b, i) => (
        <Sequence
          key={b.word}
          from={b.at}
          durationInFrames={
            (i < beats.length - 1 ? beats[i + 1].at : plus) - b.at
          }
        >
          <Beat at={0} say={b.say} tile={b.tile} i={i} />
        </Sequence>
      ))}
      <When from={plus} to={ai}>
        <Flash at={plus} />
        <Sequence from={plus} durationInFrames={ai - plus}>
          <Shot
            video
            src={staticFile("app/tools-filter.mp4")}
            w={2908}
            h={2034}
            keys={[
              { f: 0, cx: 0.4, cy: 0.35, s: 0.75 },
              { f: ai - plus, cx: 0.45, cy: 0.45, s: 0.6 },
            ]}
          />
        </Sequence>
        <AbsoluteFill
          style={{
            background:
              "linear-gradient(180deg, rgba(10,10,12,0) 45%, rgba(10,10,12,0.95) 80%)",
          }}
        />
        <AbsoluteFill
          style={{
            justifyContent: "flex-end",
            alignItems: "center",
            paddingBottom: 90,
          }}
        >
          <Say at={plus} size={100}>
            Plus a few dozen more.{" "}
            <span style={{ color: C.green }}>51 in all.</span>
          </Say>
        </AbsoluteFill>
      </When>
      <When from={ai}>
        <Flash at={ai} />
        <AbsoluteFill style={{ alignItems: "center", paddingTop: 110 }}>
          <Say at={ai} size={86}>
            Even your AI apps can use them.
          </Say>
        </AbsoluteFill>
        <div
          style={{
            position: "absolute",
            left: 960 - 520,
            top: 300 + (1 - aiIn) * 120,
            width: 1040,
            height: 1040 * (904 / 1240),
            borderRadius: 24,
            overflow: "hidden",
            boxShadow: "0 50px 140px -30px rgba(0,0,0,0.95)",
            opacity: aiIn,
          }}
        >
          <Img
            src={staticFile("app/stills/ai-apps.png")}
            style={{ width: "100%", height: "100%" }}
          />
        </div>
        <AbsoluteFill
          style={{
            background:
              "linear-gradient(180deg, rgba(10,10,12,0) 80%, rgba(10,10,12,1) 100%)",
          }}
        />
      </When>
    </Backdrop>
  );
};
