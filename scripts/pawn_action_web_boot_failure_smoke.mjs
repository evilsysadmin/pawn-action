import { createRequire } from 'node:module';
import { readFile, mkdir } from 'node:fs/promises';
import assert from 'node:assert/strict';
import {runInNewContext} from 'node:vm';

const requireFromE2e = createRequire(new URL('../e2e/package.json', import.meta.url));
const { chromium } = requireFromE2e('playwright');
const outputDir = process.env.PAWN_SLUG_CAPTURE_DIR || '/tmp/pawn-action-boot-failure';
await mkdir(outputDir, { recursive: true });

// Test the actual Web shell in Chromium, but replace Godot with an explicit
// rejected Engine. This does NOT impersonate a real gameplay or atlas smoke.
const template = await readFile(
  new URL('../games/pawn-slug-godot/web/pawn_slug_shell.html', import.meta.url), 'utf8',
);
assert.match(template, /id="boot-error" role="alert" hidden/);
const html = template
  .replaceAll('$GODOT_PROJECT_NAME', 'Pawn Action')
  .replace('$GODOT_HEAD_INCLUDE', '')
  .replace('<script src="$GODOT_URL"></script>', '')
  .replace('$GODOT_CONFIG', '{}');

const browser = await chromium.launch({ headless: true });
async function preparePage(context, path, fail = true) {
  const page = await context.newPage();
  await page.addInitScript((shouldFail) => {
    window.__pawnActionBootEvents = [];
    window.addEventListener('message', (event) => {
      if (event.data?.source === 'pawn-slug-godot') {
        window.__pawnActionBootEvents.push(event.data.type);
      }
    });
    window.Engine = class {
      startGame() {
        return shouldFail
          ? Promise.reject(new Error('simulated Web engine boot failure'))
          : Promise.resolve();
      }
    };
  }, fail);
  let visits = 0;
  await page.route('**' + path, async (route) => {
    visits += 1;
    await route.fulfill({ status: 200, contentType: 'text/html', body: html });
  });
  await page.goto('http://127.0.0.1:4179' + path, { waitUntil: 'load' });
  return { page, visits: () => visits };
}

