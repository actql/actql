// Same verified-script Inspector seam as the signed LIST_FILES guard probe.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {appendFileSync, readFileSync, realpathSync} from 'node:fs';
import {Session} from 'node:inspector';
import {basename, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';

const preflight = process.env.ACTQL_MIXED_PREFLIGHT === '1';
const firstSubmit = process.env.PACKED_FILE_HTTP_MODEL === '1' &&
  basename(process.argv[1] ?? '') === 'effect-run.mjs' && process.argv[2] === 'rce-submit';
if (preflight || firstSubmit) {
  const packedFile = realpathSync('node_modules/@actql/local-node/_build/js/release/build/client_values_host_abi/client_values_host_abi.js');
  const packed = readFileSync(packedFile, 'utf8');
  const sha = bytes => createHash('sha256').update(bytes).digest('hex');
  const digest = sha(packed);
  assert.equal(digest, '55ae35e7abe406c3b2b2aaa7ef901804332c39b2e6db4fd129f5b384e36c75fc');
  const trailer = /;export\{([\w$]+) as instantiate\};\s*$/u.exec(packed);
  assert(trailer);
  const vmDigest = sha('"use strict";(()=>{' + packed.slice(0, trailer.index) + ';return ' + trailer[1] + ';})()');
  const lines = packed.split('\n');
  const points = [
    [283, 822114, 'const r=pmw(o.occurrence', 'begin-model-source-admission', 'true'],
    [283, 822255, 'return new J8t(cq)', 'model-source-admission-refused', '[r?._0?.$tag]'],
    [283, 822437, 'if(va0(g,f,_,!1))', 'compare-selected-dag-membership', 'true'],
    [283, 822783, 'return new J8t(cq)', 'model-source-dag-membership-refused', 'true'],
    [283, 1400576, 'return new B5(cq)', 'model-source-custody-loan-refused', 'true'],
    [283, 780258, 'return cq', 'binding-stage', '[e,t]'],
    [283, 803569, 'return new SMe(dL(3,0))', 'duplicate-producer-model', '[s]'],
    [283, 803719, 'const h=g,w=zDP(a)', 'scope-selected', '[s,a]'],
    [283, 803791, 'const y=e.run;let M', 'funding-retained', '[s,a]'],
    [283, 803855, 'if(E.$tag===1)', 'unit-pin-result', '[s,E.$tag,E._0?.$tag]'],
    [190, 2642278, 'if(e.stopped)return new S1t(c5)', 'unit-pin-entered', 'true'],
  ].map(([line, column, anchor, name, expression]) => {
    // Account for the exact token positions in the supplied minified ABI.
    const start = lines[line].indexOf(anchor, Math.max(0,column-22));
    assert(start >= 0 && start <= column+22, name);
    return {line,column:start,anchor,name,expression};
  });
  const pinStart=points.at(-1).column;
  const pinGuards=[
    ['unit-tasks-incomplete','const p=o._0;return new S1t(p)','[t,o._0?.$tag]'],
    ['unit-wiring-missing','return new S1t(ua);{const $=d.ports','[t]'],
    ['unit-result-count-refused','return new S1t(kR);const m=new rCi','[t,b,_,i]'],
    ['unit-result-port-refused','const M=q._0;return new S1t(M)','[t,q._0?.$tag]'],
    ['unit-output-borrow-refused','const M=S._0;return new S1t(M)','[t,S._0?.$tag]'],
  ];
  for (const [name,anchor,expression] of pinGuards) {
    const column=lines[190].indexOf(anchor,pinStart);
    assert(column>=pinStart && column<pinStart+950,name);
    points.push({line:190,column,anchor,name,expression});
  }
  const session=new Session();
  const target=pathToFileURL(packedFile).href;
  const key='actql.test.mixed-2058.closed-guards';
  const names=new Set(points.map(point=>point.name));
  const attached=new Set();
  const observations=[];
  const valid=value=>value===undefined || (Number.isSafeInteger(value) && value>=0 && value<=1000000);
  Object.defineProperty(globalThis,Symbol.for(key),{value(name,fact) {
    if (!preflight && names.has(name) && observations.length<24 &&
        (typeof fact==='boolean' || Array.isArray(fact) && fact.length<=4 && fact.every(valid))) {
      observations.push({name,fact});
    }
  }});
  session.connect();
  session.on('Debugger.scriptParsed',({params})=>{
    if(params.url!==target)return;
    session.post('Debugger.getScriptSource',{scriptId:params.scriptId},(error,script)=>{
      if(error)return;
      const scriptSha=sha(script.scriptSource);
      if(scriptSha!==digest && scriptSha!==vmDigest)return;
      for(const point of points){
        const condition=`(globalThis[Symbol.for(${JSON.stringify(key)})](${JSON.stringify(point.name)},${point.expression}),false)`;
        session.post('Debugger.setBreakpoint',{
          location:{scriptId:params.scriptId,lineNumber:point.line,columnNumber:point.column},condition,
        },(issue,reply)=>{
          if(!issue && reply.actualLocation.lineNumber===point.line &&
            reply.actualLocation.columnNumber>=point.column &&
            reply.actualLocation.columnNumber<=point.column+point.anchor.length)attached.add(point.name);
        });
      }
    });
  });
  const output=()=>appendFileSync(process.env.ACTQL_MIXED_OBSERVATIONS,
    JSON.stringify({pid:process.pid,digest,attached:[...attached],observations})+'\n');
  await new Promise((ok,fail)=>session.post('Debugger.enable',error=>error?fail(error):ok()));
  if(preflight){
    const module=await import(pathToFileURL(resolve('node_modules/@actql/local-node/adapters/host-node/installed-host-component.mjs')));
    assert.equal((await module.instantiateInstalledNodeHost()).componentCid,'sha256:'+digest);
    output();
    assert.equal(attached.size,points.length);
    session.disconnect();
  }else process.once('exit',output);
}
