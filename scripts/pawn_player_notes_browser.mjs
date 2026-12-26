import {chromium} from '../e2e/node_modules/playwright/index.mjs';
import {readFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
import {stamp} from './stamp_pawn_player_notes.mjs';

const origin='https://staging.pawnaction.shadowops.dpdns.org';
const loaded='a'.repeat(16),next='b'.repeat(16),sha='c'.repeat(40);
const known={id:'known',kind:'fix',text:'Ya instalado.'};
const entries=[{id:'one',kind:'new',text:'Nuevo escenario.'},{id:'two',kind:'improvement',text:'Menús más claros.'},{id:'three',kind:'fix',text:'Corrección visual.'},{id:'four',kind:'fix',text:'Mejora extra.'},known];
const bytes=Buffer.from(JSON.stringify({schema:1,source_sha:sha,entries}));
const html=await readFile(new URL('../games/pawn-slug-godot/web/pawn_slug_shell.html',import.meta.url),'utf8');
const source=await readFile(new URL('./pawn_player_notes.mjs',import.meta.url),'utf8');
const fixture=stamp(html,source,sha,[known]).html.replaceAll('$GODOT_PROJECT_NAME','Pawn test')
 .replace('$GODOT_HEAD_INCLUDE','').replace('$GODOT_URL','/engine.js').replace('$GODOT_CONFIG','{}');
const browser=await chromium.launch({headless:true});
try{
 for(const viewport of [{width:1280,height:800},{width:730,height:280}]){
  for(const unavailable of [false,true]){
   const page=await browser.newPage({viewport});
   const errors=[];page.on('pageerror',e=>errors.push(String(e)));
   await page.route('**/*',async route=>{
    const url=new URL(route.request().url());if(url.origin!==origin)return route.abort();
    if(url.pathname==='/index.html'){
     if(route.request().method()==='HEAD')return route.fulfill({status:200,headers:{'X-Pawn-Action-Release':next}});
     return route.fulfill({contentType:'text/html; charset=utf-8',headers:{'Server-Timing':'pawn-release;desc="'+loaded+'"'},body:fixture});
    }
    if(url.pathname==='/engine.js')return route.fulfill({contentType:'text/javascript',body:'class Engine{startGame(){window.__pawnSlugGodotVisualReady();return Promise.resolve();}}'});
    if(url.pathname==='/release-notes.json')return route.fulfill({status:unavailable?404:200,
     contentType:'application/json',headers:{'X-Pawn-Action-Release':next,'X-ShadowOps-Source-Sha':sha,
     'X-ShadowOps-Notes-Sha256':createHash('sha256').update(bytes).digest('hex'),'X-ShadowOps-Notes-Bytes':String(bytes.length)},body:unavailable?'{}':bytes});
    return route.abort();
   });
   await page.goto(origin+'/index.html');
   const notice=page.locator('#release-notice'),update=notice.getByRole('button',{name:'Actualizar'});
   await notice.waitFor({state:'visible'});
   if(unavailable){
    assert.equal(await notice.getByText('Novedades',{exact:true}).isVisible(),false);
   }else{
    await notice.getByText('Nuevo escenario.',{exact:true}).waitFor({state:'visible'});
    assert.equal(await notice.getByText('Ya instalado.',{exact:true}).count(),0);
    await notice.getByText('Más novedades',{exact:true}).click();
    assert.equal(await notice.getByText('Mejora extra.',{exact:true}).isVisible(),true);
   }
   const box=await update.boundingBox();assert.ok(box&&box.y+box.height<=viewport.height&&box.x+box.width<=viewport.width);
   const started=await page.evaluate(()=>performance.timeOrigin);
   await notice.getByRole('button',{name:'Más tarde'}).click();await notice.waitFor({state:'hidden'});
   assert.equal(await page.evaluate(()=>performance.timeOrigin),started);
   assert.deepEqual(errors,[]);await page.close();
  }
 }
 console.log('PAWN_PLAYER_NOTES_BROWSER_OK desktop landscape fallback');
}finally{await browser.close();}
