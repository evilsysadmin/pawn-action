import { createRequire } from 'node:module';
import { mkdir, writeFile } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { captureMatchedPistolJump } from './pawn_action_matched_jump.mjs';
import {makeFrameCollector, selectJumpFrames, REQUIRED_JUMP_FRAMES, PRE_ROLL_MS, POST_ROLL_LIMIT_MS} from './pawn_action_screencast_frames.mjs';
import { safeResourceUrl, makeBootFailureReport } from './pawn_action_boot_diagnostics.mjs';

const requireFromE2e = createRequire(new URL('../e2e/package.json', import.meta.url));
const { chromium } = requireFromE2e('playwright');

const indexUrl = String(
  process.env.PAWN_SLUG_GODOT_INDEX_URL ||
  'http://127.0.0.1:4179/index.html?stage=industrial_front_v1'
).trim();
const outputDir = String(process.env.PAWN_SLUG_CAPTURE_DIR || '/tmp/pawn-slug-visual').trim();
const stageIds = String(
  process.env.PAWN_SLUG_CAPTURE_STAGES ||
  'industrial_front_v1,harbor_raid_v1,alpine_fortress_v1,jungle_relay_v1'
)
  .split(',')
  .map((value) => value.trim())
  .filter(Boolean);

if (stageIds.length === 0) {
  throw new Error('Pawn Slug visual capture needs at least one stage id');
}

await mkdir(outputDir, { recursive: true });
const browser = await chromium.launch({ headless: true });
const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });

// Preserve bounded, sanitized evidence when Chromium never receives Godot's
// 'ready'. A raw timeout without page/network state cannot distinguish bad
// Web exports from a transient remote atlas or browser initialization issue.
const bootIssues = { consoleErrors: [], pageErrors: [], failedRequests: [], failedResponses: [] };
function noteBootIssue(category, detail) {
  const items = bootIssues[category];
  items.push(String(detail));
  if (items.length > 20) items.splice(0, items.length - 20);
}
page.on('console', (message) => {
  if (message.type() === 'error') noteBootIssue('consoleErrors', message.text());
});
page.on('pageerror', (error) => noteBootIssue('pageErrors', error.message));
page.on('requestfailed', (request) => {
  noteBootIssue('failedRequests', safeResourceUrl(request.url()) + ' ' + (request.failure()?.errorText || 'request-failed'));
});
page.on('response', (response) => {
  if (response.status() >= 400) {
    noteBootIssue('failedResponses', String(response.status()) + ' ' + safeResourceUrl(response.url()));
  }
});

await page.addInitScript(() => {
  window.__pawnSlugCaptureReady = false;
  window.__pawnSlugCaptureEvents = [];
  const params = new URLSearchParams(window.location.search);
  const stage = params.get('stage') || '';
  const traversalProbes = {
    industrial_front_v1: 1900,
    harbor_raid_v1: 3860,
    alpine_fortress_v1: 4200,
    jungle_relay_v1: 3820,
  };
  window.__pawnSlugGroundContactProbe = params.get('groundContactProbe') === '1';
  window.__pawnSlugGroundContactReport = null;
  const jumpProbe = params.get('jumpProbe') === '1';
  const pickupProbe = params.get('pickupProbe') === 'machinegun';
  const motionProbe = params.get('motionProbe') === '1';
  // The authored MG pickup in industrial_front_v1 is at x=1240; both repos
  // spawn 70px beforehand. Godot still owns actual pickup, weapon and firing.
  window.__pawnSlugVisualProbeX = pickupProbe ? 1170 : (jumpProbe || motionProbe) ? 110 :
    params.get('visualProbe') === '1' ? traversalProbes[stage] ?? null : null;
  // Separate non-combat sprite review from the unmodified encounter overview.
  // Existing local capture bridge only; normal runtime and staging are unchanged.
  window.__pawnSlugVisualProbeCalmRadius = pickupProbe ? 1000 : (motionProbe || jumpProbe) ? 1800 : null;
  window.__pawnSlugVisualProbeWeapon = params.get('weaponProbe') || '';
  window.addEventListener('message', (event) => {
    const data = event.data;
    if (data?.source !== 'pawn-slug-godot') return;
    window.__pawnSlugCaptureEvents.push(String(data?.type || ''));
    if (data?.type === 'ready') {
      window.__pawnSlugCaptureReady = true;
    }
  });
});

