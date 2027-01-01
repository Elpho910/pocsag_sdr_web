const fs = require('node:fs'), vm = require('node:vm'), assert = require('node:assert/strict');
const html = fs.readFileSync(process.argv[2] || 'web/index.html','utf8');
const source = html.slice(html.indexOf('const tailLimit'),html.indexOf('saveBtn.addEventListener'));
let tag='original';
let file=Buffer.alloc(0), rendered='', badge='', calls=0, mode='', sizes=[];
async function fetch(url,{headers}) {
  if (url.includes('health')) return Response.json({updated_at:1,status:'live'});
  calls++;
  if(mode==='fail') return new Response('',{status:503});
  if(mode==='ignore') return new Response('',{headers:{'Content-Length':9999999}});
  const [,a,b]=/bytes=(\d*)-(\d+)/.exec(headers.Range);
  let i=a?Number(a):Math.max(0,file.length-Number(b));
  let end=a?Math.min(file.length,Number(b)+1):file.length;
  if(i>=file.length) return new Response('',{status:416,headers:{'Content-Range':'bytes */'+file.length}});
  sizes.push(end-i);
  return new Response(file.subarray(i,end),{status:206,headers:{ETag:tag,'Content-Length':end-i,'Content-Range':`bytes ${i}-${end-1}/${file.length}`}});
}
const app=vm.runInNewContext("let last='';"+source+';({refreshLog,refreshHealth})',
 {fetch,AbortSignal,TextDecoder,logEl:{scrollTop:0},statusEl:{},healthEl:{},
  renderLines:t=>rendered=t,setBadge:(_,s)=>badge=s,updateToLatestButton(){}});
(async()=>{
 const poll=app.refreshLog;
 await poll();assert.equal(badge,'connected');
 file=Buffer.from('synthetic message\n'.repeat(2400000));
 await poll();assert.equal(rendered.split('\n').length,400);
 assert.equal(sizes.at(-1),262144);
 const before=calls;await Promise.all([poll(),poll()]);assert.equal(calls-before,1);
 assert.equal(sizes.at(-1),128);
 const text=Buffer.from('test ✓\n');
 file=Buffer.concat([file,text.subarray(0,6)]);await poll();assert(!rendered.includes('test'));
 file=Buffer.concat([file,text.subarray(6)]);await poll();assert(rendered.endsWith('test ✓'));
 file=Buffer.alloc(0);await poll();assert(rendered.endsWith('test ✓'));
 file=Buffer.from('next\n');await poll();assert(rendered.endsWith('test ✓\nnext'));
 file=Buffer.from('a\n');await poll();assert(rendered.endsWith('next\na'));
 file=Buffer.from('new\n'.repeat(90000));await poll();assert.equal(rendered.split('\n').length,400);
 file=Buffer.from('before\n'+'line\n'.repeat(60));await poll();
 tag='replacement';file=Buffer.from('after!\n'+'line\n'.repeat(60));await poll();
 assert(rendered.startsWith('after!'));
 assert(sizes.every(n=>n<=262144));
 for(mode of ['fail','ignore']) {await poll();assert.equal(badge,'error')}
 await app.refreshHealth();assert.equal(badge,'health: stale');
 console.log('Range, resume, UTF-8, rollover, failures, health OK');
})().catch(e=>{console.error(e);process.exitCode=1});
