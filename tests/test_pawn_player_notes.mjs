import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {readPlayerNotes,validatePawnNotes} from '../scripts/pawn_player_notes.mjs';
import {stamp} from '../scripts/stamp_pawn_player_notes.mjs';
const sha='a'.repeat(40),release='b'.repeat(16);
const a={id:'known',kind:'fix',text:'Ya instalado.'},b={id:'new',kind:'improvement',text:'Menús más claros.'};
const doc={schema:1,source_sha:sha,entries:[b,a]};
function response(value=doc,other={}){
 const bytes=Buffer.from(JSON.stringify(value));
 return new Response(bytes,{headers:{
  'Content-Type':'application/json; charset=utf-8','X-Pawn-Action-Release':release,
  'X-ShadowOps-Source-Sha':sha,'X-ShadowOps-Notes-Sha256':createHash('sha256').update(bytes).digest('hex'),
  'X-ShadowOps-Notes-Bytes':String(bytes.length),...other}});
}
test('notes exact protected HEAD release and immutable digest, baseline IDs filtered',async()=>{
 assert.deepEqual(await readPlayerNotes(release,['known'],async(url,init)=>{
  assert.equal(url,'/release-notes.json');assert.equal(init.cache,'no-store');assert.equal(init.credentials,'same-origin');return response();
 }),[b]);
 for(const value of [response(doc,{'X-Pawn-Action-Release':'c'.repeat(16)}),
  response(doc,{'X-ShadowOps-Notes-Sha256':'f'.repeat(64)}),
  response({...doc,source_sha:'c'.repeat(40)}),response(doc,{'X-ShadowOps-Notes-Bytes':'4097'}),
  new Response('',{status:404}),new Response('',{status:401})]){
  assert.deepEqual(await readPlayerNotes(release,[],async()=>value),[]);
 }
 assert.equal(validatePawnNotes({...doc,entries:[a,a]},sha),null);
 assert.equal(validatePawnNotes({...doc,entries:[{...a,text:'<script>'}]},sha),null);
});
test('stamp exact shell and common journal; never insert untrusted executable text',async()=>{
 const html=await readFile(new URL('../games/pawn-slug-godot/web/pawn_slug_shell.html',import.meta.url),'utf8');
 const source=await readFile(new URL('../scripts/pawn_player_notes.mjs',import.meta.url),'utf8');
 const stamped=stamp(html,source,sha,[a,b]);
 assert.match(stamped.html,/const knownPlayerNotes = \["known","new"\]/);
 assert.deepEqual(JSON.parse(stamped.data),{schema:1,source_sha:sha,entries:[a,b]});
 assert.throws(()=>stamp(stamped.html,source,sha,[a]));
 assert.throws(()=>stamp(html,source,sha,[{...a,text:'</script>'}]));
});