try {
  const desktop = await browser.newContext({ viewport: { width: 1280, height: 720 } });
  const { page, visits } = await preparePage(desktop, '/pawn-action-boot-error-probe');
  await page.waitForSelector('#boot-error:not([hidden])');
  await page.waitForFunction(() => window.__pawnActionBootEvents.includes('load-error'));
  const failure = await page.evaluate(() => ({
    errorVisible: document.getElementById('boot-error')?.hidden === false,
    accessible: document.getElementById('boot-error')?.getAttribute('role') === 'alert'
      && !document.getElementById('boot')?.hasAttribute('aria-hidden'),
    canvasDisabled: getComputedStyle(document.getElementById('canvas')).pointerEvents === 'none',
    errorText: document.getElementById('boot-error')?.textContent || '',
    events: window.__pawnActionBootEvents,
  }));
  assert.equal(failure.errorVisible, true);
  assert.equal(failure.accessible, true);
  assert.equal(failure.canvasDisabled, true);
  assert.match(failure.errorText, /No se ha podido iniciar Pawn Action/);
  assert.deepEqual(failure.events, ['load-error']);
  assert.equal(visits(), 1);
  await page.screenshot({ path: outputDir + '/web-boot-error-desktop.png' });

  // Explicit keyboard activation reloads the *failed* shell; no automatic reload.
  await page.getByRole('button', { name: 'Reintentar' }).focus();
  await Promise.all([page.waitForEvent('load'), page.keyboard.press('Enter')]);
  assert.equal(visits(), 2);
  await desktop.close();

  const landscape = await browser.newContext({
    viewport: { width: 915, height: 412 }, isMobile: true, hasTouch: true,
  });
  const mobile = (await preparePage(landscape, '/pawn-action-boot-error-landscape')).page;
  await mobile.waitForSelector('#boot-error:not([hidden])');
  const bounds = await mobile.getByRole('button', { name: 'Reintentar' }).boundingBox();
  const mobileState = await mobile.evaluate(() => ({
    overflow: document.documentElement.scrollWidth > innerWidth,
    width: innerWidth, height: innerHeight,
  }));
  assert.equal(mobileState.overflow, false);
  assert.ok(bounds && bounds.x >= 0 && bounds.y >= 0);
  assert.ok(bounds.x + bounds.width <= mobileState.width);
  assert.ok(bounds.y + bounds.height <= mobileState.height);
  await mobile.screenshot({ path: outputDir + '/web-boot-error-landscape.png' });
  await landscape.close();

  const success = await browser.newContext({ viewport: { width: 1280, height: 720 } });
  const good = (await preparePage(success, '/pawn-action-boot-success-probe', false)).page;
  await good.evaluate(() => window.__pawnSlugGodotVisualReady());
  const status = await good.evaluate(() => ({
    ready: document.getElementById('canvas')?.classList.contains('is-ready') === true,
    errorHidden: document.getElementById('boot-error')?.hidden === true,
    bridgeErrors: window.__pawnActionBootEvents.filter((x) => x === 'load-error').length,
  }));
  assert.deepEqual(status, { ready: true, errorHidden: true, bridgeErrors: 0 });
  await success.close();
  // A real navigation Server-Timing header identifies the loaded release.
  // Simulate the authenticated delivery response changing independently.
  const updates = await browser.newContext({ viewport: { width: 1280, height: 720 } });
  const updatePage = await updates.newPage();
  const first = '1111111111111111';
  const next = '2222222222222222';
  let served = first, current = next, navigations = 0, authorized = false, renewals = 0;
  await updatePage.addInitScript(() => {
    window.Engine = class { startGame() { return Promise.resolve(); } };
  });
  await updatePage.route('**/_shadowops/session-refresh.js', route => route.fulfill({
    status: 200, contentType: 'text/javascript',
    body: "window.__pawnActionRefreshSession=async()=>{await fetch('/test-renew',{method:'POST'});return 'ready';};",
  }));
  await updatePage.route('**/test-renew', route => {
    renewals++; authorized = true;
    return route.fulfill({status: 204});
  });
  await updatePage.route('**/pawn-action-release-probe', async route => {
    if (route.request().method() === 'HEAD') {
      return authorized
        ? route.fulfill({status: 200, headers: {'X-Pawn-Action-Release': current}})
        : route.fulfill({status: 401});
    }
    navigations++;
    return route.fulfill({status: 200, contentType: 'text/html', body: html,
      headers: {'Server-Timing': 'pawn-release;desc="' + served + '"'}});
  });
  await updatePage.goto('http://127.0.0.1:4179/pawn-action-release-probe');
  await updatePage.evaluate(() => window.__pawnSlugGodotVisualReady());
  await updatePage.waitForSelector('#release-notice:not([hidden])');
  assert.equal(navigations, 1, 'never reload automatically');
  assert.equal(renewals, 1, 'renew the expired host session exactly once');
  await updatePage.screenshot({path: outputDir + '/web-release-update.png'});
  await updatePage.getByRole('button', {name:'Más tarde'}).click();
  assert.equal(await updatePage.locator('#release-notice').isHidden(), true);
  assert.equal(navigations, 1);
  // New navigation of the old build, then a deliberate update.
  await updatePage.reload();
  await updatePage.evaluate(() => window.__pawnSlugGodotVisualReady());
  await updatePage.waitForSelector('#release-notice:not([hidden])');
  served = next;
  await Promise.all([updatePage.waitForEvent('load'),
    updatePage.getByRole('button', {name:'Actualizar', exact:true}).click()]);
  assert.equal(navigations, 3);
  const check = updatePage.waitForResponse(response => response.request().method() === 'HEAD');
  await updatePage.evaluate(() => window.__pawnSlugGodotVisualReady());
  await check;
  assert.equal(await updatePage.locator('#release-notice').isHidden(), true);
  await updates.close();

  // Test time-dependent presence logic in a separate VM, not by replacing
  // Chromium Performance (which Playwright uses for its own deadlines).
  const presenceCode=template.slice(template.indexOf('      // Staging-only, coarse game presence'),
    template.indexOf('      document.getElementById("release-update")'));
  const canonical='https://staging.pawnaction.shadowops.dpdns.org';
  function presenceFixture(origin,release=first) {
    const calls=[]; let now=0,hidden=false,blocked=false,pulse;
    const context={window:{location:{origin},__pawnSlugPortraitBlocked:()=>blocked,
      setInterval:(fn,delay)=>{assert.equal(delay,30000);pulse=fn;},addEventListener(){}},
      document:{get hidden(){return hidden;},addEventListener(){}},bootFailed:false,
      releasePattern:/^[a-f0-9]{16}$/,loadedRelease:release,performance:{now:()=>now},queueMicrotask,AbortSignal,
      fetch:async(url,init)=>{calls.push([url,init]);return {status:401,ok:false};}};
    runInNewContext(presenceCode+'\nthis.phase=setPresencePhase;',context);
    return {calls,phase:context.phase,advance:n=>{now+=n;},hidden:v=>{hidden=v;},
      blocked:v=>{blocked=v;},pulse:async()=>pulse?.()};
  }
  const drain=()=>new Promise(setImmediate);
  const fixture=presenceFixture(canonical);
  assert.deepEqual(fixture.calls,[]);
  fixture.phase('lobby');await drain();
  assert.equal(fixture.calls.length,1);
  assert.deepEqual(JSON.parse(fixture.calls[0][1].body),{phase:'lobby'});
  fixture.phase('playing');await drain();assert.equal(fixture.calls.length,1);
  fixture.advance(31000);await fixture.pulse();
  assert.deepEqual(JSON.parse(fixture.calls[1][1].body),{phase:'playing'});
  fixture.hidden(true);fixture.advance(61000);await fixture.pulse();assert.equal(fixture.calls.length,2);
  fixture.hidden(false);fixture.blocked(true);await fixture.pulse();assert.equal(fixture.calls.length,2);
  fixture.blocked(false);fixture.phase('results');await drain();
  assert.deepEqual(JSON.parse(fixture.calls[2][1].body),{phase:'results'});
  fixture.advance(31000);fixture.phase('playing');fixture.phase('');await drain();assert.equal(fixture.calls.length,3);
  for(const other of [presenceFixture('https://pawn-action-staging.pages.dev'),presenceFixture('https://pawnaction.shadowops.dpdns.org'),presenceFixture(canonical,'invalid')]){
    other.phase('lobby');await drain();assert.equal(other.calls.length,0);
  }
  // Real browser integration, actual navigation-derived release and initial
  // Godot bridge event. No mocked performance or artificial visibility.
  const presence = await browser.newContext({viewport:{width:1280,height:720}});
  const presencePage = await presence.newPage();const phases=[];
  let presenceNavigations=0, authRefreshes=0;
  await presencePage.addInitScript(()=>{window.Engine=class{startGame(){return Promise.resolve()}}});
  await presencePage.route('**/*',route=>{
    const req=route.request();
    if(req.url()===canonical+'/api/pawn-action/presence'){
      assert.equal(req.method(),'POST');
      const body=req.postDataJSON();assert.deepEqual(Object.keys(body),['phase']);phases.push(body.phase);
      return route.fulfill({status:401});
    }
    if(req.url().includes('session-refresh')){authRefreshes++;return route.abort();}
    if(req.url()===canonical+'/'){
      if(req.method()==='HEAD')return route.fulfill({status:200,headers:{'X-Pawn-Action-Release':first}});
      presenceNavigations++;
      return route.fulfill({status:200,contentType:'text/html',body:html,
        headers:{'Server-Timing':'pawn-release;desc="'+first+'"','Timing-Allow-Origin':canonical}});
    }
    return route.abort();
  });
  await presencePage.goto(canonical+'/',{timeout:10000});
  await presencePage.bringToFront();
  await presencePage.waitForFunction(()=>window.pawnActionBridge,null,{timeout:10000});
  assert.equal(await presencePage.evaluate(()=>performance.getEntriesByType('navigation')[0]
    ?.serverTiming?.find(metric=>metric.name==='pawn-release')?.description),first,
    'fixture must preserve actual navigation release evidence');
  assert.equal(await presencePage.evaluate(()=>document.hidden),false);
  assert.deepEqual(phases,[]);
  await Promise.all([
    presencePage.waitForResponse(response=>response.url().endsWith('/api/pawn-action/presence'),{timeout:10000}),
    presencePage.evaluate(()=>window.pawnActionBridge.notifyParent('menu-ready')),
  ]);
  assert.deepEqual(phases,['lobby']);
  assert.equal(presenceNavigations,1);
  assert.equal(authRefreshes,0,'telemetry rejection must not renew authentication');
  await presence.close();

  console.log('OK Pawn Action Web boot failure UI: desktop, landscape, keyboard retry, successful startup');
} finally {
  await browser.close();
}
