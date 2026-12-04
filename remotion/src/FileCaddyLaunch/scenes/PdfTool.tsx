import React from "react";
import {
  AbsoluteFill,
  Sequence,
  interpolate,
  staticFile,
  useCurrentFrame,
} from "remotion";
import { Backdrop } from "../../FileCaddyPromo/ui";
import { Shot } from "../../FileCaddyPromo/Shot";
import { C } from "../../FileCaddyPromo/theme";
import { clamp, Pill, Say, ToolChrome, When } from "../kit";
import { wf } from "../timeline";

const S = "pdf" as const;
const W = 2904;
const H = 2030;
const DONE_IN_CLIP = 54; // pdf-done.mp4 shows "Done" from this frame
const CLIP = 101; // pdf-done.mp4 length

export const PdfTool: React.FC = () => {
  const frame = useCurrentFrame();
  const mb = wf(S, "vo06", "64");
  const form = wf(S, "vo06", "form");
  const done = wf(S, "vo06", "Done");
  const pct = wf(S, "vo06", "97");
  const text = wf(S, "vo06", "The");
  const doneStart = done - DONE_IN_CLIP;
  const leftScrim = interpolate(
    frame,
    [doneStart - 6, doneStart],
    [1, 0],
    clamp,
  );
  const topScrim =
    interpolate(frame, [done, done + 12], [0, 1], clamp) *
    interpolate(frame, [text - 8, text], [1, 0], clamp);

  return (
    <Backdrop>
      {/* The real recording: 63.9 MB in, "Under 5 MB" picked. Slowed to fit the line. */}
      <Sequence durationInFrames={doneStart}>
        <Shot
          video
          src={staticFile("app/pdf-pick.mp4")}
          rate={64 / doneStart}
          w={W}
          h={H}
          keys={[
            { f: 0, cx: 0.7, cy: 0.4, s: 0.9 },
            { f: doneStart, cx: 0.72, cy: 0.45, s: 1.02 },
          ]}
        />
      </Sequence>
      <Sequence from={doneStart} durationInFrames={CLIP}>
        <Shot
          video
          src={staticFile("app/pdf-done.mp4")}
          w={W}
          h={H}
          keys={[
            { f: 0, cx: 0.7, cy: 0.7, s: 0.95 },
            { f: 16, cx: 0.5, cy: 0.5, s: 0.5 },
            { f: DONE_IN_CLIP - 2, cx: 0.5, cy: 0.5, s: 0.5 },
            { f: DONE_IN_CLIP + 14, cx: 0.37, cy: 0.745, s: 0.92 },
          ]}
        />
      </Sequence>
      <Sequence from={doneStart + CLIP}>
        <Shot
          src={staticFile("app/stills/pdf-done-last.png")}
          w={W}
          h={H}
          keys={[
            { f: 0, cx: 0.37, cy: 0.745, s: 0.92 },
            { f: text - doneStart - CLIP - 4, cx: 0.37, cy: 0.745, s: 0.92 },
            { f: text - doneStart - CLIP + 14, cx: 0.37, cy: 0.26, s: 1.5 },
            { f: 400, cx: 0.37, cy: 0.3, s: 1.6 },
          ]}
        />
      </Sequence>

      <AbsoluteFill
        style={{
          background:
            "linear-gradient(90deg, rgba(10,10,12,1) 0%, rgba(10,10,12,1) 42%, rgba(10,10,12,0) 54%)",
          opacity: leftScrim,
        }}
      />
      <When from={0} to={doneStart}>
        <div style={{ position: "absolute", left: 110, top: 330, width: 780 }}>
          <Say at={mb} size={110}>
            A 63.9 MB PDF.
          </Say>
          <When from={form}>
            <div style={{ marginTop: 34 }}>
              <Say at={form} size={40}>
                <Pill
                  bg="rgba(255,90,82,0.16)"
                  color="#ff8a80"
                  style={{ fontSize: 40, border: `2px solid ${C.red}` }}
                >
                  The form takes 5 MB.
                </Pill>
              </Say>
            </div>
          </When>
        </div>
      </When>

      <AbsoluteFill
        style={{
          background:
            "linear-gradient(180deg, rgba(10,10,12,1) 0%, rgba(10,10,12,1) 34%, rgba(10,10,12,0) 46%)",
          opacity: topScrim,
        }}
      />
      <When from={done} to={text}>
        <AbsoluteFill style={{ alignItems: "center", paddingTop: 170 }}>
          <Say at={done} size={104}>
            63.9 MB → 1.3 MB. <span style={{ color: C.green }}>Done.</span>
          </Say>
          <Say
            at={pct}
            size={52}
            color={C.soft}
            weight={600}
            style={{ marginTop: 18 }}
          >
            97% smaller. Under the 5 MB limit.
          </Say>
        </AbsoluteFill>
      </When>
      <When from={text}>
        <AbsoluteFill
          style={{
            justifyContent: "flex-end",
            alignItems: "center",
            paddingBottom: 80,
          }}
        >
          <div
            style={{
              padding: "18px 42px",
              borderRadius: 22,
              background: "rgba(10,10,12,0.92)",
            }}
          >
            <Say at={text} size={76}>
              The text doesn’t even notice.
            </Say>
          </div>
        </AbsoluteFill>
      </When>
      <ToolChrome n={2} />
    </Backdrop>
  );
};
