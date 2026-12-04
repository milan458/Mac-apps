import React from "react";
import { AbsoluteFill, interpolate, useCurrentFrame } from "remotion";
import { Backdrop } from "../../FileCaddyPromo/ui";
import { C, font } from "../../FileCaddyPromo/theme";
import { CheckMark, clamp, Flash, Say, usePop, When } from "../kit";
import { wf } from "../timeline";

const S = "promises" as const;

const Row: React.FC<{ at: number; children: React.ReactNode }> = ({
  at,
  children,
}) => {
  const frame = useCurrentFrame();
  const p = usePop(at, 14, 200);
  if (frame < at) return null;
  return (
    <div
      style={{
        display: "flex",
        alignItems: "center",
        gap: 26,
        opacity: p,
        transform: `translateX(${(1 - p) * -50}px)`,
        fontFamily: font,
        fontWeight: 750,
        fontSize: 70,
        letterSpacing: "-0.03em",
        color: C.ink,
      }}
    >
      <CheckMark size={62} />
      {children}
    </div>
  );
};

/** The kind of pop-up FileCaddy doesn't have. It gets swatted. */
const Nag: React.FC<{ at: number }> = ({ at }) => {
  const frame = useCurrentFrame();
  const inP = usePop(at, 10, 200);
  const out = interpolate(frame, [at + 26, at + 40], [0, 1], { ...clamp });
  if (frame < at || out >= 1) return null;
  return (
    <div
      style={{
        position: "absolute",
        right: 140,
        top: 300,
        width: 560,
        padding: 34,
        borderRadius: 26,
        background: "linear-gradient(160deg,#7c3aed,#db2777)",
        color: "#fff",
        fontFamily: font,
        boxShadow: "0 40px 110px -20px rgba(0,0,0,0.9)",
        transform: `scale(${(0.6 + 0.4 * inP) * (1 - out * 0.6)}) rotate(${out * 40}deg) translate(${out * 600}px, ${out * -300}px)`,
        opacity: 1 - out,
      }}
    >
      <div style={{ fontSize: 26, fontWeight: 700, opacity: 0.85 }}>
        LIMITED TIME!!
      </div>
      <div
        style={{
          fontSize: 52,
          fontWeight: 900,
          lineHeight: 1.05,
          marginTop: 8,
        }}
      >
        Upgrade to PRO ✦ 70% off
      </div>
      <div style={{ fontSize: 24, marginTop: 12, opacity: 0.9 }}>
        Unlock the button you were just using.
      </div>
      <div
        style={{
          marginTop: 22,
          display: "inline-block",
          padding: "12px 30px",
          borderRadius: 14,
          background: "#fff",
          color: "#7c3aed",
          fontWeight: 800,
          fontSize: 28,
        }}
      >
        Go Pro now
      </div>
      {frame >= at + 20 ? (
        <div
          style={{
            position: "absolute",
            inset: 0,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            fontSize: 300,
            fontWeight: 300,
            color: C.red,
            textShadow: "0 0 30px rgba(0,0,0,0.6)",
          }}
        >
          ✕
        </div>
      ) : null}
    </div>
  );
};

export const Promises: React.FC = () => {
  const r1 = wf(S, "vo11", "never");
  const r2 = wf(S, "vo11", "never", 1);
  const r3 = wf(S, "vo11", "No");
  const r4 = wf(S, "vo11", "No", 1);
  const r5 = wf(S, "vo11", "No", 2);
  const pay = wf(S, "vo11", "Pay");
  const price = wf(S, "vo11", "$19");
  const yours = wf(S, "vo11", "yours");
  const proud = wf(S, "vo11", "We're");
  return (
    <Backdrop>
      <When from={0} to={pay}>
        <div style={{ position: "absolute", left: 130, top: 72 }}>
          <Say at={4} size={40} color={C.soft} weight={600}>
            The fine print:
          </Say>
        </div>
        <div
          style={{
            position: "absolute",
            left: 130,
            top: 170,
            display: "flex",
            flexDirection: "column",
            gap: 30,
          }}
        >
          <Row at={r1}>Never overwrites your original.</Row>
          <Row at={r2}>Never hands you a bigger file.</Row>
          <Row at={r3}>No account.</Row>
          <Row at={r4}>No subscription.</Row>
          <Row at={r5}>No “Go Pro” pop-ups.</Row>
        </div>
        <Nag at={r5 + 2} />
      </When>
      <When from={pay}>
        <Flash at={pay} />
        <AbsoluteFill
          style={{
            alignItems: "center",
            justifyContent: "center",
            flexDirection: "column",
          }}
        >
          <Say at={pay} size={90} color={C.soft} weight={650}>
            Pay once.
          </Say>
          <Say
            at={price}
            size={300}
            color={C.green}
            weight={800}
            style={{ marginTop: -10 }}
          >
            $19
          </Say>
          <Say at={yours} size={90} style={{ marginTop: -16 }}>
            It’s yours.
          </Say>
          <Say
            at={proud}
            size={40}
            color={C.soft}
            weight={500}
            style={{ marginTop: 40, fontStyle: "italic" }}
          >
            We’re a little proud of that.
          </Say>
        </AbsoluteFill>
      </When>
    </Backdrop>
  );
};
