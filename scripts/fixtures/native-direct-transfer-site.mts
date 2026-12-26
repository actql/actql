import {X509Certificate} from 'node:crypto';
import {readFile} from 'node:fs/promises';

type DirectSiteConfiguration = {
  host: string;
  port: number;
  certificatePath: string;
  keyPath: string;
  caPath: string;
  journalPath: string;
  root: string;
  sourceAuthority: {
    certificatePath: string;
    siteKey: string;
    siteGeneration: number;
  };
  destinationSiteKey: string;
  destinationSiteGeneration: number;
  sourceGrantCid: string;
  destinationGrantCid: string;
  routeCapabilityCid: string;
  maxControlBytes: number;
  maxObjects: number;
  maxChunks: number;
  maxManifestBytes: number;
  maxBytes: number;
};

/** Use the same Native peer in the remote Values and application fixtures. */
export async function nativeDirectTransferSiteArguments(
  configuration: DirectSiteConfiguration,
  sqliteLibrary: string,
  adminCertificatePath: string,
): Promise<string[]> {
  const [sourceCertificate, adminCertificate] = await Promise.all([
    readFile(configuration.sourceAuthority.certificatePath),
    readFile(adminCertificatePath),
  ]);
  return [
    '--host', configuration.host,
    '--port', configuration.port.toString(),
    '--cert', configuration.certificatePath,
    '--key', configuration.keyPath,
    '--ca', configuration.caPath,
    '--sqlite-library', sqliteLibrary,
    '--journal', `${configuration.journalPath}.sqlite3`,
    '--clock-journal', `${configuration.journalPath}-clock.sqlite3`,
    '--root', configuration.root,
    '--source-site', configuration.sourceAuthority.siteKey,
    '--source-generation', configuration.sourceAuthority.siteGeneration.toString(),
    '--source-fingerprint', new X509Certificate(sourceCertificate).fingerprint256,
    '--destination-site', configuration.destinationSiteKey,
    '--destination-generation', configuration.destinationSiteGeneration.toString(),
    '--source-grant-cid', configuration.sourceGrantCid,
    '--destination-grant-cid', configuration.destinationGrantCid,
    '--route-capability-cid', configuration.routeCapabilityCid,
    '--admin-fingerprint', new X509Certificate(adminCertificate).fingerprint256,
    '--max-request-bytes', configuration.maxControlBytes.toString(),
    '--max-response-bytes', configuration.maxControlBytes.toString(),
    '--max-pending', '32',
    '--max-entries', configuration.maxObjects.toString(),
    '--max-chunks', configuration.maxChunks.toString(),
    '--max-manifest-bytes', configuration.maxManifestBytes.toString(),
    '--max-bytes', configuration.maxBytes.toString(),
    '--max-objects', configuration.maxObjects.toString(),
  ];
}