function urlForStage(stageId, { visualProbe = false, weaponProbe = '', jumpProbe = false, pickupProbe = false, groundContactProbe = false, motionProbe = false } = {}) {
  const url = new URL(indexUrl);
  url.searchParams.set('stage', stageId);
  if (visualProbe) url.searchParams.set('visualProbe', '1');
  else url.searchParams.delete('visualProbe');
  if (weaponProbe) url.searchParams.set('weaponProbe', weaponProbe);
  else url.searchParams.delete('weaponProbe');
  if (jumpProbe) url.searchParams.set('jumpProbe', '1');
  else url.searchParams.delete('jumpProbe');
  if (pickupProbe) url.searchParams.set('pickupProbe', 'machinegun');
  else url.searchParams.delete('pickupProbe');
  if (motionProbe) url.searchParams.set('motionProbe', '1');
  else url.searchParams.delete('motionProbe');
  if (groundContactProbe) url.searchParams.set('groundContactProbe', '1');
  else url.searchParams.delete('groundContactProbe');
  return url.toString();
}

async function loadStage(stageId, options = {}) {
  const url = urlForStage(stageId, options);
  for (const entries of Object.values(bootIssues)) entries.length = 0;
  try {
    await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 45_000 });
    await page.waitForSelector('canvas', { state: 'visible', timeout: 45_000 });
    await page.waitForFunction(() => window.__pawnSlugCaptureReady === true, null, { timeout: 45_000 });
  } catch (error) {
    const dom = await page.evaluate(() => ({
      ready: window.__pawnSlugCaptureReady === true,
      canvasPresent: document.querySelector('canvas') !== null,
      canvasReady: document.querySelector('canvas')?.classList.contains('is-ready') === true,
      bootPresent: document.getElementById('boot') !== null,
      events: Array.isArray(window.__pawnSlugCaptureEvents) ? window.__pawnSlugCaptureEvents.slice(-20) : [],
    })).catch(() => null);
    const report = makeBootFailureReport({
      stage: stageId, reason: error instanceof Error ? error.message : String(error),
      dom, ...bootIssues,
    });
    // The workflow uploads visual-evidence/ even when the browser step fails.
    const safeStage = stageId.replace(/[^a-z0-9_-]/gi, '_');
    const reportPath = outputDir + '/boot-failure-' + safeStage + '.json';
    await writeFile(reportPath, JSON.stringify(report, null, 2) + '\n');
    await page.screenshot({
      path: outputDir + '/boot-failure-' + safeStage + '.png',
      fullPage: false, timeout: 4000,
    }).catch(() => {});
    throw new Error('Pawn Action Web failed to become ready; diagnostics at ' +
      reportPath + ': ' + JSON.stringify(report), { cause: error });
  }
  await page.waitForTimeout(1600);

  const canvasLocator = page.locator('canvas');
  const canvas = await canvasLocator.boundingBox();
  if (!canvas || canvas.width < 640 || canvas.height < 360) {
    throw new Error(`Pawn Slug canvas is unexpectedly small for ${stageId}: ${JSON.stringify(canvas)}`);
  }
  return { stageId, url, canvas, canvasLocator };
}

const stageOverviews = [];
const captures = [];
async function assertMotionAlive(label) {
  const events = await page.evaluate(() => new URLSearchParams(location.search).get('motionProbe') === '1'
    ? window.__pawnSlugCaptureEvents.filter(type => ['player-respawn', 'gameover', 'mission-defeat-ready'].includes(type))
    : []);
  if (events.length) throw new Error('Invalid motion evidence (life lost): ' + label + ' ' + JSON.stringify(events));
}
async function capture(label) {
  const path = `${outputDir}/${label}.png`;
  await page.screenshot({ path, fullPage: false });
  await assertMotionAlive(label);
  captures.push({ label, path, kind: 'overview' });
}

