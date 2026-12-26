///|
// upload_command_bundle's complete tree has83 value occurrences. Its fixed
// JSON vocabulary/punctuation is1508 bytes when connector/CID slots are empty:
// input body18; sealed input24; sealed output11; Command46; bundle+array2.
// Six connector occurrences and five canonical71-byte CIDs fill those slots.
fn upload_bundle_bytes(connector_units : Int32) -> Int64 {
  1508L + 6L * 6L * connector_units.to_int64() + 5L * 71L
}

///|
// Allocation-free initialization-only bound over the SAME immutable wire.
// A JSON value is a root, an object value following a colon, or an array
// first/subsequent item following '['/','. Count both container alternatives.
// Detached embedded JSON delimiters are either visible literal code units or
// hidden behind escapes; every hidden delimiter spends at least one original
// backslash. Counting all punctuation even inside ordinary strings only
// overestimates. This bounds EACH outer/Catalog/detached-registry family, not
// their sum; their distinct retained originals remain separately accounted.
// No validity, canonical identity, decoded tree or permission is produced.
fn upload_structural_node_bound(wire : String) -> Int64 {
  let mut nodes = 1L
  for index in 0..<wire.length() {
    let unit = wire.code_unit_at(index)
    if unit == 0x7b || unit == 0x5b {
      nodes += 2L
    } else if unit == 0x3a || unit == 0x2c || unit == 0x5c {
      nodes += 1L
    }
  }
  nodes
}

///|
fn upload_catalog_bounds(
  declared_wire : String,
  connector_units : Int32,
  limits : ObjectUploadDeclarationLimits,
) -> (Int32, Int32, Int32, Int32, Int64, Int64, Int64)? {
  if connector_units < 0 ||
    limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 {
    return None
  }
  let u = declared_wire.length().to_int64()
  // UTF8 length is never smaller than UTF16 length; this original cannot
  // reach a parser when already over its unchanged byte ceiling.
  if u > limits.max_bytes.to_int64() {
    return None
  }
  let all_nodes = upload_structural_node_bound(declared_wire)
  let n = Int64::min(all_nodes, limits.max_nodes.to_int64())
  let bytes = Int64::min(limits.max_bytes.to_int64(), Int64::max(1L, 3L * u))
  let bundle = upload_bundle_bytes(connector_units)
  // Each decoded Catalog/registry String domain has total length<=outer U.
  // JSON escaping takes<=6 units; a numeric spelling takes<=25 bytes/node.
  // The new fixed bundle contributes its own complete original syntax.
  // Detached contract/command bodies are an AGGREGATE, not one writer.
  // Their sum must not be clamped to an individual document's byte limit.
  guard @execution.preparation_count([(all_nodes, 25L), (bundle, 1L)], escaped_utf16=[
      (u, 1L),
    ])
    is Some(bodies) &&
    // Outer declaration retains the original catalog and all detached
    // command bodies before emitting the bounded output.
    @execution.preparation_writer_bound(limits.max_nodes, [(n, 2L), (83L, 1L)])
    is Some(output_nodes) &&
    @execution.preparation_writer_bound(
      limits.max_bytes,
      [
        (output_nodes.to_int64(), 3L),
        ("command_bodies".length().to_int64(), 1L),
        (4L, 1L),
      ],
      escaped_utf16=[(u, 1L), (bodies, 3L)],
    )
    is Some(output) else {
    return None
  }
  if bundle > 2147483647L {
    return None
  }
  Some(
    (
      bytes.to_int(),
      n.to_int(),
      output,
      output_nodes,
      bodies,
      bundle,
      all_nodes,
    ),
  )
}

///|
// The complete old constructor prefix remains workspace. Its output-retained
// quantity below is additional, never subtracted from this conservative peak.
fn upload_catalog_peak_inventory(
  declared_wire : String,
  connector_units : Int32,
  limits : ObjectUploadDeclarationLimits,
) -> @execution.PreparationRepresentationUnits? {
  guard upload_catalog_bounds(declared_wire, connector_units, limits)
    is Some((bytes, nodes, output, output_nodes, bodies, bundle, all_nodes)) else {
    return None
  }
  let u = declared_wire.length().to_int64()
  guard @execution.preparation_data_json_emission_units(
      // Outer declaration, parsed Catalog and detached contract registry.
      // Each individual parser is capped; the detached registry aggregate
      // is bounded by the original structural scan, not one parser's max_nodes.
      [
        (nodes.to_int64(), 2L),
        (all_nodes, 1L),
        (83L, 1L),
        (output_nodes.to_int64(), 1L),
      ],
      output,
      output_nodes,
      [
        // Projection parses the original returned wire. Conversion and hash
        // buffers can overlap the retained strings without a new parser.
        OwnedText(u, copies=3L),
        OwnedText(bodies, copies=3L),
        OwnedText(output.to_int64(), copies=2L),
        OwnedText(bundle, copies=1L),
        OwnedWire(bytes.to_int64(), copies=1L),
        OwnedWire(bodies, copies=1L),
      ],
      limits.max_depth,
      parser=Some({
        max_input_bytes: bytes,
        max_nodes: nodes,
        max_depth: limits.max_depth,
      }),
    )
    is Some(peak) else {
    return None
  }
  Some(peak)
}

