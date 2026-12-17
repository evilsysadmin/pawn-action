// Keep original lossless CDP payloads; avoid decoding PNG base64 on the ACK path.
export const REQUIRED_JUMP_FRAMES = 16;
export const MAX_SOURCE_FRAMES = 160;
export const PRE_ROLL_MS = 200;
export const POST_ROLL_LIMIT_MS = 1000;

export function makeFrameCollector() {
  const frames = [];
  const seen = new Set();
  return {
    add(data) {
      if (typeof data !== 'string' || !data.length || frames.length >= MAX_SOURCE_FRAMES || seen.has(data)) return false;
      seen.add(data);
      frames.push(data);
      return true;
    },
    frames,
  };
}

export function selectJumpFrames(frames) {
  if (frames.length < REQUIRED_JUMP_FRAMES || new Set(frames).size !== frames.length) {
    throw new Error('Insufficient distinct original compositor frames');
  }
  return Array.from({length: REQUIRED_JUMP_FRAMES}, (_, index) =>
    Math.round(index * (frames.length - 1) / (REQUIRED_JUMP_FRAMES - 1)));
}