async function captureDetailedCloseup(label, canvas, { followPlayer = false } = {}) {
  const path = `${outputDir}/${label}-closeup.png`;
  // The camera centers Matthias once he leaves the starting area. A fixed
  // left-edge crop would show only enemies during later jump frames.
  const clip = {
    x: Math.max(0, canvas.x + (followPlayer ? Math.min(canvas.width * 0.25, 360) : 0)),
    y: Math.max(0, canvas.y + canvas.height * 0.38),
    width: Math.min(canvas.width * 0.52, 560),
    height: Math.min(canvas.height * 0.58, 420),
  };
  await page.screenshot({ path, clip });
  await assertMotionAlive(label + '-closeup');
  captures.push({ label: `${label}-closeup`, path, kind: 'player-closeup' });
}

const expectedV6 = {
  "pistol": "f07fa7f1493e27ebbe7d5734e9389e08e69d911ff53a5365048dc15cfd44bfbf",
  "machinegun": "cd3dcb3bde1dba13e5251873ab7dc28054d24671f0fcf5a1952f3c27f9733cbb",
  "shotgun": "58e32c39e21a1aab121eb7cfe59ddb146de1f61416db63a4191ac7adedcbcf65",
  "panzerfaust": "26823f87f27ea4fa60fe4173137e9135215c37dc3bf955ab0cd0ffbb192f7c90"
};
function assertV6GroundContact(contact, weapon) {
  if (contact.error || contact.generation !== 'strict-v6-polished' || contact.weapon !== weapon ||
      contact.sha256 !== expectedV6[weapon] || contact.cellWidth !== 256 || contact.cellHeight !== 256 ||
      ![contact.floorY, contact.collisionFootY, contact.visualFootY, contact.gap, contact.canvasGap].every(Number.isFinite) ||
      Math.abs(contact.collisionFootY - contact.floorY) > 2 || Math.abs(contact.gap) > 6) {
    throw new Error('Verified Strict v6 Web grounding failed: ' + JSON.stringify(contact));
  }
}
const detailedStage = stageIds[0];
const detailed = await loadStage(detailedStage, { groundContactProbe: true });
await page.waitForFunction(() => typeof window.__pawnSlugGroundContactReport === 'string', null, { timeout: 20_000 });
const contact = JSON.parse(await page.evaluate(() => window.__pawnSlugGroundContactReport));
await writeFile(outputDir + '/web-matthias-ground-contact.json', JSON.stringify(contact, null, 2) + '\n');
await page.screenshot({ path: outputDir + '/web-matthias-ground-contact.png', fullPage: false });
console.log('MATTHIAS_WEB_GROUND_CONTACT ' + JSON.stringify(contact));
assertV6GroundContact(contact, 'pistol');
const overviewPath = `${outputDir}/stage-${detailedStage}.png`;
await page.screenshot({ path: overviewPath, fullPage: false });
stageOverviews.push({ stageId: detailedStage, url: detailed.url, canvas: detailed.canvas, path: overviewPath });

// Keep the historical filename for consumers that only need one proof image.
const legacyOutputPath = `${outputDir}/pawn-slug-industrial-runtime.png`;
await page.screenshot({ path: legacyOutputPath, fullPage: false });
await capture('00-idle');
await captureDetailedCloseup('00-idle', detailed.canvas);

// Exercise the actual Godot runtime, not only the packed sheet. The short burst
// samples almost every 16 fps run frame and makes blank/sunk/jumping frames or
// silhouette flicker obvious in the uploaded PR artifact.
const pistolMotion = await loadStage(detailedStage, { motionProbe: true });
await pistolMotion.canvasLocator.click({ position: { x: pistolMotion.canvas.width / 2, y: pistolMotion.canvas.height / 2 } });
await page.keyboard.down('ArrowRight');
await page.waitForTimeout(320);
for (let frame = 0; frame < 12; frame += 1) {
  const label = `10-run-${String(frame).padStart(2, '0')}`;
  await capture(label);
  if ([0, 3, 7, 11].includes(frame)) await captureDetailedCloseup(label, pistolMotion.canvas, { followPlayer: true });
  await page.waitForTimeout(50);
}