///|
// freezeSourceProjection freezes in place. Its pending array, Object.values
// arrays and iteration/control frames do not escape either completed walk.
// Per visited value, co-count four iterator/result/control records (two refs
// and one word each), two value/pending arrays and four item references.
// Eight fixed control records (two refs/one word each) and two root arrays
// cover entry/exit. The caller sums both declared and aliased-command walks.
fn upload_freeze_workspace(
  nodes : Int64,
) -> @execution.PreparationRepresentationUnits? {
  guard @shape.collection_layout_extent([
      Records(1L, headers=8L, references=16L, words=8L),
      Records(nodes, headers=4L, references=8L, words=4L),
      ReferenceArrays(1L, arrays=2L, items=0L),
      ReferenceArrays(nodes, arrays=2L, items=4L),
    ])
    is Some(value) else {
    return None
  }
  Some(@execution.preparation_collection_units(value))
}

///|
/// One pure catalog-extension call. The installed projection retains only its
/// exact wire and ONE JSON.parse graph; commands aliases command_bodies in that
/// graph. Common freezes it in place. No native Catalog/Json/Contract escapes.
/// The full peak remains reserved until successful output validation/freeze;
/// failure retains the complete original peak through initializer retirement.
pub fn object_upload_catalog_construction_capacity(
  declared_wire : String,
  connector_units : Int32,
  limits : ObjectUploadDeclarationLimits,
) -> @execution.ExecutionCapacity? {
  guard upload_catalog_bounds(declared_wire, connector_units, limits)
    is Some((_, _, output, output_nodes, _, _, _)) &&
    upload_catalog_peak_inventory(declared_wire, connector_units, limits)
    is Some(peak) else {
    return None
  }
  let n = output_nodes.to_int64()
  guard @execution.preparation_layout_units(
      [
        // Co-count plain object/array/scalar node alternatives and their edges;
        // no parser/index/canonical/writer frames survive this returned JSON tree.
        // One project wrapper retains declared, commands(alias) and wire.
        // Value records plus at most n key String headers; key backing below.
        Records(1L, headers=2L, references=4L, words=0L),
        Records(n, headers=2L, references=3L, words=1L),
        ReferenceArrays(n, arrays=1L, items=0L),
        ReferenceArrays(Int64::max(0L, n - 1L), arrays=0L, items=1L),
        Maps(n, maps=1L, entries=0L),
        Maps(Int64::max(0L, n - 1L), maps=0L, entries=1L),
      ],
      [
        // Wire and decoded key/value text have separate backing. The command
        // projection references the same graph.
        OwnedText(output.to_int64(), copies=2L),
      ],
    )
    is Some(graph) &&
    upload_freeze_workspace(2L * n) is Some(freeze) else {
    return None
  }
  @execution.preparation_workspace_capacity(graph, [peak, freeze])
}

