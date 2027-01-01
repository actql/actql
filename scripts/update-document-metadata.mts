import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, relative } from 'node:path';
import { pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';
import { machineCid, documentCid, type FamilyManifest } from './actql-spec-family.mjs';

type CIDChange = {before: string; after: string} & ({path: string; pointer: string} | {owner: string});

export function updateDocumentMetadata(write = false) {
  const read = <Value,>(path: string): Value => JSON.parse(readFileSync(path, 'utf8'));
  const manifestPath = 'spec/spec-family.json', manifest = read<FamilyManifest>(manifestPath);
  const pending = new Map<string, string>(), changes: CIDChange[] = [];
  for (const d of manifest.documents) {
    let source = readFileSync(d.path, 'utf8');
    for (const ref of d.machine_contracts ?? []) {
      const object = read<{version?: string}>(ref.path);
      const value = ref.pointer.split('/').slice(1).reduce<unknown>(
        (v, key) => (v as Record<string, unknown> | null | undefined)?.[key.replace(/~1/g, '/').replace(/~0/g, '~')], object);
      assert.notEqual(value, undefined, `Missing pinned body ${ref.path}#${ref.pointer}`);
      const cid = machineCid(value);
      const prefix = `${relative(dirname(d.path), ref.path)}#${ref.pointer} `;
      let found = false;
      source = source.split('\n').map(line => {
        const at = line.indexOf(prefix);
        if (at < 0) return line;
        const before = line.slice(at + prefix.length);
        const claimed = /^sha256:[0-9a-f]{64}/u.exec(before)?.[0];
        assert.ok(claimed, `Invalid pin declaration ${prefix}`);
        found = true;
        if (claimed !== cid) {
          changes.push({path: ref.path, pointer: ref.pointer,
            before: claimed, after: cid});
        }
        return line.slice(0, at + prefix.length) + cid +
          before.slice(claimed.length);
      }).join('\n');
      assert.ok(found, `Missing pin declaration ${prefix}`);
      ref.cid = cid;
      // Version changes require a separate explicit edit, never an inferred upgrade.
      if (ref.version !== undefined) assert.equal(ref.version, object.version, `Review version change: ${ref.path}`);
    }
    pending.set(d.path, source);
  }
  for (const d of manifest.documents) for (const ref of d.normative_imports ?? []) {
    const owner = manifest.documents.find(other => other.spec_id === ref.owner);
    assert.ok(owner, `Missing owner ${ref.owner}`);
    const cid = documentCid(pending.get(owner.path)!);
    if (cid !== ref.document_cid) changes.push({ owner: ref.owner, before: ref.document_cid, after: cid });
    ref.document_cid = cid;
  }
  pending.set(manifestPath, JSON.stringify(manifest, null, 2) + '\n');
  console.log(JSON.stringify({ changes, writes: write }, null, 2));
  // Build and validate every update before writing any file.
  if (write) {
    for (const [path, content] of pending) if (readFileSync(path, 'utf8') !== content) writeFileSync(path, content);
  } else if (changes.length) process.exitCode = 1;
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) updateDocumentMetadata(process.argv.includes('--write'));
