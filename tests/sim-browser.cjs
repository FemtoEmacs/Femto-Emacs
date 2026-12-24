// Development only (playwright, Chrome), as tests/chezweb-*.cjs.
// Deterministic simulation testing of the browser editor (24 December 2026):
// the random walks of tests/sim-editor.sh, through Chrome's real key events
// and its real file system (the origin's private storage, a folder granted
// as ~/docs).  One seed decides everything:
//
//   keys      typed text (Latin, Greek, Korean, Chinese, emoji, combining
//             accents) and commands, as key presses; C-x C-s often; normal
//             mode (C-]) and its keys, C-o, C-x b, M-%, C-c C-c, C-s C-y
//   the disk  the File System Access calls that save fail now and then:
//             createWritable (a full disk), write, close
//   another   between keys, another program adds a line to the file or
//   program   rewrites it
//
// At every checkpoint (every 40 keys) and after every save the editor is
// asked, through compiled Scheme, for its buffer, and these must hold:
//
//   unchanged  a buffer not modified has the file's text (or the text the
//              other program left, which the editor has not read)
//   save       after C-x C-s the file has the new text, or, when the save
//              failed, the old one; never a mixture; a save that wrote
//              clears the modified mark, one that failed keeps it
//   asked      a save never writes over the other program's text (the
//              browser refuses: "changed on disk since this tab read it")
//   undo       at a checkpoint, undo back to the previous checkpoint gives
//              its text, byte for byte, and redo the text before the undo
//
// Every walk runs twice in fresh browser contexts; the two traces must be
// the same.
//
//   node tests/sim-browser.cjs [--seed S] [--walks N] [--keys K]
const {chromium}=require('playwright');
const http=require('http'),fs=require('fs'),path=require('path');
const root=path.resolve(__dirname,'..');
const arg=(n,d)=>{const i=process.argv.indexOf('--'+n);return i>0?Number(process.argv[i+1]):d;};
const seed0=arg('seed',1),walks=arg('walks',4),nkeys=arg('keys',200);
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
const MASK=(1n<<64n)-1n;
function rng(seed){let s=BigInt(seed)&MASK;return ()=>{s=(s+0x9e3779b97f4a7c15n)&MASK;let z=s;z=((z^(z>>30n))*0xbf58476d1ce4e5b9n)&MASK;z=((z^(z>>27n))*0x94d049bb133111ebn)&MASK;return Number((z^(z>>31n))&0xffffffffn)/4294967296;};}

const texts=['Olá, mundo.','αβγ δεζ','가나다 한국어','中文 字符','🙂 🌍 emoji','e\u0301 n\u0303 accents','plain ascii line','(paren (pairs) [and])'];
const typed=['a','z',' ','α','ω','가','힣','中','文','🙂','\u0301','(',')'];
const commands=[['Control+f'],['Control+b'],['Control+n'],['Control+p'],['Control+a'],['Control+e'],
 ['Escape','f'],['Escape','b'],['Escape','Shift+Comma'],['Escape','Shift+Period'],['Control+d'],['Backspace'],
 ['Control+k'],['Control+Space'],['Control+w'],['Escape','w'],['Control+y'],['Control+Slash'],['Enter'],['Tab'],
 ['Control+x','2'],['Control+x','3'],['Control+x','o'],['Control+x','1'],['Control+g'],
 ['Control+u','Control+Space'],['Control+x','Control+s'],['Control+x','Control+s'],
 ['Control+BracketRight'],['j'],['k'],['x'],['u'],['Shift+4'],['Control+o'],
 ['Control+x','b','Enter'],['Escape','Shift+5','a','Enter','z','Enter','Shift+1'],['Control+c','Control+c'],
 ['Control+s','a','Control+y','Enter']];

const server=http.createServer((q,r)=>{if(q.url==='/session'){r.end('Start buffer\n');return;}if(q.url==='/name'){r.end('start.md');return;}let name=q.url==='/'?'Chezweb.html':q.url.slice(1);if(!['Chezweb.html','build/chezweb.js','build/chezweb.wasm'].includes(name)){r.writeHead(404);r.end();return;}r.setHeader('Content-Type',name.endsWith('.wasm')?'application/wasm':name.endsWith('.js')?'text/javascript':'text/html');r.end(fs.readFileSync(path.join(root,name)));});

