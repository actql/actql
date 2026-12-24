import {Buffer} from 'node:buffer';

export function boundConstructionSourceOriginal({name, site, metadataPath, siteProfilePath,
  accountConfigurationWire}: {name: string; site: {apiOrigin: string}; metadataPath: string;
    siteProfilePath: string; accountConfigurationWire: string}) {
  const encode = (value: unknown) => Buffer.from(JSON.stringify(value)).toString('base64');
  const metadata = {version: 'actql-kintone-record-metadata/0.1', connectorId: name,
    appId: '12', apiOrigin: site.apiOrigin, formBody: encode({revision: '7', properties: {
      Subject: {code: 'Subject', type: 'SINGLE_LINE_TEXT'}}})};
  const value = {version: 'actql-installed-kintone-source/0.1', connectorId: name, appId: '12',
    resource: 'inquiries', metadataResources: {'kintone:form:read': 'form'}, fieldCodes: ['Subject'],
    metadataPath, siteProfilePath, accountConfigurationWire,
    limits: {maxResponseBytes: 8192, maxTotalResponseBytes: 49152, maxNodes: 2000, maxDepth: 20, maxFields: 16, maxNameUnits: 512,
      maxColumns: 8, maxCells: 64, maxTableRows: 16, maxValueNodes: 1000, maxValueDepth: 16,
      maxValueTextBytes: 8192, maxContractPairs: 100,
      maxCursorBytes: 4096, maxIdentityBytes: 8192, maxTargetBytes: 4096, maxRouteComponentBytes: 256,
      maxRowsWireBytes: 65536, maxRowsWireNodes: 2048, maxRowsWireDepth: 20, maxRequestBytes: 4096, maxRequests: 6,
      maxPages: 2, perPage: 2, maxSecretBytes: 128, maxRows: 4,
      maxDeclarationBytes: 200000, maxDeclarationNodes: 20000}};
  return {metadata, value};
}