///|
/// Existing collection binding + mapping producer, after the actual Site has
/// supplied the installation CID. Mapping generation intentionally revalidates
/// the complete Command Catalog by calling object_upload_catalog_json again.
pub fn object_collection_mapping_construction_capacity(
  declared_wire : String,
  project_units : Int32,
  bucket_units : Int32,
  prefix_units : Int32,
  target_ref_units : Int32,
  connector_units : Int32,
  limits : ObjectUploadDeclarationLimits,
) -> @execution.ExecutionCapacity? {
  if project_units < 0 ||
    bucket_units < 0 ||
    prefix_units < 0 ||
    target_ref_units < 0 {
    return None
  }
  guard upload_catalog_peak_inventory(declared_wire, connector_units, limits)
    is Some(extension_peak) &&
    upload_catalog_bounds(declared_wire, connector_units, limits)
    is Some((_, _, output, output_nodes, _, bundle, _)) else {
    return None
  }
  let (identity, resource, mapping, binding_text) = upload_mapping_wire_bounds(
    project_units, bucket_units, prefix_units, target_ref_units, connector_units,
  )
  let writer_bytes = Int64::min(
    limits.max_bytes.to_int64(),
    Int64::max(mapping, Int64::max(binding_text, bundle)),
  )
  let parser_bytes = Int64::min(
    limits.max_bytes.to_int64(),
    Int64::max(
      output.to_int64(),
      3L * (identity + resource + declared_wire.length().to_int64()),
    ),
  )
  let parser_nodes = Int32::min(limits.max_nodes, Int32::max(output_nodes, 13))
  let writer_nodes = Int32::min(limits.max_nodes, upload_mapping_nodes)
  guard @execution.preparation_data_json_emission_units(
      // Complete declared output + manifest4/resource9 parsed originals;
      // four binding bodies 4+5+10+9, new bundle 83, and the Mapping.
      [
        (output_nodes.to_int64(), 1L),
        (4L + 9L, 1L),
        (4L + 5L + 10L + 9L, 1L),
        (83L, 1L),
        (upload_mapping_nodes.to_int64(), 1L),
      ],
      writer_bytes.to_int(),
      writer_nodes,
      [
        OwnedText(output.to_int64(), copies=1L),
        OwnedText(declared_wire.length().to_int64(), copies=1L),
        OwnedText(binding_text, copies=1L),
        OwnedText(mapping, copies=1L),
        OwnedText(bundle, copies=1L),
        OwnedWire(parser_bytes, copies=1L),
        OwnedWire(writer_bytes, copies=1L),
      ],
      limits.max_depth,
      parser=Some({
        max_input_bytes: parser_bytes.to_int(),
        max_nodes: parser_nodes,
        max_depth: limits.max_depth,
      }),
    )
    is Some(pipeline) &&
    // Cover the authored collection, its adopted binding, and the Mapping
    // projection while their original Catalog data is still retained.
    @shape.collection_layout_extent([
      Records(1L, headers=4L, references=12L, words=0L),
      ReferenceArrays(1L, arrays=1L, items=1L),
      Maps(1L, maps=4L, entries=8L),
    ])
    is Some(escaped) &&
    upload_freeze_workspace(7L) is Some(freeze) &&
    @execution.compose_preparation_representation([
      extension_peak, pipeline, freeze,
    ])
    is Some(workspace) else {
    return None
  }
  let retained_identity = Int64::min(identity, limits.max_bytes.to_int64())
  let retained_resource = Int64::min(resource, limits.max_bytes.to_int64())
  let retained_mapping = Int64::min(mapping, limits.max_bytes.to_int64())
  // Conservatively co-count native/export String backings even though the
  // current getters borrow them. Installation/target originals remain live
  // through the binding; count their exact copied bounds as well.
  guard @execution.preparation_layout_units(
      [],
      [
        OwnedText(retained_identity, copies=2L),
        OwnedText(retained_resource, copies=2L),
        OwnedText(71L, copies=3L),
        OwnedText(retained_mapping, copies=1L),
        OwnedText(target_ref_units.to_int64(), copies=1L),
      ],
      base=@execution.preparation_collection_units(escaped),
    )
    is Some(retained) else {
    return None
  }
  @execution.preparation_storage_capacity({ retained, workspace, })
}

///|
let upload_mapping_nodes : Int32 = 102

