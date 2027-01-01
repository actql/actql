import { readFileSync, existsSync } from 'node:fs';
import { dirname, relative, resolve } from 'node:path';
import { createHash } from 'node:crypto';

import type {BinaryLike} from 'node:crypto';

type MachineRef = {path: string; pointer: string; cid: string; version?: string};
type DocumentRef = {owner: string; version: string; document_cid: string};
type Descriptor = {document_id: string; spec_id: string; path: string; owns: string[];
  normative_dependencies: string[]; machine_contracts?: MachineRef[]; normative_imports?: DocumentRef[]};
export type FamilyManifest = {version: string; documents: Descriptor[]};
type FamilyDocument = Descriptor & {source: string};
type MachineDocument = Pick<FamilyDocument, 'source' | 'path' | 'machine_contracts'>;
type NormativeDocument = Pick<FamilyDocument, 'source' | 'path' | 'normative_dependencies' |
  'normative_imports' | 'document_id' | 'spec_id'>;

const canonical = (value: unknown): string => value && typeof value === 'object'
  ? Array.isArray(value) ? '['+value.map(canonical).join(',')+']'
    : '{'+Object.keys(value).sort().map(key=>JSON.stringify(key)+':'+canonical((value as Record<string, unknown>)[key])).join(',')+'}'
  : JSON.stringify(value);
export const machineCid = (value: unknown) => 'sha256:'+createHash('sha256').update(canonical(value)).digest('hex');
export const documentCid = (source: BinaryLike) => 'sha256:'+createHash('sha256').update(source).digest('hex');

/** Check both directions: validating registered bodies alone misses new markers. */
export function validateMachineImports(documents: readonly MachineDocument[]) {
  for (const d of documents) {
    const explicit = [...d.source.matchAll(/<!-- machine-import: ([^\n]+) -->/gu)].map(m => m[1]);
    const markers = explicit.map(marker => {
      const parsed = /^(\S+)#(\S*) (sha256:[0-9a-f]{64})$/u.exec(marker);
      if (!parsed) throw new Error(`invalid machine import ${d.path}: ${marker}`);
      return `${resolve(dirname(d.path), parsed[1])}#${parsed[2]} ${parsed[3]}`;
    });
    if (new Set(markers).size !== markers.length) throw new Error(`duplicate machine import ${d.path}`);
    const registered = (d.machine_contracts ?? []).map(ref => `${resolve(ref.path)}#${ref.pointer} ${ref.cid}`);
    // Legacy pin blocks also cite contracts owned by other normative documents.
    // Preserve those citations; only machine-import markers declare local
    // ownership. Registered owners must still contain their exact pinned text.
    if (new Set(registered).size !== registered.length ||
        markers.some(marker => !registered.includes(marker)) ||
        (d.machine_contracts ?? []).some(ref => !d.source.includes(`${relative(dirname(d.path), ref.path)}#${ref.pointer} ${ref.cid}`))) {
      throw new Error(`unregistered or missing machine import ${d.path}`);
    }
  }
}

