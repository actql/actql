///|
// PublicationContract/RunEvidenceValue and CapturedEffectDependencyBody return
// immutable span-free canonical values, original wire and typed edge records.
// Their Source parser/index/NFC controls cannot escape. Keep the COMPLETE old
// construction/failure peak, but only these actual returned families accumulate
// beside later constructors. The row decoder below keeps its separate recipe.
pub fn native_local_effect_canonical_body_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  guard native_local_effect_dependency_body_capacity(bytes, nodes, depth)
    is Some(peak) &&
    @source.json_tree_retained_construction_extent(
      nodes,
      nodes - 1,
      nodes,
      0,
      bytes.to_int64(),
      keep_spans=false,
    )
    is Some(tree) &&
    @execution.preparation_representation_cost({
      // One body/node/wire/contract wrapper family and at most one typed
      // dependency-reference record per original JSON node. Reference strings
      // borrow the SAME canonical tree; the original wire remains alongside it.
      record_headers: tree.record_headers + 8L + nodes.to_int64(),
      reference_slots: tree.reference_slots + 32L + 4L * nodes.to_int64(),
      scalar_words: tree.scalar_words + 8L,
      owned_utf16_units: tree.owned_utf16_units + bytes.to_int64() + 71L,
      owned_wire_bytes: bytes.to_int64(),
    })
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      retained,
      @execution.execution_capacity_execution_bytes(peak) -
      @execution.execution_capacity_retained_bytes(peak),
      1L,
    )
    is Some(complete) else {
    return None
  }
  @execution.execution_capacity(
    retained,
    Int64::max(complete, @execution.execution_capacity_execution_bytes(peak)),
  )
}

///|
// These plans return the wire only. The installed capture constructor quotes
// the later parsed plans alongside the original Capture and dependency tree.
pub fn native_local_effect_plan_wire_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  guard @encode.text_writer_construction_inventory(bytes, nodes, depth)
    is Some(writer) &&
    @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: bytes.to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: writer.record_headers,
      reference_slots: writer.reference_slots,
      scalar_words: writer.scalar_words,
      owned_utf16_units: writer.owned_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(retained, execution)
}

///|
// The measured Artifact subtrees are already admitted. Only the root and
// names use unordered keys, with one growing vector and the two pairing maps.
fn native_local_effect_public_manifest_inventory(
  count : Int32,
  depth : Int32,
) -> Int64? {
  if count > 2147483643 {
    return None
  }
  let count64 = count.to_int64()
  guard @shape.collection_construction_extent({
      records: 15L + 4L * count64 + 2L * depth.to_int64(),
      record_references: 20L + 8L * count64 + 2L * depth.to_int64(),
      record_words: 18L + 3L * count64 + 2L * depth.to_int64(),
      reference_arrays: 3L,
      reference_items: 3L * count64 + depth.to_int64(),
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 2L,
      map_entries: 2L * count64,
    })
    is Some(inventory) &&
    @encode.measuring_writer_construction_extent(count + 4, depth)
    is Some(writer) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: inventory.record_headers + writer.record_headers,
    reference_slots: inventory.reference_slots + writer.reference_slots,
    scalar_words: inventory.scalar_words + writer.scalar_words,
    owned_utf16_units: 64L,
    owned_wire_bytes: 0L,
  })
}

