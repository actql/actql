import {canonicalJson, contentCid} from './configuration-wire.mjs';

// Independently derived from the declared File Relation and its typed View.
// The installed issuer supplies the actual evidence and both policy CIDs.
const dataPolicy = 'sha256:96fb9e334b987ad725901633886e3a81af77b1352b997e27ea08f5d8eb252152';
const response = 'sha256:0187c3746ea7811db5978a8d5e466a8b5f38e269b15c3f0a11675d3cb672d87f';
const view = 'sha256:6adb9500ec361c701d568825b2d32acf78fd74f88aa4c5b570487b24423f2ee8';

export function nativeFileModelEffectPolicy(withoutInfer = false) {
  const expectedPolicy = () => ({
    version: 'actql-effective-data-policy/0.1' as const,
    classification: 'unknown' as const, unknown_provenance: true as const,
    source_data_policy_cids: [dataPolicy], source_response_policy_cids: [response],
  });
  // A registered but unused Model contributes no provenance to a File projection.
  const finalResultPolicy = withoutInfer
    ? {...expectedPolicy(), classification: 'internal' as const, unknown_provenance: false as const}
    : expectedPolicy();
  return {modelRawDataPolicy: expectedPolicy(), finalResultPolicy,
    modelRawResponseViews: new Map([[response, view]])};
}

export function adoptedSourcePolicy(
  connector: string, resource: string, version: string, classification: string,
) {
  const sourceRef = `connector://${connector}/${resource}#records`;
  const dataPolicyCid = contentCid({schema: 'actql.contract/0.1',
    id: `${connector}/${resource}/records/policy`, version, kind: 'data_policy', body: {
      version: 'actql-source-data-policy/0.1', source_ref: sourceRef, classification,
    }});
  return {sourceRef, dataPolicyCid, classification};
}

export function modelObservationPolicy(sources: readonly (ReturnType<typeof adoptedSourcePolicy> & {viewCid: string})[]) {
  const identities = (values: string[]) => [...new Set(values)].sort();
  const responsePolicies = sources.map(({sourceRef, dataPolicyCid, classification, viewCid}) => contentCid({
    version: 'actql-source-response-policy/0.1', classification,
    minimum_classification: null, source_data_policy_cid: dataPolicyCid,
    source_ref: sourceRef, source_view_contract_cid: viewCid,
  }));
  return canonicalJson({version: 'actql-effective-data-policy/0.1', classification: 'unknown',
    unknown_provenance: true, source_data_policy_cids: identities(sources.map(source => source.dataPolicyCid)),
    source_response_policy_cids: identities(responsePolicies)});
}

// The Project listing View is bound to the installation's actual file root.
export function projectListingPolicy(viewCid: string) {
  return modelObservationPolicy([{...adoptedSourcePolicy('files', 'files', 'local/0.1', 'internal'), viewCid}]);
}
