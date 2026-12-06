const { JSDOM } = require('jsdom'); const fs = require('fs'); const { webcrypto } = require('crypto');
const dom = new JSDOM(fs.readFileSync('/home/claude/lifeos-web/index.html','utf8'), { runScripts:'dangerously', beforeParse(w){ w.ResizeObserver=class{observe(){}}; w.scrollTo=()=>{}; Object.defineProperty(w,'crypto',{value:webcrypto}); w.TextEncoder=TextEncoder; w.TextDecoder=TextDecoder; w.DecompressionStream=DecompressionStream; w.Response=Response; w.Blob=Blob; }});
(async()=>{ await new Promise(r=>setTimeout(r,50)); const L=dom.window.__lifeos;
 const data=new Uint8Array(fs.readFileSync('/home/claude/webtest/android.lifeos'));
 const k=await L.deriveKey('pass-1234', data.slice(7,23));
 const plain=new Uint8Array(await webcrypto.subtle.decrypt({name:'AES-GCM',iv:data.slice(23,35)},k,data.slice(35)));
 const f=await L.unzip(plain); const j=JSON.parse(new TextDecoder().decode(f['data.json']));
 console.log('android→web:', j.journal[0].text, '|', j.tasks[0].title);
 // web→android
 const salt=webcrypto.getRandomValues(new Uint8Array(16)), iv=webcrypto.getRandomValues(new Uint8Array(12));
 const z=L.zipOne('data.json', new TextEncoder().encode(JSON.stringify({format:1,journal:[{id:1,date:'2026-12-06',text:'Из веба',createdAt:1}]})));
 const ct=new Uint8Array(await webcrypto.subtle.encrypt({name:'AES-GCM',iv},await L.deriveKey('pass-9876',salt),z));
 const out=Buffer.concat([Buffer.from('LIFEOS1'),salt,iv,ct]); fs.writeFileSync('/home/claude/webtest/web.lifeos',out); console.log('web backup written');
})().catch(e=>{console.error('FAIL',e);process.exit(1)});
