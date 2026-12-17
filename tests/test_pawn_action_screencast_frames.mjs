import test from 'node:test';
import assert from 'node:assert/strict';
import {makeFrameCollector, selectJumpFrames, REQUIRED_JUMP_FRAMES, MAX_SOURCE_FRAMES} from '../scripts/pawn_action_screencast_frames.mjs';

test('collector retains distinct original payloads in order and bounds memory', () => {
  const collector = makeFrameCollector();
  assert.equal(collector.add('first'), true);
  assert.equal(collector.add('first'), false);
  assert.equal(collector.add(''), false);
  for (let i = 0; i < MAX_SOURCE_FRAMES + 10; i++) collector.add('sample-' + i);
  assert.equal(collector.frames.length, MAX_SOURCE_FRAMES);
  assert.equal(collector.frames[0], 'first');
  assert.equal(collector.frames[1], 'sample-0');
});

test('selection never pads, duplicates or fabricates a short recording', () => {
  const frames = Array.from({length: REQUIRED_JUMP_FRAMES - 1}, (_, i) => String(i));
  assert.throws(() => selectJumpFrames(frames), /Insufficient distinct/);
  assert.throws(() => selectJumpFrames([...frames, frames[0]]), /Insufficient distinct/);
  frames.push('real-extra-frame');
  assert.deepEqual(selectJumpFrames(frames), Array.from({length: 16}, (_, i) => i));
  frames.push('real-extra-frame-2', 'real-extra-frame-3');
  const indices = selectJumpFrames(frames);
  assert.equal(indices.length, 16);
  assert.equal(new Set(indices).size, 16);
  assert.equal(indices[0], 0);
  assert.equal(indices.at(-1), frames.length - 1);
});