// the page: ~/docs is a folder of the origin's private storage, and the
// calls that save fail as the seed says (not while the harness itself
// reads or writes the file: simBypass)
function pageSetup(seed){
 window.showDirectoryPicker=async()=>(await navigator.storage.getDirectory()).getDirectoryHandle('docs');
 const MASK=(1n<<64n)-1n;let s=BigInt(seed)&MASK;
 const next=()=>{s=(s+0x9e3779b97f4a7c15n)&MASK;let z=s;z=((z^(z>>30n))*0xbf58476d1ce4e5b9n)&MASK;z=((z^(z>>27n))*0x94d049bb133111ebn)&MASK;return Number((z^(z>>31n))&0xffffffffn)/4294967296;};
 window.simLog=[];window.simBypass=false;
 const P=FileSystemFileHandle.prototype,W=FileSystemWritableFileStream.prototype;
 const cw=P.createWritable,wr=W.write,cl=W.close;
 const fail=what=>{if(window.simBypass)return false;if(next()<0.12){window.simLog.push('fault '+what);return true;}return false;};
 P.createWritable=async function(...a){if(fail('createWritable'))throw new DOMException('simulated: the disk is full','QuotaExceededError');return cw.apply(this,a);};
 W.write=async function(...a){if(fail('write'))throw new DOMException('simulated: the write failed','QuotaExceededError');return wr.apply(this,a);};
 W.close=async function(...a){if(fail('close')){try{await this.abort();}catch(_){}throw new DOMException('simulated: the close failed','InvalidStateError');}return cl.apply(this,a);};
}