///|
fn upload_mapping_wire_bounds(
  project_units : Int32,
  bucket_units : Int32,
  prefix_units : Int32,
  target_ref_units : Int32,
  connector_units : Int32,
) -> (Int64, Int64, Int64, Int64) {
  let provider = "{\"version\":\"actql-gcs-provider/0.1\",\"project\":\"\",\"bucket\":\"\"}"
    .length()
    .to_int64() +
    6L * (project_units.to_int64() + bucket_units.to_int64())
  let scope = "{\"version\":\"actql-gcs-resource-scope/0.1\",\"project\":\"\",\"bucket\":\"\",\"prefix\":\"\"}"
    .length()
    .to_int64() +
    6L *
    (
      project_units.to_int64() +
      bucket_units.to_int64() +
      prefix_units.to_int64()
    )
  let identity = "{\"version\":\"actql.collection_resource_identity/0.1\",\"provider_namespace\":\"gcs\",\"resource_kind\":\"file_collection\",\"target_ref\":\"\",\"collection_identity\":{\"project\":\"\",\"bucket\":\"\",\"prefix\":\"\"},\"boundary_topology\":\"connector_connection\"}"
    .length()
    .to_int64() +
    6L *
    (
      project_units.to_int64() +
      bucket_units.to_int64() +
      prefix_units.to_int64() +
      target_ref_units.to_int64()
    )
  let resource = "{\"$actql_ref\":\"resource\",\"version\":\"actql-resource-ref/0.1\",\"provider_namespace\":\"gcs\",\"resource_kind\":\"file_collection\",\"provider_identity_cid\":\"\",\"authority_scope_cid\":\"\",\"boundary_cid\":\"\",\"identity_cid\":\"\"}"
    .length()
    .to_int64() +
    4L * 71L
  // upload_declaration.mbt's Mapping has 102 nodes and 1855 bytes of fixed
  // syntax with its two connector, target-ref and six CID slots empty.
  // Rules contribute45 nodes (four alternatives), row_mapping13, schema17.
  let mapping = 1855L +
    6L * (2L * connector_units.to_int64() + target_ref_units.to_int64()) +
    6L * 71L
  let binding_text = provider + scope + identity + resource
  (identity, resource, mapping, binding_text)
}

///|
/// Admission borrows the complete checked Catalog. The reservation covers the
/// new command witness, the exact Source/Catalog member digests and the
/// resource/Mapping projection from that Catalog. No replacement Catalog tree
/// or escaped Catalog envelope is constructed.
fn gcs_adopted_upload_projection_capacity(
  original : GcsAdoptedReadCatalog,
  target_ref : String,
  limits : ObjectUploadDeclarationLimits,
) -> @execution.ExecutionCapacity? {
  let scope = original.scope
  let declaration = original.declaration
  let (identity, resource, mapping, binding_text) = upload_mapping_wire_bounds(
    scope.project.length(),
    scope.bucket.length(),
    scope.prefix.length(),
    target_ref.length(),
    scope.connector.length(),
  )
  let bundle = upload_bundle_bytes(scope.connector.length())
  let member_count = declaration.contracts.length().to_int64() +
    declaration.view_bodies.length().to_int64() +
    3L
  let member_text = declaration.contracts
    .iter()
    .fold(init=0L, (sum, wire) => sum + wire.length().to_int64()) +
    declaration.view_bodies
    .iter()
    .fold(init=0L, (sum, wire) => sum + wire.length().to_int64())
  let writer_bytes = Int64::min(
    limits.max_bytes.to_int64(),
    Int64::max(bundle, Int64::max(binding_text, mapping)),
  ).to_int()
  let writer_nodes = Int32::min(limits.max_nodes, upload_mapping_nodes)
  let command_nodes = 83L
  let mapping_nodes = upload_mapping_nodes.to_int64()
  let binding_nodes = 4L + 5L + 10L + 9L
  guard @execution.preparation_data_json_emission_units(
      [(command_nodes, 1L)],
      writer_bytes,
      Int32::min(limits.max_nodes, command_nodes.to_int()),
      [OwnedText(bundle, copies=1L), OwnedWire(bundle, copies=1L)],
      limits.max_depth,
    )
    is Some(command) &&
    @execution.preparation_data_json_emission_units(
      [(mapping_nodes, 1L), (binding_nodes, 1L)],
      writer_bytes,
      writer_nodes,
      [
        OwnedText(binding_text, copies=1L),
        OwnedText(mapping, copies=1L),
        OwnedWire(binding_text, copies=1L),
        OwnedWire(mapping, copies=1L),
      ],
      limits.max_depth,
    )
    is Some(project) &&
    @execution.preparation_layout_units(
      [
        Records(member_count, headers=1L, references=1L, words=1L),
        Maps(1L, maps=3L, entries=0L),
        Maps(member_count, maps=0L, entries=1L),
      ],
      [OwnedText(71L, copies=member_count), OwnedWire(member_text, copies=3L)],
    )
    is Some(member_sets) &&
    // Keep only the selected resource, declaration metadata and Mapping
    // digest. The checked Catalog remains borrowed.
    @execution.preparation_layout_units(
      [Records(1L, headers=12L, references=12L, words=4L)],
      [
        OwnedText(identity, copies=1L),
        OwnedText(resource, copies=1L),
        OwnedText(target_ref.length().to_int64(), copies=6L),
        OwnedText(bundle, copies=6L),
      ],
    )
    is Some(retained) else {
    return None
  }
  @execution.preparation_workspace_capacity(retained, [
    command, project, member_sets,
  ])
}