// Restart the bounded motion lane before run+fire. On slow screenshot
// transport, continuous movement across both sequences can reach the pit.
await page.keyboard.up('ArrowRight');
const pistolFireMotion = await loadStage(detailedStage, { motionProbe: true });
await pistolFireMotion.canvasLocator.click({ position: { x: pistolFireMotion.canvas.width / 2, y: pistolFireMotion.canvas.height / 2 } });
await page.keyboard.down('ArrowRight');
await page.waitForTimeout(160);
const pistolShotsBefore = await page.evaluate(() => window.__pawnSlugCaptureEvents.filter((type) => type === 'player-fired').length);
await page.keyboard.down('z');
for (let frame = 0; frame < 12; frame += 1) {
  const label = `20-run-fire-${String(frame).padStart(2, '0')}`;
  await capture(label);
  if ([0, 3, 7, 11].includes(frame)) await captureDetailedCloseup(label, pistolFireMotion.canvas, { followPlayer: true });
  await page.waitForTimeout(55);
}
await page.keyboard.up('z');
const pistolShotsAfter = await page.evaluate(() => window.__pawnSlugCaptureEvents.filter((type) => type === 'player-fired').length);
if (pistolShotsAfter <= pistolShotsBefore) {
  throw new Error('Pawn Action Web: real keyboard pistol fire never reached Godot');
}
await page.keyboard.up('ArrowRight');
await page.waitForTimeout(260);
await capture('30-idle-after-run-fire');

// Crouch is another high-risk body-anchor transition and costs almost nothing
// to sample while the runtime is already warm.
await page.keyboard.down('ArrowDown');
await page.waitForTimeout(160);
for (let frame = 0; frame < 4; frame += 1) {
  const label = `40-crouch-${String(frame).padStart(2, '0')}`;
  await capture(label);
  if ([0, 2, 3].includes(frame)) await captureDetailedCloseup(label, pistolFireMotion.canvas, { followPlayer: true });
  await page.waitForTimeout(90);
}
await page.keyboard.up('ArrowDown');

// Dedicated SMG render/switch proof. The local PR capture uses a JS-only
// visual probe rather than depending on combat traversal. Staging E2E remains
// responsible for proving the real pickup path and weapon-pickup event.
const smgStage = await loadStage(detailedStage, { weaponProbe: 'machinegun', motionProbe: true });
const smgProbeSelected = await page.evaluate(() => (
  Array.isArray(window.__pawnSlugCaptureEvents)
  && window.__pawnSlugCaptureEvents.includes('weapon-changed')
));
if (!smgProbeSelected) {
  throw new Error('Pawn Slug SMG visual probe did not emit weapon-changed');
}
await smgStage.canvasLocator.click({ position: { x: smgStage.canvas.width / 2, y: smgStage.canvas.height / 2 } });
await capture('50-smg-selected-immediate');
await captureDetailedCloseup('50-smg-selected-immediate', smgStage.canvas);
await page.waitForTimeout(100);
await capture('51-smg-selected-after-100ms');
await captureDetailedCloseup('51-smg-selected-after-100ms', smgStage.canvas);

await page.keyboard.down('ArrowRight');
for (let frame = 0; frame < 13; frame += 1) {
  const label = `52-smg-run-${String(frame).padStart(2, '0')}`;
  await capture(label);
  if ([0, 4, 8, 12].includes(frame)) await captureDetailedCloseup(label, smgStage.canvas, { followPlayer: true });
  await page.waitForTimeout(48);
}

await page.keyboard.up('ArrowRight');
const smgFireMotion = await loadStage(detailedStage, { weaponProbe: 'machinegun', motionProbe: true });
if (!(await page.evaluate(() => window.__pawnSlugCaptureEvents.includes('weapon-changed')))) {
  throw new Error('SMG fire motion probe did not equip machinegun');
}
await smgFireMotion.canvasLocator.click({ position: { x: smgFireMotion.canvas.width / 2, y: smgFireMotion.canvas.height / 2 } });
await page.keyboard.down('ArrowRight');
await page.waitForTimeout(160);
const smgShotsBefore = await page.evaluate(() => window.__pawnSlugCaptureEvents.filter((type) => type === 'player-fired').length);
await page.keyboard.down('z');
for (let frame = 0; frame < 13; frame += 1) {
  const label = `53-smg-run-fire-${String(frame).padStart(2, '0')}`;
  await capture(label);
  if ([0, 4, 8, 12].includes(frame)) await captureDetailedCloseup(label, smgFireMotion.canvas, { followPlayer: true });
  await page.waitForTimeout(55);
}
await page.keyboard.up('z');
const smgShotsAfter = await page.evaluate(() => window.__pawnSlugCaptureEvents.filter((type) => type === 'player-fired').length);
if (smgShotsAfter <= smgShotsBefore) {
  throw new Error('Pawn Action Web: real keyboard SMG fire never reached Godot');
}
await page.keyboard.up('ArrowRight');
await page.waitForTimeout(120);
await capture('54-smg-idle');
await captureDetailedCloseup('54-smg-idle', smgFireMotion.canvas, { followPlayer: true });

