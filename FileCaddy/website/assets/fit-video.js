// Fit a video under a byte limit, entirely in the browser (WebCodecs via Mediabunny).
// Nothing is uploaded: the file is read, decoded, re-encoded and handed back as a Blob.
//
// The approach mirrors the Mac app's FitUnderSearch: pick a bitrate from the budget, choose the
// largest resolution that still looks good at that bitrate, encode, and if the encoder overshoots,
// scale the bitrate down by the overshoot and try again.

import {
  ALL_FORMATS,
  BlobSource,
  BufferTarget,
  Conversion,
  ConversionCanceledError,
  Input,
  Mp4OutputFormat,
  Output,
  Quality,
  canEncodeVideo,
  getFirstEncodableAudioCodec,
} from '../vendor/mediabunny-1.66.5/mediabunny.min.mjs';

/** An error with a message for the person using the page, plus an optional hint. */
export class FitError extends Error {
  constructor(message, hint = '') {
    super(message);
    this.name = 'FitError';
    this.hint = hint;
  }
}

export { ConversionCanceledError };

/** Share of the limit we aim for: room for the MP4 container and encoder overshoot. */
const BUDGET_SHARE = 0.95;
/** Below this the picture falls apart, so we say "too long" instead of producing mush. */
const MIN_VIDEO_BPS = 100_000;
/** Bits per pixel per frame that H.264 needs to look decent. */
const MIN_BPP = 0.05;
/** Candidate sizes for the short edge of the frame. */
const SHORT_EDGES = [2160, 1440, 1080, 720, 540, 480, 360, 240];
const MAX_ATTEMPTS = 3;

export function webCodecsAvailable() {
  return typeof window !== 'undefined' && 'VideoEncoder' in window && 'VideoDecoder' in window;
}

const even = (n) => Math.max(2, Math.round(n / 2) * 2);

function audioBitrateFor(totalBps) {
  if (totalBps >= 1_200_000) return 128_000;
  if (totalBps >= 500_000) return 96_000;
  if (totalBps >= 250_000) return 64_000;
  return 48_000;
}

/**
 * Works out bitrates, frame rate and size for a target. Pure function, so it's easy to test.
 * @returns {{ok: true, videoBps, audioBps, fps, width, height} | {ok: false, minBytes}}
 */
export function planEncode(info, limitBytes, videoScale = 1, fixedAudioBps = null) {
  const totalBps = (limitBytes * 8 * BUDGET_SHARE) / info.duration;
  const audioBps = info.hasAudio ? (fixedAudioBps ?? audioBitrateFor(totalBps)) : 0;
  const videoBps = Math.floor((totalBps - audioBps) * videoScale);
  if (videoBps < MIN_VIDEO_BPS) {
    const minTotal = MIN_VIDEO_BPS + (info.hasAudio ? (fixedAudioBps ?? 48_000) : 0);
    return { ok: false, minBytes: Math.ceil((minTotal * info.duration) / 8 / BUDGET_SHARE) };
  }

  // High frame rates spend bits on smoothness; below ~4 Mbps they're better spent on detail.
  const fps = info.fps > 30.5 && videoBps < 4_000_000 ? 30 : info.fps;

  const srcShort = Math.min(info.width, info.height);
  const candidates = [srcShort, ...SHORT_EDGES.filter((e) => e < srcShort)];
  let scale = candidates[candidates.length - 1] / srcShort;
  for (const edge of candidates) {
    const s = edge / srcShort;
    const pixels = info.width * s * info.height * s;
    if (videoBps / (pixels * fps) >= MIN_BPP) {
      scale = s;
      break;
    }
  }
  return {
    ok: true,
    videoBps,
    audioBps,
    fps,
    width: even(info.width * scale),
    height: even(info.height * scale),
  };
}

/** Opens the file and reads what we need to plan. Caller must dispose `info.input`. */
export async function inspect(file) {
  const input = new Input({ source: new BlobSource(file), formats: ALL_FORMATS });
  try {
    try {
      await input.getFormat();
    } catch {
      throw new FitError("This file isn't a video we can read.", 'Try an MP4, MOV, WebM or MKV file.');
    }
    const video = await input.getPrimaryVideoTrack();
    if (!video) throw new FitError("This file doesn't have a video track.");
    if (!(await video.canDecode())) {
      throw new FitError(
        "This browser can't decode this video's format.",
        'iPhone (HEVC) videos work in Safari, and in Chrome or Edge on Mac and Windows. FileCaddy for Mac opens every format.',
      );
    }
    const audio = await input.getPrimaryAudioTrack();
    const duration = await input.computeDuration();
    if (!(duration > 0)) throw new FitError("We couldn't work out how long this video is.");
    const stats = await video.computePacketStats(120);
    const fps = Number.isFinite(stats.averagePacketRate) && stats.averagePacketRate > 1 ? stats.averagePacketRate : 30;
    let audioSourceBps = 0;
    if (audio) {
      const a = await audio.computePacketStats(200);
      audioSourceBps = Number.isFinite(a.averageBitrate) ? a.averageBitrate : 0;
    }
    return {
      input,
      duration,
      width: video.displayWidth,
      height: video.displayHeight,
      fps,
      hasAudio: Boolean(audio) && (await audio.canDecode()),
      audioCodec: audio?.codec ?? null,
      audioSourceBps,
    };
  } catch (e) {
    input.dispose();
    throw e;
  }
}