async function walk(browser,home,seed,keys){
 const trace=[],next=rng(seed);
 const ctx=await browser.newContext();
 await ctx.addInitScript(pageSetup,seed);
 const p=await ctx.newPage(),errors=[];p.on('pageerror',e=>errors.push(e.message));
 const wait=s=>p.waitForFunction(s=>document.getElementById('screen-text').textContent.includes(s),s,{timeout:30000});
 const file=op=>p.evaluate(async op=>{window.simBypass=true;try{
  const d=await (await navigator.storage.getDirectory()).getDirectoryHandle('docs',{create:true});
  const h=await d.getFileHandle('t.md',{create:true});
  if(op.write!==undefined){const w=await h.createWritable();await w.write(op.write);await w.close();return null;}
  return await (await h.getFile()).text();}finally{window.simBypass=false;}},op);
 let probes=0;
 const probe=async(extra)=>{
  const n=++probes,out='/tmp/sim-probe-'+n;
  const code=extra||'(list (buffer-filename) (buffer-modified-p) (buffer-string))';
  await p.evaluate(([out,code])=>Module.browsered.queueScheme('(call-with-output-file "'+out+'" (lambda (o) (write '+code+' o)))'),[out,code]);
  for(let i=0;i<600;i++){
   const s=await p.evaluate(out=>{try{return FS.readFile(out,{encoding:'utf8'});}catch(_){return null;}},out);
   if(s)return s;await sleep(25);}
  throw Error('the editor did not answer probe '+n);
 };
 // the probe's answer: (FILENAME MODIFIED TEXT), read back from Scheme's
 // written form
 const parse=s=>{const m=/^\("((?:[^"\\]|\\.)*)" (#t|#f) "((?:[^"\\]|\\.)*)"\)$/s.exec(s);
  if(!m)return null;const un=t=>t.replace(/\\(.)/gs,(_,c)=>c==='n'?'\n':c==='t'?'\t':c);
  return {name:un(m[1]),modified:m[2]==='#t',text:un(m[3])};};
 const fail=why=>{throw Object.assign(Error(why),{trace});};

 const original=texts.map((_,i)=>texts[Math.floor(next()*texts.length)]+' '+texts[i]).join('\n')+'\n';
 await p.goto(home);await wait('Start buffer');
 await file({write:original});
 for(const k of ['Control+x','Control+f'])await p.keyboard.press(k);await wait('Find');
 await p.keyboard.press('Control+a');await p.keyboard.press('Control+k');
 await p.keyboard.insertText('~/doc');await p.keyboard.press('Tab');await wait('~/docs/');
 await p.keyboard.insertText('t.md');await p.keyboard.press('Enter');
 await wait('plain ascii');
 let disk=original,foreign=null,base=null;
 const check=async(why)=>{
  for(const k of ['Control+g','Control+g'])await p.keyboard.press(k);
  const st=parse(await probe());if(!st)fail(why+': the probe did not parse');
  const now=await file({});
  trace.push([why,st.modified,st.text.length,now.length]);
  if(!st.name.endsWith('/docs/t.md'))return st;              // another buffer is current
  if(!st.modified&&st.text!==now&&now!==foreign)fail(why+': not modified, but the file has another text');
  return {...st,now};
 };
 for(let i=0;i<keys;i++){
  if(next()<0.006){                                         // another program
   const text=next()<0.5?disk+'a line from another program\n':'rewritten by another program '+i+'\n';
   await file({write:text});disk=foreign=text;trace.push(['other program',text.length]);
  }
  if(next()<0.45){const t=typed[Math.floor(next()*typed.length)];await p.keyboard.insertText(t);trace.push(['type',t]);continue;}
  const c=commands[Math.floor(next()*commands.length)];
  for(const k of c)await p.keyboard.press(k);
  trace.push(['keys',c.join(' ')]);
  if(c[1]==='Control+s'){
   const before=disk,st=await check('save '+i);
   if(st.now!==undefined){
    if(st.now!==before&&st.now!==st.text)fail('save '+i+': the file is neither the old text nor the new');
    if(st.now===st.text&&st.now!==before&&before===foreign&&foreign!==null)fail('save '+i+': wrote over the other program\'s text');
    if(st.now===st.text&&st.now!==before)foreign=null;
    disk=st.now;
   }
  }
  if(i%40===39){
   const st=await check('checkpoint '+i);
   if(st.now!==undefined){
    // undo back to the previous checkpoint and redo, in the editor
    const u=await probe('(let* ((h (current-history)) (n (if h (length (undo-history-done h)) 0))) (let loop ((k 0)) (when (< k n) (undo) (loop (+ k 1)))) (let ((back (buffer-string))) (let loop ((k 0)) (when (< k n) (redo) (loop (+ k 1)))) (let ((again (buffer-string))) (discard-undo-history) (list back again))))');
    const m=/^\("((?:[^"\\]|\\.)*)" "((?:[^"\\]|\\.)*)"\)$/s.exec(u);
    if(!m)fail('checkpoint '+i+': the undo probe did not parse');
    const un=t=>t.replace(/\\(.)/gs,(_,c)=>c==='n'?'\n':c==='t'?'\t':c);
    if(base!==null&&un(m[1])!==base)fail('checkpoint '+i+': undo did not give back the text of the previous checkpoint');
    if(un(m[2])!==st.text)fail('checkpoint '+i+': redo did not give back the text');
    base=st.text;trace.push(['undo ok']);
   }
  }
 }
 trace.push(['faults',...await p.evaluate(()=>window.simLog)]);
 if(errors.length)fail('page errors: '+errors.join('; '));
 await ctx.close();
 return trace;
}

(async()=>{
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const home='http://127.0.0.1:'+server.address().port+'/';
 const browser=await chromium.launch({channel:'chrome',headless:true});
 try{
  for(let w=0;w<walks;w++){
   const seed=seed0+w;let a,b;
   try{a=await walk(browser,home,seed,nkeys);b=await walk(browser,home,seed,nkeys);}
   catch(e){console.log('FAIL walk seed '+seed+': '+e.message);
    if(e.trace)console.log('  the last steps: '+JSON.stringify(e.trace.slice(-12)));
    console.log('replay: node tests/sim-browser.cjs --seed '+seed+' --walks 1 --keys '+nkeys);process.exitCode=1;return;}
   if(JSON.stringify(a)!==JSON.stringify(b)){console.log('FAIL walk seed '+seed+': not deterministic: the two runs differ');process.exitCode=1;return;}
   const count=k=>a.filter(s=>s[0].startsWith(k)).length,faults=a[a.length-1].length-1;
   console.log('ok   walk seed '+seed+': '+nkeys+' keys, '+count('save')+' saves, '+faults+' faults of the disk, '+count('other program')+' changes by another program, '+count('undo ok')+' checkpoints; twice, the same trace');
  }
  console.log('PASS sim-browser: '+walks+' simulated walks in Chrome, deterministic');
 }finally{await browser.close();server.close();}
})();