// Cross-repository matched SMG frame: repeat the exact normal pickup path
// used by the legacy Chess Studio capture, not a pre-equipped gun at level start.
// Both captures use 1280x720, industrial_front_v1, spawn x=1170, the x=1240
// authored pickup and stop movement on the real Godot weapon-changed event.
const matchedStage = await loadStage(detailedStage, { pickupProbe: true });
const matchEvents = await page.evaluate(() => window.__pawnSlugCaptureEvents);
if (!matchEvents.includes('ready') || matchEvents.includes('weapon-changed')) {
  throw new Error('Matched Pawn Action pickup must begin with a ready pistol');
}
await matchedStage.canvasLocator.click({ position: {
  x: matchedStage.canvas.width / 2, y: matchedStage.canvas.height / 2,
} });
await page.keyboard.down('ArrowRight');
try {
  await page.waitForFunction(
    () => window.__pawnSlugCaptureEvents.includes('weapon-changed'),
    null, { timeout: 6500 },
  );
} finally {
  await page.keyboard.up('ArrowRight');
}
const pickupEvents = await page.evaluate(() => window.__pawnSlugCaptureEvents);
if (!pickupEvents.includes('weapon-pickup')) {
  throw new Error('Matched Pawn Action SMG did not emit real weapon-pickup');
}
// Capture the transient HUD gain before the subsequent firing probe.
await capture('56-smg-pickup-notice');
let matchedFired = false;
for (let attempt = 0; attempt < 24 && !matchedFired; attempt += 1) {
  const before = await page.evaluate(() => window.__pawnSlugCaptureEvents.filter(
    type => type === 'player-fired').length);
  await page.keyboard.down('z');
  try { await page.waitForTimeout(240); }
  finally { await page.keyboard.up('z'); }
  matchedFired = await page.evaluate(previous =>
    window.__pawnSlugCaptureEvents.filter(type => type === 'player-fired').length > previous,
    before);
  if (!matchedFired) await page.waitForTimeout(450);
}
if (!matchedFired) {
  throw new Error('Matched Pawn Action SMG pickup never fired after 24 pulses');
}
await capture('57-smg-pickup-matched');
await captureDetailedCloseup('57-smg-pickup-matched', matchedStage.canvas, { followPlayer: true });
const matchedSmgProof = {
  method: 'pistol_ready_then_authored_pickup_at_x1240',
  stage: detailedStage, captureSpawnX: 1170, authoredPickupX: 1240,
  viewport: { width: 1280, height: 720 },
  screenshot: '57-smg-pickup-matched.png',
  ready: true, weaponPickup: true, weaponChanged: true,
  firedAfterPickup: true,
  events: await page.evaluate(() => window.__pawnSlugCaptureEvents.slice(-50)),
};

