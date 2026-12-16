import { createRequire } from 'node:module';
import { mkdir } from 'node:fs/promises';
const require = createRequire(new URL('../e2e/package.json', import.meta.url));
const { chromium } = require('playwright');
const output = process.env.PAWN_SLUG_CAPTURE_DIR || '/tmp/pawn-action-menu';
await mkdir(output, { recursive: true });
const browser = await chromium.launch({ headless: true });
const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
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
  console.log('Pawn Action Web menu: real boot, play, pause, return, responsive capture, cancel-safe new game');
} finally {
  await browser.close();
}
