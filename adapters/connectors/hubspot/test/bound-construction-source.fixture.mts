import {Buffer} from 'node:buffer';

export function boundConstructionSourceOriginal({name, site, metadataPath, siteProfilePath,
  accountConfigurationWire}: {name: string; site: {apiOrigin: string}; metadataPath: string;
    siteProfilePath: string; accountConfigurationWire: string}) {
  const encode = (value: unknown) => Buffer.from(JSON.stringify(value)).toString('base64');
  const metadata = {version: 'actql-hubspot-read-metadata/0.1', connectorId: name,
    portalId: '7', apiOrigin: site.apiOrigin,
    accountBody: encode({portalId: 7, accountType: 'STANDARD'}),
    objects: [{resource: 'companies', objectType: 'companies', propertiesBody: encode({results: [
      {name: 'amount', type: 'number', fieldType: 'number'}]})}]};
  const value = {version: 'actql-installed-hubspot-source/0.1', connectorId: name, portalId: '7',
    resources: [{resource: 'companies', objectType: 'companies'}], metadataPath, siteProfilePath,
    metadataResources: {'hubspot:account:details': 'account', 'hubspot:properties:read': 'properties'}, accountConfigurationWire,
    limits: {maxResponseBytes: 4096, maxTotalResponseBytes: 20480, maxNodes: 1000, maxDepth: 20, maxProperties: 10,
      maxNameUnits: 100, maxPages: 2, maxRows: 2, maxRequests: 5, perPage: 1,
      maxColumns: 3, maxCursorBytes: 192, maxIdentityBytes: 4096, maxTargetBytes: 4096, maxRouteComponentBytes: 256,
      maxValueNodes: 100, maxValueTextBytes: 4096,
      maxRowsWireBytes: 4096, maxRowsWireNodes: 100, maxRowsWireDepth: 10,
      maxObjects: 2, maxDeclarationBytes: 4096, maxDeclarationNodes: 1000, maxSecretBytes: 128}};
  return {metadata, value};
}
