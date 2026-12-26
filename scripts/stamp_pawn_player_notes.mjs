import {readFile,writeFile} from 'node:fs/promises';
import {resolve,dirname,join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {validatePawnNotes} from './pawn_player_notes.mjs';
const fallback='const readPlayerNotes = async () => []; // PAWN_PLAYER_NOTES_HELPER';
const knownMarker='const knownPlayerNotes = []; // PAWN_PLAYER_NOTES_IDS';
export function stamp(html,source,sha,entries){
 if(!validatePawnNotes({schema:1,source_sha:sha,entries},sha)||
    /<\/script/i.test(source)||html.split(fallback).length!==2||html.split(knownMarker).length!==2)throw Error('Invalid player notes stamp');
 const data=JSON.stringify({schema:1,source_sha:sha,entries})+'\n';
 if(Buffer.byteLength(data)>4096)throw Error('Player notes too large');
 return {html:html.replace(fallback,()=>source.replace(/^export /gm,''))
                 .replace(knownMarker,()=> 'const knownPlayerNotes = '+JSON.stringify(entries.map(x=>x.id))+';'),data};
}
if(process.argv[1]&&pathToFileURL(process.argv[1]).href===import.meta.url){
 const [, , file,sha]=process.argv;
 if(!file)throw Error('HTML path required');
 const path=resolve(file);
 const source=await readFile(new URL('./pawn_player_notes.mjs',import.meta.url),'utf8');
 const entries=JSON.parse(await readFile(new URL('../games/pawn-slug-godot/web/player-release-journal.json',import.meta.url),'utf8'));
 const result=stamp(await readFile(path,'utf8'),source,sha,entries);
 await writeFile(path,result.html);
 await writeFile(join(dirname(path),'release-notes.json'),result.data,{flag:'wx'});
 console.log('PAWN_PLAYER_NOTES_READY',entries.length);
}