///|
fn native_local_effect_public_manifest_capacity(
  count : Int32,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  inventory : Int64,
) -> @execution.ExecutionCapacity? {
  // The self-CID key adds one String node and under 100 ASCII bytes.
  // The measured body already includes the original Artifact subtrees.
  let sealed_bytes = Int64::min(max_bytes.to_int64(), bytes.to_int64() + 100L).to_int()
  let sealed_nodes = Int64::min(max_nodes.to_int64(), nodes.to_int64() + 1L).to_int()
  let skeleton_nodes = Int64::min(
    sealed_nodes.to_int64(),
    count.to_int64() + 6L,
  ).to_int()
  guard native_local_effect_canonical_body_capacity(
      sealed_bytes,
      skeleton_nodes,
      Int32::min(2, depth),
    )
    is Some(skeleton) &&
    @encode.text_writer_live_key_inventory(sealed_bytes, 0, depth)
    is Some(writer) &&
    @encode.hash_writer_live_key_inventory(0, depth) is Some(hash) &&
    @shape.collection_construction_extent({
      // Shape/schema checks over the complete borrowed Artifact tree, plus
      // the patched result/root arrays and the root validator/emit cursors.
      records: 32L + 8L * sealed_nodes.to_int64() + 3L * count.to_int64(),
      record_references: 40L +
      40L * sealed_nodes.to_int64() +
      5L * count.to_int64(),
      record_words: 36L + 32L * sealed_nodes.to_int64() + 3L * count.to_int64(),
      reference_arrays: 9L,
      reference_items: 8L * sealed_nodes.to_int64() + 4L * count.to_int64(),
      scalar_arrays: 1L,
      scalar_items: sealed_nodes.to_int64(),
      maps: 1L,
      map_entries: sealed_nodes.to_int64(),
    })
    is Some(controls) &&
    @execution.preparation_representation_cost({
      record_headers: controls.record_headers +
      writer.record_headers +
      hash.record_headers,
      reference_slots: controls.reference_slots +
      writer.reference_slots +
      hash.reference_slots,
      scalar_words: controls.scalar_words +
      writer.scalar_words +
      hash.scalar_words,
      owned_utf16_units: writer.owned_utf16_units + hash.owned_utf16_units,
      owned_wire_bytes: hash.owned_wire_bytes,
    })
    is Some(workspace) &&
    @execution.checked_preparation_add_product(inventory, workspace, 1L)
    is Some(workspace) &&
    @execution.execution_capacity(0L, workspace) is Some(extra) else {
    return None
  }
  // Only the new root/skeleton and its final wire are charged on retention.
  // Nested Artifacts remain the original already-backed borrows.
  @execution.add_execution_capacity(skeleton, extra)
}

///|
// Exact evidence vectors from the original inputs and one measuring writer.
// The receipt emitter opens only its root and small binding/evidence records
// as unordered objects; borrowed canonical subtrees use ordered frames.
fn native_local_effect_receipt_inventory(
  slots : Int64,
  depth : Int32,
) -> Int64? {
  let levels = depth.to_int64()
  guard @shape.collection_construction_extent({
      // Receipt and root validation carriers, evidence vectors/copies and
      // sort scratch; original CIDs/values are borrowed by all these arrays.
      records: 50L + 4L * slots + 9L * levels,
      record_references: 90L + 6L * slots + 16L * levels,
      record_words: 55L + 4L * slots + 12L * levels,
      reference_arrays: 19L,
      reference_items: 5L * slots + 3L * levels,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(input) &&
    @encode.measuring_writer_construction_extent(27, depth) is Some(writer) &&
    @encode.hash_writer_live_key_inventory(0, depth) is Some(comparison) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: input.record_headers +
    writer.record_headers +
    comparison.record_headers,
    reference_slots: input.reference_slots +
    writer.reference_slots +
    comparison.reference_slots,
    scalar_words: input.scalar_words +
    writer.scalar_words +
    comparison.scalar_words,
    owned_utf16_units: comparison.owned_utf16_units,
    owned_wire_bytes: comparison.owned_wire_bytes,
  })
}

///|
fn native_local_effect_receipt_body_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  inventory : Int64,
) -> @execution.ExecutionCapacity? {
  // The existing run_receipt seal adds one fixed self-CID field. Unlike the
  // Manifest issuer, it reads the complete emitted body with the normalizing
  // parser. Retain that actual full returned tree and wire.
  let sealed_bytes = Int64::min(max_bytes.to_int64(), bytes.to_int64() + 100L).to_int()
  let sealed_nodes = Int64::min(max_nodes.to_int64(), nodes.to_int64() + 1L).to_int()
  guard native_local_effect_canonical_body_capacity(
      sealed_bytes, sealed_nodes, depth,
    )
    is Some(body) &&
    @encode.text_writer_live_key_inventory(sealed_bytes, 27, depth)
    is Some(writer) &&
    @publication.protocol_wire_validation_construction_extent(
      sealed_nodes.to_int64(),
    )
    is Some(validation) &&
    @encode.hash_writer_live_key_inventory(0, depth) is Some(hash) &&
    @execution.preparation_representation_cost({
      record_headers: writer.record_headers +
      validation.record_headers +
      hash.record_headers,
      reference_slots: writer.reference_slots +
      validation.reference_slots +
      hash.reference_slots,
      scalar_words: writer.scalar_words +
      validation.scalar_words +
      hash.scalar_words,
      owned_utf16_units: writer.owned_utf16_units + hash.owned_utf16_units,
      owned_wire_bytes: hash.owned_wire_bytes,
    })
    is Some(canonical) &&
    @execution.checked_preparation_add_product(inventory, canonical, 1L)
    is Some(workspace) &&
    @execution.execution_capacity(0L, workspace) is Some(extra) else {
    return None
  }
  @execution.add_execution_capacity(body, extra)
}