// Capture jump from a fresh, enemy-calm starting lane instead of the area
// reached after running and firing, where overhead platforms may cancel lift.
// A real Godot bridge event fires only after >=80 px of physics ascent.
// A slow shared runner can starve the PNG transport despite a correct jump.
// Allow one fresh, independently verified recording only for insufficient
// compositor frames. Never retry a failed ascent, landing, boot or crop gate.
async function recordSmgJump(attempt) {
  const jumpStage = await loadStage(detailedStage, { weaponProbe: 'machinegun', jumpProbe: true });
  if (!(await page.evaluate(() => window.__pawnSlugCaptureEvents.includes('weapon-changed')))) {
    throw new Error('SMG jump probe did not equip machinegun');
  }
  await jumpStage.canvasLocator.click({ position: { x: jumpStage.canvas.width / 2, y: jumpStage.canvas.height / 2 } });
  const count = type => page.evaluate(t => window.__pawnSlugCaptureEvents.filter(event => event === t).length, type);
  const airborneBefore = await count('player-airborne');
  const landedBefore = await count('player-landed');
  const screencast = await page.context().newCDPSession(page);
  const collector = makeFrameCollector();
  const jumpFrames = collector.frames;
  screencast.on('Page.screencastFrame', ({ data, sessionId }) => {
    // ACK before work on the payload. Chromium throttles unacknowledged frames.
    void screencast.send('Page.screencastFrameAck', { sessionId }).catch(() => {});
    collector.add(data);
  });
  await screencast.send('Page.startScreencast', {
    format: 'png', everyNthFrame: 1, maxWidth: 1280, maxHeight: 720,
  });
  let coreFrameCount = 0;
  let postRollMs = 0;
  try {
    // Let the compositor deliver the initial grounded frame before input.
    await page.waitForTimeout(PRE_ROLL_MS);
    try {
      await page.keyboard.down('ArrowRight');
      await page.keyboard.down('Space');
      // Preserve the same input duration and native compositor resolution.
      await page.waitForTimeout(2600);
    } finally {
      await page.keyboard.up('Space');
      await page.keyboard.up('ArrowRight');
    }
    coreFrameCount = jumpFrames.length;
    // Keep recording the real settling/landing tail only when transport
    // under-sampled. Do not extend input, repeat frames or synthesize pixels.
    while (jumpFrames.length < REQUIRED_JUMP_FRAMES && postRollMs < POST_ROLL_LIMIT_MS) {
      await page.waitForTimeout(100);
      postRollMs += 100;
    }
  } finally {
    await screencast.send('Page.stopScreencast').catch(() => {});
    await screencast.detach().catch(() => {});
  }
  const airborneAfter = await count('player-airborne');
  let landedAfter = await count('player-landed');
  if (airborneAfter > airborneBefore && landedAfter <= landedBefore) {
    // Preserve diagnostic samples even when the real landing gate fails.
    await page.waitForFunction(before =>
      window.__pawnSlugCaptureEvents.filter(type => type === 'player-landed').length > before,
      landedBefore, { timeout: 4_000 }).catch(error => {
        if (error.name !== 'TimeoutError') throw error;
      });
    landedAfter = await count('player-landed');
  }
  const physicsPassed = airborneAfter > airborneBefore && landedAfter > landedBefore;
  const accepted = physicsPassed && jumpFrames.length >= REQUIRED_JUMP_FRAMES;
  const dir = accepted ? outputDir + '/jump-screencast-source'
    : outputDir + '/jump-screencast-rejected-' + attempt;
  await mkdir(dir, { recursive: true });
  for (let i = 0; i < jumpFrames.length; i += 1) {
    await writeFile(dir + '/frame-' + String(i).padStart(3, '0') + '.png', Buffer.from(jumpFrames[i], 'base64'));
  }
  await writeFile(dir + '/capture.json', JSON.stringify({
    source: 'chromium-cdp-compositor', sourceFrameCount: jumpFrames.length,
    durationMs: PRE_ROLL_MS + 2600 + postRollMs,
    inputHoldMs: 2600, preRollMs: PRE_ROLL_MS, postRollMs, coreFrameCount,
    selectedFrameCount: accepted ? REQUIRED_JUMP_FRAMES : 0, attempt, accepted,
    airborneBefore, airborneAfter, landedBefore, landedAfter,
  }, null, 2) + '\n');
  if (!physicsPassed) {
    throw new Error('Real SMG jump failed ascent or landing gate: ' +
      JSON.stringify({ airborneBefore, airborneAfter, landedBefore, landedAfter }));
  }
  return { jumpStage, jumpFrames, airborneBefore, airborneAfter, landedBefore, landedAfter, accepted };
}

