import { createRequire } from 'node:module';
import { mkdir } from 'node:fs/promises';
const require = createRequire(new URL('../e2e/package.json', import.meta.url));
const { chromium } = require('playwright');
const output = process.env.PAWN_SLUG_CAPTURE_DIR || '/tmp/pawn-action-menu';
await mkdir(output, { recursive: true });
const browser = await chromium.launch({ headless: true });
const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
const polygonErrors = [];
page.on('console', message => {
  if (/Invalid polygon data|triangulation failed/i.test(message.text())) polygonErrors.push(message.text());
});
await page.addInitScript(() => {
  window.__menuEvents = [];
  window.addEventListener('message', e => {
    if (e.data?.source === 'pawn-slug-godot') window.__menuEvents.push(e.data.type);
  });
});
const eventCount = type => page.evaluate(t => window.__menuEvents.filter(x => x === t).length, type);
const waitEvent = (type, previous = 0) => page.waitForFunction(
  ({ type, previous }) => window.__menuEvents.filter(x => x === type).length > previous,
  { type, previous }, { timeout: 90000 });
try {
  const url = new URL(process.env.PAWN_ACTION_WEB_INDEX_URL || 'http://127.0.0.1:4179/index.html');
  url.search = '';
  await page.goto(url.href, { waitUntil: 'domcontentloaded', timeout: 45000 });
  await waitEvent('menu-ready');
  await page.waitForSelector('canvas.is-ready', { state: 'visible' });
  await page.waitForTimeout(300);
  if (polygonErrors.length) throw new Error('Menu emits invalid polygon errors: ' + polygonErrors[0]);
  await page.screenshot({ path: output + '/front-menu-desktop.png' });
  if (await eventCount('ready')) throw new Error('Normal boot unexpectedly entered gameplay');
  // The actual menu owns keyboard focus; Enter activates the focused Play button.
  await page.keyboard.press('Enter');
  await waitEvent('ready');
  await page.reload({waitUntil: 'domcontentloaded', timeout: 45000});
  await waitEvent('mission-restored');
  await page.keyboard.press('Escape');
  await page.waitForTimeout(250);
  await page.screenshot({ path: output + '/pause-return-menu.png' });
  for (let i = 0; i < 4; i++) {
    await page.keyboard.press('ArrowDown');
    await page.waitForTimeout(80);
  }
  await page.keyboard.press('Enter');
  await waitEvent('menu-ready');
  await page.waitForTimeout(200);
  await page.screenshot({ path: output + '/front-menu-return.png' });
  if (await eventCount('exit')) throw new Error('Local exit escaped to legacy launcher');
  if (page.url() !== url.href) throw new Error('Returning to menu navigated/reloaded Web host');
  await page.reload({waitUntil: 'domcontentloaded', timeout: 45000});
  await waitEvent('menu-ready');
  if (await eventCount('ready')) throw new Error('Menu reload silently launched gameplay');
  await page.keyboard.press('Enter');
  await waitEvent('mission-restored');
  await page.keyboard.press('Escape');
  for (let i = 0; i < 4; i++) await page.keyboard.press('ArrowDown');
  await page.keyboard.press('Enter');
  await waitEvent('menu-ready', 1);
  await page.setViewportSize({ width: 915, height: 412 });
  await page.waitForTimeout(300);
  await page.screenshot({ path: output + '/front-menu-landscape.png' });
  await page.setViewportSize({ width: 1280, height: 720 });
  await page.waitForTimeout(200);
  const key = 'pawn-action:mission:v1:industrial_front_v1';
  const original = await page.evaluate(k => sessionStorage.getItem(k), key);
  if (!original) throw new Error('Missing active save at menu');
  // Godot polls input and rebuilds the menu between rendered frames.
  // Space independent key transitions out; a burst can be consumed in one frame.
  const menuKey = async keyName => {
    await page.keyboard.press(keyName, {delay: 100});
    await page.waitForTimeout(250);
  };
  await page.locator('canvas').focus();
  await menuKey('ArrowDown');
  await menuKey('Enter');
  await page.screenshot({ path: output + '/front-menu-new-game-confirm.png' });
  // Cancel is deliberately focused first; Enter must not delete progress.
  await menuKey('Enter');
  if (await page.evaluate(k => sessionStorage.getItem(k), key) !== original) throw new Error('Cancel modified mission snapshot');
  await menuKey('ArrowDown');
  await menuKey('Enter');
  await menuKey('ArrowUp');
  await page.screenshot({ path: output + '/front-menu-new-game-selected.png' });
  const readyBefore = await eventCount('ready');
  const restoredBefore = await eventCount('mission-restored');
  await menuKey('Enter');
  try {
    await waitEvent('ready', readyBefore);
  } catch (error) {
    await page.screenshot({path: output + '/front-menu-new-game-failure.png'}).catch(() => {});
    console.error('New game confirmation state:', await page.evaluate(k => ({
      events: window.__menuEvents,
      hasSave: sessionStorage.getItem(k) !== null,
      route: sessionStorage.getItem('pawn-action:route:v1'),
    }), key));
    throw error;
  }
  if (await eventCount('mission-restored') !== restoredBefore) throw new Error('New game restored old mission');
  if (page.url() !== url.href) throw new Error('New game reloaded host');
  // Switch stages through the real menu. Leaving one stage and playing
  // another must neither restore nor overwrite the first stage's snapshot.
  const harborKey = 'pawn-action:mission:v1:harbor_raid_v1';
  const returnToMenu = async () => {
    const previous = await eventCount('menu-ready');
    await menuKey('Escape');
    for (let i = 0; i < 4; i++) await menuKey('ArrowDown');
    await menuKey('Enter');
    await waitEvent('menu-ready', previous);
  };
  await returnToMenu();
  const industrialSave = await page.evaluate(k => sessionStorage.getItem(k), key);
  if (!industrialSave) throw new Error('Missing industrial save before stage selection');
  await menuKey('ArrowDown'); // New Game
  await menuKey('ArrowDown'); // Choose stage
  await menuKey('Enter');
  await menuKey('ArrowDown'); // Harbor Raid
  const stageReadyBefore = await eventCount('ready');
  const stageRestoredBefore = await eventCount('mission-restored');
  await menuKey('Enter');
  await waitEvent('ready', stageReadyBefore);
  if (await eventCount('mission-restored') !== stageRestoredBefore) throw new Error('Fresh harbor restored another stage');
  await returnToMenu();
  const slots = await page.evaluate(({key, harborKey}) => ({
    industrial: sessionStorage.getItem(key),
    harbor: sessionStorage.getItem(harborKey),
    last: sessionStorage.getItem('pawn-action:last-stage:v1'),
  }), {key, harborKey});
  if (slots.industrial !== industrialSave || !slots.harbor || slots.last !== 'harbor_raid_v1') {
    throw new Error('Stage switch changed another slot or lost last stage');
  }
  await page.reload({waitUntil: 'domcontentloaded', timeout: 45000});
  await waitEvent('menu-ready');
  await menuKey('Enter');
  await waitEvent('mission-restored');
  const route = await page.evaluate(() => sessionStorage.getItem('pawn-action:route:v1'));
  if (route !== 'harbor_raid_v1') throw new Error('Continue selected wrong stage after menu reload');
  await returnToMenu();
  // Exercise the production bridge's visual-probe guards without a separate
  // full WASM boot. Probe calls must not inspect or mutate existing slots.
  const probeSafe = await page.evaluate(({key, harborKey}) => {
    const bridge = window.pawnActionBridge;
    const before = [key, harborKey, 'pawn-action:route:v1'].map(k => sessionStorage.getItem(k));
    window.__pawnSlugVisualProbeX = 400;
    try {
      const invisible = bridge.missionKind('industrial_front_v1') === '' && bridge.missionLastStage() === '';
      bridge.leaveMission('industrial_front_v1');
      const discarded = bridge.discardMission('industrial_front_v1');
      return invisible && !discarded && before.every((v, i) => v === sessionStorage.getItem([key, harborKey, 'pawn-action:route:v1'][i]));
    } finally { delete window.__pawnSlugVisualProbeX; }
  }, {key, harborKey});
  if (!probeSafe) throw new Error('Visual probe touched real mission state');
  // A fresh document navigation (as opposed to F5) intentionally starts
  // a new tab-scoped session and must not carry the previous slots over.
  const fresh = new URL(url);
  fresh.searchParams.set('stage', 'industrial_front_v1');
  await page.goto(fresh.href, {waitUntil: 'domcontentloaded', timeout: 45000});
  await waitEvent('ready');
  if (await eventCount('mission-restored') || await page.evaluate(k => sessionStorage.getItem(k) !== null, harborKey)) {
    throw new Error('Fresh navigation retained previous tab mission slots');
  }
  if (polygonErrors.length) throw new Error('Web runtime emits invalid polygon errors: ' + polygonErrors[0]);
  console.log('Pawn Action Web menu: real boot, play, pause, return, responsive capture, cancel-safe new game, stage isolation, probe isolation, fresh navigation');
} finally {
  await browser.close();
}