/** Explicit imports, never inferred from prose or a nearby hyperlink. */
export function validateNormativeImports(documents: readonly NormativeDocument[]) {
  const imports = [];
  for (const d of documents) {
    const declared = d.normative_imports ?? [];
    const markers = [...d.source.matchAll(/<!-- normative-import: ([^\n]+) -->/gu)].map(m=>m[1]);
    if (new Set(markers).size !== markers.length) throw new Error(`duplicate normative import ${d.path}`);
    const expected = declared.map(r=>`${r.owner} ${r.version}`);
    if (JSON.stringify([...markers].sort()) !== JSON.stringify([...expected].sort())) throw new Error(`unregistered normative import ${d.path}`);
    if (JSON.stringify(declared.map(r=>r.owner).sort()) !== JSON.stringify(d.normative_dependencies.map(id=>documents.find(t=>t.document_id===id)?.spec_id).sort())) throw new Error(`normative import closure mismatch ${d.path}`);
    for (const ref of declared) {
      const target = documents.find(t=>t.spec_id===ref.owner);
      if (!target || !target.source.includes(`version: ${ref.version}\n`)) throw new Error(`normative import version mismatch ${d.path}`);
      if (ref.document_cid !== documentCid(target.source)) throw new Error(`normative document import CID mismatch ${d.path}`);
      imports.push({from:d.spec_id,...ref});
    }
  }
  return imports;
}
export function loadSpecFamily(manifestPath = 'spec/spec-family.json') {
  const manifest = JSON.parse(readFileSync(manifestPath, 'utf8')) as FamilyManifest;
  const documents = manifest.documents.map(d => ({ ...d, source: readFileSync(d.path, 'utf8') }));
  const ids = new Set(documents.map(d => d.document_id));
  if (ids.size !== documents.length || !ids.size) throw new Error('duplicate or empty specification owners');
  const visit = (id: string, stack: string[] = []) => {
    if (stack.includes(id)) throw new Error(`normative dependency cycle: ${[...stack,id].join(' -> ')}`);
    const d = documents.find(d => d.document_id === id);
    if (!d) throw new Error(`missing normative owner ${id}`);
    for (const dependency of d.normative_dependencies) visit(dependency,[...stack,id]);
  };
  documents.forEach(d => visit(d.document_id));
  const documentImports = validateNormativeImports(documents);
  validateMachineImports(documents);
  const forbidden=[['language','execution'],['language','contracts'],['language','artifacts'],['language','run'],['language','conformance'],['discovery','collection'],['discovery','run'],['collection','run-graph'],['artifacts','run']];
  for(const [from,to] of forbidden)if(documents.find(d=>d.document_id===from)?.normative_dependencies.includes(to))throw new Error(`forbidden normative dependency ${from} -> ${to}`);
  const machineOwners = new Set();
  for (const d of documents) {
    const dependencies=d.normative_dependencies.map(id=>documents.find(other=>other.document_id===id)!.spec_id);
    if(!d.source.includes(`spec_id: ${d.spec_id}\n`) || !d.source.includes(`normative_dependencies: [${dependencies.join(', ')}]`)) throw new Error(`descriptor/frontmatter mismatch ${d.path}`);
    for(const ref of d.machine_contracts ?? []) {
      const key=ref.path+'#'+ref.pointer;
      if(machineOwners.has(key))throw new Error(`machine contract has multiple owners: ${key}`);
      machineOwners.add(key);
      const object=JSON.parse(readFileSync(ref.path,'utf8')) as Record<string, unknown>;
      if (ref.version !== undefined && ref.version !== object.version) throw new Error(`machine import version mismatch ${key}`);
      const value=ref.pointer.split('/').slice(1).reduce<unknown>((v,k)=>(v as Record<string, unknown> | undefined)?.[k.replace(/~1/g,'/').replace(/~0/g,'~')],object);
      if(value===undefined || machineCid(value)!==ref.cid)throw new Error(`owned machine contract identity mismatch ${key}`);
      if(!d.source.includes(`${relative(dirname(d.path),ref.path)}#${ref.pointer} ${ref.cid}`))throw new Error(`missing explicit machine reference ${key}`);
    }
  }
  for(const file of new Set(documents.flatMap(d=>(d.machine_contracts ?? []).map(r=>r.path)))) {
    const source=JSON.parse(readFileSync(file,'utf8')) as Record<string, unknown>;
    for(const collection of ['schemas','artifact_schemas'])for(const key of Object.keys(source[collection]??{})) {
      if(!machineOwners.has(`${file}#/${collection}/${key}`))throw new Error(`unowned machine schema ${file}#/${collection}/${key}`);
    }
    if(source.laws && !machineOwners.has(file+'#/laws'))throw new Error(`unowned machine laws ${file}`);
  }
  const informativeReferences = documents.flatMap(d=>[...d.source.matchAll(/\]\(([^)]+)\)/gu)].flatMap(([,target])=> {
    const other=documents.find(t=>resolve(t.path)===resolve(dirname(d.path),target.split('#')[0]));
    return other && other.spec_id!==d.spec_id && !d.normative_dependencies.includes(other.document_id) ? [{from:d.spec_id,to:other.spec_id,target}] : [];
  }));
  return {manifest,documents,reference_audit:{document_imports:documentImports,
    machine_imports:documents.flatMap(d=>(d.machine_contracts??[]).map(ref=>({owner:d.spec_id,...ref}))),
    informative_references:informativeReferences}};
}

export function validateFamilyLinks(family: {documents: readonly Pick<FamilyDocument, 'path' | 'source'>[]}) {
  const byPath = new Map(family.documents.map(d=>[resolve(d.path),d]));
  for (const d of family.documents) {
    const anchors=[...d.source.matchAll(/<a id="([^"]+)"><\/a>/gu)].map(m=>m[1]);
    if(new Set(anchors).size!==anchors.length) throw new Error(`duplicate anchor in ${d.path}`);
    if(/^#{1,6} (?:\d+\.|Appendix [A-Z]\.)|§\d/mu.test(d.source)) throw new Error(`global numbering in owner ${d.path}`);
    for(const [,target] of d.source.matchAll(/\]\(([^)]+)\)/gu)) {
      if(/^[a-z]+:/u.test(target)) continue;
      const [file,anchor]=target.split('#'), absolute=resolve(dirname(d.path),file||relative(dirname(d.path),d.path));
      if(!existsSync(absolute)) throw new Error(`broken file link ${d.path}: ${target}`);
      const other=byPath.get(absolute);
      if(other && anchor && !other.source.includes(`<a id="${anchor}"></a>`)) throw new Error(`broken anchor ${d.path}: ${target}`);
    }
  }
}