let jumpRecording = await recordSmgJump(1);
if (!jumpRecording.accepted) {
  console.warn('SMG jump compositor under-sampled (' + jumpRecording.jumpFrames.length +
    ' frames); physics passed, recording one fresh attempt');
  jumpRecording = await recordSmgJump(2);
}
if (!jumpRecording.accepted) {
  throw new Error('Chromium screencast delivered fewer than 16 real jump frames on both attempts; last count: ' +
    jumpRecording.jumpFrames.length);
}
const { jumpStage, jumpFrames, airborneBefore, airborneAfter, landedBefore, landedAfter } = jumpRecording;
const selectedJumpIndices = selectJumpFrames(jumpFrames);
for (let frame = 0; frame < selectedJumpIndices.length; frame += 1) {
  const label = `55-smg-jump-fall-${String(frame).padStart(2, '0')}`;
  const path = `${outputDir}/${label}.png`;
  const sampled = selectedJumpIndices[frame];
  await writeFile(path, Buffer.from(jumpFrames[sampled], 'base64'));
  captures.push({ label, path, kind: 'overview' });
}
execFileSync('python3', ['scripts/pawn_action_jump_screencast_crops.py', outputDir], {
  stdio: 'inherit',
});
for (const frame of [0, 3, 7, 11, 15]) {
  const label = `55-smg-jump-fall-${String(frame).padStart(2, '0')}-closeup`;
  captures.push({ label, path: `${outputDir}/${label}.png`, kind: 'player-closeup' });
}
await page.waitForTimeout(100);
await capture('56-smg-landed');
await captureDetailedCloseup('56-smg-landed', jumpStage.canvas, { followPlayer: true });
const jumpProof = {
  minHeightPx: 80, airborneBefore, airborneAfter, landedBefore, landedAfter,
};

// Legacy-compatible real pistol jump from the stationary x=110 initial lane.
// Isolate animation review using the same real x=110 jump probe as the SMG
// capture. The unmodified encounter is captured and tested separately.
const matchedJumpStage = await loadStage(detailedStage, { jumpProbe: true });
const matchedPistolJumpProof = await captureMatchedPistolJump(
  page, outputDir, { eventKey: '__pawnSlugCaptureEvents', source: 'current' },
);
if (matchedJumpStage.stageId !== 'industrial_front_v1') {
  throw new Error('Matched jump did not load industrial stage');
}
for (const label of ['60-pistol-jump-idle', '61-pistol-jump-apex', '62-pistol-jump-landed']) {
  captures.push({ label, path: outputDir + '/' + label + '.png', kind: 'matched-pistol-jump' });
}

// Real combat evidence, separately from sprite-motion proof. The existing
// visual probe only equips the weapon and calms the starting lane; actual
// keyboard input, projectiles, fuse and FX remain owned by Godot.
async function captureCombatClip(label, key, eventType, holdMs, tailMs) {
  const dir = `${outputDir}/combat-fx/${label}`;
  await mkdir(dir, { recursive: true });
  const session = await page.context().newCDPSession(page);
  const frames = [];
  const started = performance.now();
  let lastFrameMs = -100;
  let eventMs = null;
  let before = 0;
  let after = 0;
  session.on('Page.screencastFrame', ({ data, sessionId }) => {
    const ms = Math.round(performance.now() - started);
    if (frames.length < 72 && ms - lastFrameMs >= 65) {
      frames.push({ ms, png: Buffer.from(data, 'base64') });
      lastFrameMs = ms;
    }
    void session.send('Page.screencastFrameAck', { sessionId }).catch(() => {});
  });
  const count = () => page.evaluate((type) =>
    window.__pawnSlugCaptureEvents.filter(value => value === type).length, eventType);
  before = await count();
  try {
    await session.send('Page.startScreencast', {
      format: 'png', everyNthFrame: 1, maxWidth: 1280, maxHeight: 720,
    });
    await page.keyboard.down(key);
    await page.waitForFunction(({ type, previous }) =>
      window.__pawnSlugCaptureEvents.filter(value => value === type).length > previous,
      { type: eventType, previous: before }, { timeout: 5000 });
    eventMs = Math.round(performance.now() - started);
    if (holdMs > 0) await page.waitForTimeout(holdMs);
    await page.keyboard.up(key);
    await page.waitForTimeout(tailMs);
    after = await count();
  } finally {
    await page.keyboard.up(key).catch(() => {});
    await session.send('Page.stopScreencast').catch(() => {});
    await session.detach().catch(() => {});
    const records = [];
    for (let i = 0; i < frames.length; i += 1) {
      const file = `frame-${String(i).padStart(3, '0')}.png`;
      await writeFile(`${dir}/${file}`, frames[i].png);
      records.push({ file, elapsedMs: frames[i].ms });
    }
    await writeFile(`${dir}/capture.json`, JSON.stringify({
      source: 'chromium-cdp-compositor', label, eventType, eventMs,
      before, after, frames: records,
      reviewStatus: 'pending-human-visual-review',
    }, null, 2) + '\n');
  }
  if (after <= before || frames.length < 5 ||
      !frames.some(frame => frame.ms >= eventMs + Math.min(300, tailMs))) {
    throw new Error(`Insufficient real combat frames/events for ${label}: ${frames.length}, ${before}->${after}`);
  }
  return { label, eventType, events: after - before, frames: frames.length, manifest: `combat-fx/${label}/capture.json` };
}

