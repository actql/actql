// The adopted DELETE fixture uses the compiled provider module.
declare module '*_build/js/release/build/connectors/gcs/host_node/host_node.js' {
  export function gcsObjectMutationBinding(kind: string, bucket: string, prefix: string, catalogCid: string,
    installationCid: string, contractCid: string, permissions: readonly string[], maxBytes: number,
    maxNodes: number, maxDepth: number, maxEntries: number, maxPathBytes: number, maxBodyBytes: number,
    maxIdentityBytes: number): unknown;
  export function gcsObjectMutationMappingJson(binding: unknown, declared_wire: string, connector_id: string,
    max_bytes: number, max_nodes: number, max_depth: number): unknown;
}