/**
 * AAC plays everywhere Discord does (including the iPhone app); Opus-in-MP4 doesn't. So:
 * encode AAC when the browser can, otherwise copy the original AAC track if it's affordable,
 * otherwise fall back to Opus. Returns null when the audio can't be kept at all.
 */
async function chooseAudio(info, limitBytes) {
  if (await getFirstEncodableAudioCodec(['aac'])) return { codec: 'aac', copy: false };
  const totalBps = (limitBytes * 8 * BUDGET_SHARE) / info.duration;
  const copyBps = Math.ceil(info.audioSourceBps * 1.02);
  if (info.audioCodec === 'aac' && copyBps > 0 && copyBps <= Math.max(160_000, totalBps * 0.25)) {
    return { codec: 'aac', copy: true, bps: copyBps };
  }
  if (await getFirstEncodableAudioCodec(['opus'])) return { codec: 'opus', copy: false };
  return null;
}

async function chooseVideoQuality(plan) {
  // Constant bitrate lands much closer to the target; fall back to variable where unsupported.
  const constant = new Quality({ bitrate: plan.videoBps, bitrateMode: 'constant' });
  try {
    if (await canEncodeVideo('avc', { width: plan.width, height: plan.height, quality: constant })) return constant;
  } catch {
    /* fall through */
  }
  return new Quality({ bitrate: plan.videoBps });
}

/**
 * Compresses `file` to an MP4 (H.264) no bigger than `limitBytes`.
 * @param {File} file
 * @param {number} limitBytes
 * @param {{onProgress?: (fraction: number, attempt: number) => void, signal?: AbortSignal}} [opts]
 * @returns {Promise<{blob: Blob, info: object, plan: object, attempts: number}>}
 */
export async function fitVideoUnder(file, limitBytes, { onProgress, signal } = {}) {
  if (!webCodecsAvailable()) {
    throw new FitError(
      "This browser can't compress video yet.",
      'Use a recent Chrome, Edge, Safari or Firefox on a computer.',
    );
  }
  const info = await inspect(file);
  try {
    const audio = info.hasAudio ? await chooseAudio(info, limitBytes) : null;
    const planInfo = { ...info, hasAudio: Boolean(audio) };
    const fixedAudioBps = audio?.copy ? audio.bps : null;
    let plan = planEncode(planInfo, limitBytes, 1, fixedAudioBps);
    if (!plan.ok) {
      throw new FitError(
        'This video is too long to fit under that size and still be watchable.',
        `It needs at least ${formatBytes(plan.minBytes)}. Pick a bigger limit, or trim it first.`,
      );
    }
    if (!(await canEncodeVideo('avc', { width: plan.width, height: plan.height }))) {
      throw new FitError(
        "This browser can't encode H.264 video.",
        'Use a recent Chrome, Edge, Safari or Firefox on a computer.',
      );
    }
    let videoScale = 1;
    for (let attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
      if (signal?.aborted) throw new ConversionCanceledError();
      const output = new Output({ format: new Mp4OutputFormat({ fastStart: 'in-memory' }), target: new BufferTarget() });
      const conversion = await Conversion.init({
        input: info.input,
        output,
        tracks: 'primary',
        showWarnings: false,
        video: {
          codec: 'avc',
          width: plan.width,
          height: plan.height,
          fit: 'fill',
          frameRate: plan.fps < info.fps - 0.5 ? plan.fps : undefined,
          quality: await chooseVideoQuality(plan),
          keyFrameInterval: 4,
          forceTranscode: true,
        },
        audio: !audio
          ? { discard: true }
          : audio.copy
            ? { codec: 'aac' }
            : { codec: audio.codec, quality: new Quality({ bitrate: plan.audioBps }), forceTranscode: true },
      });
      if (!conversion.isValid) {
        throw new FitError("This video can't be converted in the browser.", 'FileCaddy for Mac handles every format.');
      }
      conversion.onProgress = (p) => onProgress?.(p, attempt);
      const abort = () => conversion.cancel();
      signal?.addEventListener('abort', abort, { once: true });
      try {
        await conversion.execute();
      } finally {
        signal?.removeEventListener('abort', abort);
      }

      const buffer = output.target.buffer;
      if (buffer.byteLength <= limitBytes) {
        return { blob: new Blob([buffer], { type: 'video/mp4' }), info, plan, attempts: attempt };
      }
      // Overshot: scale the video bitrate by how far over we went, with a little extra margin.
      videoScale *= (limitBytes * 0.94) / buffer.byteLength;
      plan = planEncode(planInfo, limitBytes, videoScale, fixedAudioBps);
      if (!plan.ok) break;
    }
    throw new FitError(
      "We couldn't get this video under that size.",
      'Pick a bigger limit or trim the video. FileCaddy for Mac can trim and compress in one go.',
    );
  } finally {
    info.input.dispose();
  }
}

export function formatBytes(bytes) {
  if (bytes >= 1e9) return `${(bytes / 1e9).toFixed(2)} GB`;
  if (bytes >= 1e6) return `${(bytes / 1e6).toFixed(1)} MB`;
  if (bytes >= 1e3) return `${Math.round(bytes / 1e3)} KB`;
  return `${bytes} B`;
}