const combatFxProof = [];
for (const weapon of ['shotgun', 'panzerfaust']) {
  const combatStage = await loadStage(detailedStage, { weaponProbe: weapon, jumpProbe: true });
  if (!(await page.evaluate(() => window.__pawnSlugCaptureEvents.includes('weapon-changed')))) {
    throw new Error(`Combat FX probe did not equip ${weapon}`);
  }
  await combatStage.canvasLocator.click({ position: { x: combatStage.canvas.width / 2, y: combatStage.canvas.height / 2 } });
  // Release immediately after the first real shot: a single discharge and tail.
  combatFxProof.push(await captureCombatClip(weapon, 'z', 'player-fired', 0, weapon === 'panzerfaust' ? 2200 : 1500));
  if (weapon === 'shotgun') {
    // Capture full grenade flight, detonation and smoke without synchronous
    // screenshot stalls. No direct explosion injection or fake gameplay event.
    combatFxProof.push(await captureCombatClip('grenade', 'x', 'grenade-thrown', 0, 4200));
  }
}

// Capture one representative traversal sector where the new industrial
// ladder, pit mouth and stepping-route platforms share the same viewport.
// This is a real Godot runtime frame; the probe only chooses the starting X.
const traversalProbe = await loadStage(detailedStage, { visualProbe: true });
const traversalProbePath = `${outputDir}/stage-${detailedStage}-traversal.png`;
await page.screenshot({ path: traversalProbePath, fullPage: false });
stageOverviews.push({
  stageId: detailedStage,
  variant: 'traversal',
  url: traversalProbe.url,
  canvas: traversalProbe.canvas,
  path: traversalProbePath,
});

// Every shipped stage gets a first-screen visual proof. This keeps scenery,
// parallax and map-authored props reviewable without multiplying the expensive
// movement-frame sequence four times.
for (const stageId of stageIds.slice(1)) {
  const stage = await loadStage(stageId);
  const path = `${outputDir}/stage-${stageId}.png`;
  await page.screenshot({ path, fullPage: false });
  stageOverviews.push({ stageId, variant: 'overview', url: stage.url, canvas: stage.canvas, path });

  const traversal = await loadStage(stageId, { visualProbe: true });
  const traversalPath = `${outputDir}/stage-${stageId}-traversal.png`;
  await page.screenshot({ path: traversalPath, fullPage: false });
  stageOverviews.push({
    stageId,
    variant: 'traversal',
    url: traversal.url,
    canvas: traversal.canvas,
    path: traversalPath,
  });
}

await writeFile(
  `${outputDir}/runtime-visual-health.json`,
  `${JSON.stringify({
    schema: 7,
    detailedStage,
    jumpProof,
    matchedSmgProof,
    matchedPistolJumpProof,
    combatFxProof,
    stageOverviews,
    captures,
  }, null, 2)}\n`,
  'utf8',
);

console.log(JSON.stringify({
  detailedStage,
  stageOverviews: stageOverviews.length,
  captures: captures.length,
  legacyOutputPath,
}));
// Each selected weapon must really install its pinned v6 bank at the correct
// grounded pose. No forced CDN failure or mocked image responses.
try {
  for (const weapon of ['machinegun', 'shotgun', 'panzerfaust']) {
    const scene = await loadStage(detailedStage, { weaponProbe: weapon, jumpProbe: true, groundContactProbe: true });
    await page.waitForFunction(() => typeof window.__pawnSlugGroundContactReport === 'string', null, { timeout: 20_000 });
    const result = JSON.parse(await page.evaluate(() => window.__pawnSlugGroundContactReport));
    await writeFile(outputDir + '/web-matthias-v6-' + weapon + '.json', JSON.stringify(result, null, 2) + '\n');
    await captureDetailedCloseup('web-matthias-v6-' + weapon, scene.canvas);
    console.log('MATTHIAS_V6_WEB_PRIMARY ' + JSON.stringify(result));
    assertV6GroundContact(result, weapon);
  }
} finally {
  await browser.close();
}
