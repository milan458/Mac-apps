import React from "react";
import { Img, Sequence, staticFile, useCurrentFrame } from "remotion";
import { Backdrop } from "../ui";
import { C, font } from "../theme";

const BEAT = 15;
// Tool tiles from the app's home screen.
const TOOLS = [
  ["compress-video", "Shrink videos."],
  ["convert-images", "Convert images."],
  ["merge-pdfs", "Merge PDFs."],
  ["remove-background", "Remove backgrounds."],
  ["heic-to-jpg", "HEIC to JPG."],
  ["trim", "Trim clips."],
  ["extract-text", "Copy text from images."],
  ["transcribe", "Transcribe."],
] as const;
export const MONTAGE_DURATION = BEAT * TOOLS.length;

const Beat: React.FC<{ tile: string; text: string }> = ({ tile, text }) => {
  const f = useCurrentFrame();
  const t = Math.min(1, f / 5);
  const S = 1.72;
  return (
    <>
      <div
        style={{
          position: "absolute",
          left: 110,
          top: 0,
          bottom: 0,
          width: 820,
          display: "flex",
          alignItems: "center",
          fontFamily: font,
          fontWeight: 700,
          fontSize: 96,
          lineHeight: 1.04,
          letterSpacing: "-0.035em",
          color: C.ink,
          opacity: t,
          transform: `translateX(${(1 - t) * -24}px)`,
        }}
      >
        {text}
      </div>
      <Img
        src={staticFile(`app/tiles/${tile}.png`)}
        style={{
          position: "absolute",
          left: 1000,
          top: 540 - (337 * S) / 2,
          width: 484 * S,
          height: 337 * S,
          borderRadius: 40,
          boxShadow: "0 40px 120px -20px rgba(0,0,0,0.9)",
          transform: `scale(${1.08 - 0.08 * t})`,
          opacity: t,
        }}
      />
    </>
  );
};

export const Montage: React.FC = () => (
  <Backdrop>
    {TOOLS.map(([tile, text], i) => (
      <Sequence key={tile} from={i * BEAT} durationInFrames={BEAT} layout="none">
        <Beat tile={tile} text={text} />
      </Sequence>
    ))}
  </Backdrop>
);
