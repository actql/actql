// Read-only private registry for fixed-artifact npm dependency resolution.
// It is acceptance infrastructure, never a public publication substitute.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createServer} from 'node:http';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import type {AddressInfo} from 'node:net';

interface RegistryPackage {name: string; version: string; file: string; integrity: string}
interface RegistryCohort {directory: string; manifest: {packages: readonly RegistryPackage[]}}
interface RegistryArtifact {item: RegistryPackage; metadata: Record<string, unknown>; bytes: Buffer}

export function currentLinuxLibc(): 'glibc' | 'musl' | undefined {
  if (process.platform !== 'linux') return undefined;
  const report = process.report.getReport() as {header: {glibcVersionRuntime?: string}; sharedObjects: readonly string[]};
  if (report.header.glibcVersionRuntime) return 'glibc';
  if (report.sharedObjects.some(path => /(?:^|\/)(?:ld-musl-|libc\.musl-)/u.test(path))) return 'musl';
  return undefined;
}

export function supportsLinuxLibc(declared: readonly string[] | undefined, selected: 'glibc' | 'musl' | undefined) {
  return declared === undefined || selected === undefined || declared.includes(selected);
}

function readArchiveMetadata(archive: string): Record<string, unknown> {
  return JSON.parse(execFileSync('tar', ['-xOf', archive, 'package/package.json'], {encoding: 'utf8'}));
}

function packageLibc(metadata: Record<string, unknown>): readonly string[] | undefined {
  const libc = metadata.libc;
  if (libc === undefined) return undefined;
  assert(Array.isArray(libc) && libc.length > 0 && libc.every(value => typeof value === 'string'),
    `Invalid registry package libc declaration: ${metadata.name}`);
  return libc;
}

export function archiveSupportsLinuxLibc(archive: string, linuxLibc: ReturnType<typeof currentLinuxLibc>) {
  const declared = packageLibc(readArchiveMetadata(archive));
  assert(declared === undefined || linuxLibc !== undefined, 'Cannot select a Linux archive without the current libc');
  return supportsLinuxLibc(declared, linuxLibc);
}

export async function openReleaseTestRegistry(cohorts: readonly RegistryCohort[]) {
  const artifacts: RegistryArtifact[] = [];
  for (const {directory, manifest} of cohorts) {
    for (const item of manifest.packages) {
      assert(!artifacts.some(v => v.item.name === item.name), 'Duplicate registry package');
      const archive = join(directory, item.file);
      artifacts.push({item, metadata: readArchiveMetadata(archive), bytes: await readFile(archive)});
    }
  }
  const requested: string[] = [];
  const server = createServer((request, response) => {
    try {
      assert.equal(request.method, 'GET');
      const path = decodeURIComponent(new URL(request.url as string, 'http://localhost').pathname).slice(1); requested.push(path);
      const archive = artifacts.find(v => path === `archives/${v.item.file}`);
      if (archive) {response.writeHead(200, {'content-type': 'application/octet-stream'}); response.end(archive.bytes); return;}
      const artifact = artifacts.find(v => path === v.item.name || path === `${v.item.name}/${v.item.version}`);
      if (!artifact) {response.writeHead(404); response.end('{}'); return;}
      const metadata = {...artifact.metadata, dist: {integrity: artifact.item.integrity, tarball: `${url}archives/${artifact.item.file}`}};
      response.writeHead(200, {'content-type': 'application/json'});
      response.end(JSON.stringify(path === artifact.item.name ? {name: artifact.item.name, 'dist-tags': {latest: artifact.item.version},
        versions: {[artifact.item.version]: metadata}} : metadata));
    } catch {response.writeHead(400); response.end('{}');}
  });
  await new Promise<void>((resolve, reject) => {server.once('error', reject); server.listen(0, '127.0.0.1', resolve);});
  const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}/`;
  return {url, requested, packageLibc(name: string) {
    const artifact = artifacts.find(value => value.item.name === name);
    assert(artifact, `Unknown registry package: ${name}`);
    return packageLibc(artifact.metadata);
  }, close: () => new Promise<void>((resolve, reject) => {
    server.close(error => error ? reject(error) : resolve());
  })};
}
