import assert from 'node:assert/strict';
import {auditParentStartup, type ParentStartupReport} from './audit.mjs';

type ScalarCode = Extract<ParentStartupReport['providerCallbackCode'], {status: 'established'}>;
type ReferenceCode = Extract<ParentStartupReport['parentReferenceCode'], {status: 'established'}>;
type Startup = Extract<ParentStartupReport['records'][number], {kind: 'startup'}>;
type Point = Extract<ParentStartupReport['providerConstruction'], {pointRequestedBytesEstablished: true}>;
export function rejectParentSubstitutions(report: ParentStartupReport, source: Parameters<typeof auditParentStartup>[1],
  read: Parameters<typeof auditParentStartup>[2]): string {
  auditParentStartup(report,source,read);
  const bad = (mutate: (copy: ParentStartupReport) => void) => {const copy=structuredClone(report);mutate(copy);assert.throws(()=>auditParentStartup(copy,source,read));};
  bad(r=>r.target='js');bad(r=>r.target='wasm');
  bad(r=>r.unconditionalAllocationBytes=true);bad(r=>r.reuseAuthorized=true);
  bad(r=>r.buildIdentity='0'.repeat(64));bad(r=>r.boundary.sourceDigest='0'.repeat(64));
  bad(r=>r.restored=false);bad(r=>(r.records[0] as Startup).environments[0].requestedBytes=72);
  bad(r=>r.artifacts={});bad(r=>r.archives={});
  bad(r=>r.retainedCore.bytes='512');bad(r=>r.model.sourceDigest='0'.repeat(64));
  bad(r=>(r.providerConstruction.recipe as {bytes: unknown}).bytes=512);bad(r=>delete (r as Partial<ParentStartupReport>).providerConstruction);
  bad(r=>delete (r as Partial<ParentStartupReport>).preparationStorageFacts);
  bad(r=>r.preparationStorageFacts[3].selected.backingBytes=0);
  bad(r=>r.preparationStorageFacts[2].transferredColumns='1');
  bad(r=>delete (r as Partial<ParentStartupReport>).providerCallbackCode);
  bad(r=>(r.providerCallbackCode as {status: string}).status='forged');
  if(report.providerCallbackCode.status==='established') {
    bad(r=>(r.providerCallbackCode as ScalarCode).objectDigest='0'.repeat(64));
    bad(r=>(r.providerCallbackCode as ScalarCode).logs.symbols.digest='0'.repeat(64));
    bad(r=>(r.providerCallbackCode as ScalarCode).constructors=[]);
    bad(r=>(r.providerConstruction as {pointRequestedBytesEstablished?: boolean}).pointRequestedBytesEstablished=false);
    bad(r=>(r.providerConstruction as Point).maxPointRequestedBytes++);
    bad(r=>(r.providerConstruction as Point).points[0].observationDigest='0'.repeat(64));
    bad(r=>(r.providerConstruction as Point).points[0].scalarAllocationIdentities=[]);
  }
  bad(r=>delete (r as Partial<ParentStartupReport>).parentReferenceCode);bad(r=>(r.parentReferenceCode as {status: string}).status='forged');
  if(report.parentReferenceCode.status==='established') {
    bad(r=>(r.parentReferenceCode as ReferenceCode).objectDigest='0'.repeat(64));
    bad(r=>(r.parentReferenceCode as ReferenceCode).logs.linked.digest='0'.repeat(64));
  }
  const referenceNegatives=report.parentReferenceCode.status==='established'?4:2;
  return `${referenceNegatives + (report.providerCallbackCode.status==='established' ? 26 : 19)} Native parent receipt substitutions rejected; no extra scientific execution`;
}
