// Optional notes metadata is never an authority for update or session state.
const notesSHA=/^[a-f0-9]{40}$/;
const notesId=/^[a-z0-9][a-z0-9-]{0,63}$/;
const notesKinds=new Set(['new','improvement','fix']);
const notesKeys=(v,k)=>v&&typeof v==='object'&&!Array.isArray(v)&&Object.keys(v).length===k.length&&k.every(x=>Object.hasOwn(v,x));
export function validatePawnNotes(value,sha){
 if(!notesSHA.test(sha)||!notesKeys(value,['schema','source_sha','entries'])||value.schema!==1||value.source_sha!==sha||
    !Array.isArray(value.entries)||value.entries.length>12)return null;
 const seen=new Set();
 for(const row of value.entries){
  if(!notesKeys(row,['id','kind','text'])||typeof row.id!=='string'||!notesId.test(row.id)||seen.has(row.id)||!notesKinds.has(row.kind)||
     typeof row.text!=='string'||row.text!==row.text.trim()||Array.from(row.text).length<1||Array.from(row.text).length>160||
     /[<>\p{C}]/u.test(row.text)||row.text.includes('://'))return null;
  seen.add(row.id);
 }
 return value.entries;
}

export async function readPlayerNotes(expectedRelease,known,request=fetch){
 try{
  if(!/^[a-f0-9]{16}$/.test(expectedRelease))return [];
  const response=await request('/release-notes.json',{cache:'no-store',credentials:'same-origin',redirect:'error',signal:AbortSignal.timeout(3000)});
  if(!response.ok||response.headers.get('X-Pawn-Action-Release')!==expectedRelease||
     response.headers.get('content-type')?.split(';')[0].trim().toLowerCase()!=='application/json')return [];
  const sha=response.headers.get('X-ShadowOps-Source-Sha'),hash=response.headers.get('X-ShadowOps-Notes-Sha256');
  const bytes=response.headers.get('X-ShadowOps-Notes-Bytes');
  if(!notesSHA.test(sha||'')||!/^[a-f0-9]{64}$/.test(hash||'')||!/^\d{1,4}$/.test(bytes||'')||
     Number(bytes)<1||Number(bytes)>4096||!globalThis.crypto?.subtle||!response.body?.getReader)return [];
  const data=new Uint8Array(Number(bytes)),reader=response.body.getReader();
  let length=0;
  try{
   while(true){
    const {done,value}=await reader.read();
    if(done)break;
    if(!(value instanceof Uint8Array)||length+value.byteLength>data.length)return [];
    data.set(value,length);length+=value.byteLength;
   }
  }finally{await reader.cancel().catch(()=>{});}
  if(length!==data.length)return [];
  const digest=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',data)),b=>b.toString(16).padStart(2,'0')).join('');
  if(digest!==hash)return [];
  return (validatePawnNotes(JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(data)),sha)??[]).filter(row=>!known.includes(row.id));
 }catch{return [];}
}