///|
pub(all) enum NativeLocalEffectPublicationRecordsIssue {
  Manifest(@publication.ResultManifestIssuanceIssue)
  Normalization(@host.ClientEffectNormalizationIssue)
  Bindings(@host.ClientEffectReceiptBindingsIssue)
  Receipt(@publication.RunReceiptIssuanceIssue)
}

///|
/// Issue the manifest and receipt for the same captured Effect. The caller
/// retains the manifest before any later receipt failure and lends the
/// existing construction reservation when the capture needs measured funding.
pub fn issue_native_local_effect_publication_records(
  materials : @host.ClientEffectRunMaterials,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  source_observations : Array[@publication.RunEvidenceValue],
  models : Array[@publication.RunEvidenceValue],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retain_manifest : (@publication.PublicationContract) -> Unit,
  fund~ : ((@execution.ExecutionCapacity?) -> Bool)? = None,
  content_generations~ : Array[@publication.BoundContentGeneration] = [],
) -> Result[
  @publication.PublicationContract,
  NativeLocalEffectPublicationRecordsIssue,
] {
  let manifest_funding = fund.map(reserve => {
    let mut inventory = 0L
    let before_inventory = fn(count) {
      let capacity = native_local_effect_public_manifest_inventory(
        count, max_depth,
      )
      if reserve(
          capacity.bind(bytes => @execution.execution_capacity(0L, bytes)),
        ) {
        inventory = capacity.unwrap()
        true
      } else {
        false
      }
    }
    let before_material = fn(bytes, nodes, depth) {
      reserve(
        native_local_effect_public_manifest_capacity(
          definitions.length(),
          bytes,
          nodes,
          depth,
          max_bytes,
          max_nodes,
          inventory,
        ),
      )
    }
    (before_inventory, before_material)
  })
  let manifest = match
    @publication.issue_result_manifest(
      materials.run_definition,
      invocation,
      definitions,
      artifacts,
      max_bytes,
      max_nodes,
      max_depth,
      funding=manifest_funding,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Manifest(issue))
  }
  retain_manifest(manifest)
  let journal = match @host.restore_client_effect_run_normalization(materials) {
    Ok(value) => value
    Err(issue) => return Err(Normalization(issue))
  }
  if @host.client_effect_run_receipt_bindings(
      materials, max_bytes, max_nodes, max_depth,
    )
    is Err(issue) {
    return Err(Bindings(issue))
  }
  let receipt_funding = fund.map(reserve => {
    let mut inventory = 0L
    let before_inventory = fn(slots) {
      let capacity = native_local_effect_receipt_inventory(slots, max_depth)
      if reserve(
          capacity.bind(bytes => @execution.execution_capacity(0L, bytes)),
        ) {
        inventory = capacity.unwrap()
        true
      } else {
        false
      }
    }
    let before_material = fn(bytes, nodes, depth) {
      reserve(
        native_local_effect_receipt_body_capacity(
          bytes, nodes, depth, max_bytes, max_nodes, inventory,
        ),
      )
    }
    (before_inventory, before_material)
  })
  @publication.issue_effect_free_run_receipt(
    @host.client_effect_allowed_run_admission(materials.allowed),
    materials.run_definition,
    invocation,
    observation,
    definitions,
    artifacts,
    manifest,
    journal,
    [],
    [],
    source_observations,
    models,
    [],
    max_bytes,
    max_nodes,
    max_depth,
    content_generations~,
    funding=receipt_funding,
  ).map_err(issue => Receipt(issue))
}
