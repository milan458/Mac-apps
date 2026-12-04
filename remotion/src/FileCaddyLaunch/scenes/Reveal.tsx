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
import { clamp, Say, usePop, useEase, When } from "../kit";
import { wf } from "../timeline";

const S = "reveal" as const;

export const Reveal: React.FC = () => {
  const frame = useCurrentFrame();
  const or = wf(S, "vo03", "Or");
  const name = wf(S, "vo03", "FileCaddy");
  const n51 = wf(S, "vo03", "51");
  const one = wf(S, "vo03", "one");
  const runs = wf(S, "vo03", "Everything");
  const nothing = wf(S, "vo03", "Nothing");
  const ever = wf(S, "vo03", "Ever");

  const icon = usePop(or, 11, 120);
  const up = useEase(n51 - 4, n51 + 14);
  const toShot = useEase(runs - 8, runs + 6);
  const glow = 0.5 + 0.5 * Math.sin(frame / 12);
  const count = Math.round(interpolate(frame, [n51, n51 + 18], [0, 51], clamp));
  const everDim = interpolate(frame, [ever - 4, ever + 4], [0, 0.78], clamp);
  const everShake =
    frame >= ever && frame < ever + 10
      ? Math.sin(frame * 2.7) * (10 - (frame - ever))
      : 0;

  return (
    <Backdrop>
      {/* The app itself, once the voice says where it runs. */}
      <AbsoluteFill style={{ opacity: toShot }}>
        <Shot
          src={staticFile("app/home.png")}
          w={2908}
          h={2034}
          keys={[
            { f: runs - 8, cx: 0.5, cy: 0.5, s: 0.56 },
            { f: ever, cx: 0.5, cy: 0.42, s: 0.62 },
          ]}
        />
        <AbsoluteFill
          style={{
            background:
              "linear-gradient(180deg, rgba(10,10,12,0) 40%, rgba(10,10,12,0.96) 78%)",
          }}
        />
        <AbsoluteFill
          style={{
            justifyContent: "flex-end",
            alignItems: "center",
            paddingBottom: 90,
          }}
        >
          <When from={runs} to={nothing}>
            <Say at={runs} size={96}>
              Runs on your Mac.
            </Say>
          </When>
          <When from={nothing}>
            <Say at={nothing} size={96}>
              Nothing gets uploaded.
            </Say>
          </When>
        </AbsoluteFill>
      </AbsoluteFill>

      {/* Icon, name, and the tool count. */}
      <AbsoluteFill
        style={{
          opacity: Math.max(0, 1 - toShot * 2),
          alignItems: "center",
          justifyContent: "center",
        }}
      >
        <div
          style={{
            position: "absolute",
            width: 520,
            height: 520,
            borderRadius: 260,
            background: `radial-gradient(circle, rgba(60,207,122,${0.22 + 0.1 * glow}), transparent 70%)`,
            opacity: icon * (1 - up),
          }}
        />
        <div
          style={{
            display: "flex",
            flexDirection: "column",
            alignItems: "center",
            transform: `translateY(${-250 * up}px) scale(${1 - 0.45 * up})`,
          }}
        >
          <Img
            src={staticFile("brand/icon.svg")}
            style={{
              width: 260,
              height: 260,
              transform: `scale(${0.4 + 0.6 * icon}) rotate(${(1 - icon) * -12}deg)`,
              opacity: Math.min(1, icon * 1.6),
            }}
          />
          <Say at={name} size={132} style={{ marginTop: 18 }}>
            FileCaddy
          </Say>
        </div>
        <When from={n51}>
          <div
            style={{
              position: "absolute",
              top: 470,
              display: "flex",
              alignItems: "baseline",
              gap: 30,
              fontFamily: font,
            }}
          >
            <div
              style={{
                fontSize: 230,
                fontWeight: 800,
                color: C.green,
                letterSpacing: "-0.05em",
                width: 280,
                textAlign: "right",
              }}
            >
              {count}
            </div>
            <div>
              <Say at={n51 + 6} size={88}>
                file tools.
              </Say>
              <Say
                at={one}
                size={60}
                color={C.soft}
                weight={600}
                style={{ marginTop: 10 }}
              >
                One Mac app.
              </Say>
            </div>
          </div>
        </When>
      </AbsoluteFill>

      <When from={ever}>
        <AbsoluteFill
          style={{ backgroundColor: `rgba(10,10,12,${everDim})` }}
        />
        <AbsoluteFill
          style={{
            alignItems: "center",
            justifyContent: "center",
            transform: `translateX(${everShake}px)`,
          }}
        >
          <Say at={ever} size={260} color={C.green}>
            Ever.
          </Say>
        </AbsoluteFill>
      </When>
    </Backdrop>
  );
};
