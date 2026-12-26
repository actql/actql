///|
/// The existing full Catalog recheck builds one name Map, then compares the
/// complete metadata values. Catalogs, keys, text and options remain borrowed;
/// derived equality creates no replacement values. Each Unit call returns
/// before the next request's check, so these private Maps do not accumulate.
/// The shared collection owner covers buckets/growth; the original control
/// owner separately retains its current/call and failed-prefix responsibilities.
pub fn effect_catalog_recheck_construction_capacity(
  max_properties : Int32,
) -> @execution.ExecutionCapacity? {
  if max_properties < 1 {
    return None
  }
  guard @shape.map_construction_extent(1L, max_properties.to_int64())
    is Some(workspace) else {
    return None
  }
  @execution.preparation_storage_capacity({
    retained: @execution.empty_preparation_units(),
    workspace: {
      ..@execution.empty_preparation_units(),
      record_headers: workspace.record_headers,
      reference_slots: workspace.reference_slots,
      scalar_words: workspace.scalar_words,
    },
  })
}

///|
/// Installing one UPDATE driver, its one managed recipe and the original
/// mapping lookup/target predicates. Catalogs, Mappings, limits and Site are
/// borrowed from the same parent. No per-Run requests or authority are owned
/// by this quote. Closed arrays include both initial/maximum quantity vectors,
/// 9 member operations, 15 row operations and 19 Credential selections.
pub fn effect_installation_construction_capacity(
  mappings : Int32,
  fields : Int32,
  resources : Int32,
  text_units : Int32,
) -> @execution.ExecutionCapacity? {
  @installed_effect.installed_binding_capacity(
    MappingIndex(
      mappings~,
      fields~,
      resources~,
      input_units=text_units,
      operation_units="hubspot:objects:batch-update.footprint".length(),
      observed_reads=18,
    ),
    methods=208,
    member_operations=9,
    row_operations=15,
    credentials=19,
  )
}

///|
fn hubspot_effect_body_limits_valid(limits : WriteBodyLimits) -> Bool {
  limits.max_input_bytes > 0 &&
  limits.max_nodes > 0 &&
  limits.max_depth > 0 &&
  limits.max_fields > 0 &&
  limits.max_name_bytes > 0 &&
  limits.max_value_nodes > 0 &&
  limits.max_value_text_bytes > 0 &&
  limits.max_comparison_work > 0 &&
  limits.max_output_bytes > 0 &&
  limits.max_output_nodes > 0 &&
  limits.max_output_depth > 0
}

///|
/// One original warm UPDATE row and its separate marker finalization, also
/// used by the cold row reconstruction. The same holder retains both logical
/// and marked requests and the once-built target-read request. JSON bodies,
/// typed cell checks, marker-body decoding and writer scratch do not escape.
pub fn effect_request_construction_capacity(
  body : WriteBodyLimits,
  request : RecordRequestLimits,
  read : RecordReadLimits,
  fields : Int32,
  field_units : Int32,
  binding_units : Int32,
) -> @execution.ExecutionCapacity? {
  if !hubspot_effect_body_limits_valid(body) ||
    request.max_rows < 1 ||
    request.max_rows > 100 ||
    request.max_properties < 1 ||
    request.max_trace_bytes < 1 ||
    request.max_body_bytes < 1 ||
    request.max_body_nodes < 1 ||
    request.max_body_depth < 1 ||
    read.max_rows < 1 ||
    read.max_rows > 100 ||
    read.max_properties < 1 ||
    read.max_columns < 1 ||
    read.max_request_bytes < 1 ||
    read.max_request_nodes < 1 ||
    read.max_request_depth < 1 ||
    fields < 1 ||
    fields > body.max_fields ||
    field_units < 1 ||
    binding_units < 1 {
    return None
  }
  @installed_effect.batch_record_request_capacity(
    {
      max_input_bytes: body.max_input_bytes,
      max_nodes: body.max_nodes,
      max_depth: body.max_depth,
    },
    {
      max_input_bytes: body.max_output_bytes,
      max_nodes: body.max_output_nodes,
      max_depth: body.max_output_depth,
    },
    {
      max_input_bytes: request.max_body_bytes,
      max_nodes: request.max_body_nodes,
      max_depth: request.max_body_depth,
    },
    {
      max_input_bytes: read.max_request_bytes,
      max_nodes: read.max_request_nodes,
      max_depth: read.max_request_depth,
    },
    value_nodes=body.max_value_nodes,
    name_bytes=body.max_name_bytes,
    value_text_bytes=body.max_value_text_bytes,
    fields~,
    field_units~,
    binding_units~,
  )
}

///|
/// Finalization borrows the original logical/native input and read request.
/// Only its marked Batch/Marker/result records, body and physical CID remain.
/// The original request workspace safely covers the narrower marker/encoder
/// prefix, including failure, without retaining or copying that input again.
pub fn effect_finalization_construction_capacity(
  body : WriteBodyLimits,
  request : RecordRequestLimits,
  read : RecordReadLimits,
  fields : Int32,
  field_units : Int32,
  binding_units : Int32,
) -> @execution.ExecutionCapacity? {
  guard effect_request_construction_capacity(
      body, request, read, fields, field_units, binding_units,
    )
    is Some(original) else {
    return None
  }
  @installed_effect.marked_batch_capacity(original, request.max_body_bytes)
}

///|
/// One complete target response projected into its typed before value and
/// guard. HTTP owns the original body; the first page decoder, envelope
/// decoder, typed cells, timestamp normalization and final writer are private
/// workspace. Only the returned Host row/value graph survives projection.
pub fn effect_target_construction_capacity(
  limits : ObjectPageLimits,
  output : @source.ParseLimits,
  fields : Int32,
  field_units : Int32,
  binding_units : Int32,
) -> @execution.ExecutionCapacity? {
  if !object_page_limits_valid(limits) ||
    limits.max_rows != 1 ||
    output.max_input_bytes < 1 ||
    output.max_nodes < 1 ||
    output.max_depth < 1 ||
    fields < 1 ||
    fields > limits.max_columns ||
    field_units < 1 ||
    binding_units < 1 {
    return None
  }
  @installed_effect.indexed_target_capacity(
    {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    },
    output,
    value_nodes=limits.max_value_nodes,
    value_text_bytes=limits.max_value_text_bytes,
    fields~,
    field_units~,
    binding_units~,
  )
}

///|
/// Native successful acknowledgement plus its small Host outcome. A partial,
/// malformed or non-success response retains its failed original prefix; this
/// quote neither classifies it nor settles a claim.
pub fn effect_response_construction_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  @installed_effect.indexed_rows_reply_capacity(bytes, nodes, depth)
}

///|
/// Reuse the complete existing initialization peak, but do not retain that
/// parser/sort/schema-export scratch after a successful Account observation.
pub fn effect_account_construction_capacity(
  body_bytes : Int32,
  portal_units : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @execution.ExecutionCapacity? {
  guard account_initialization_construction_capacity(
      body_bytes, 0, portal_units, max_bytes, max_nodes, max_depth,
    )
    is Some(peak) &&
    @execution.preparation_layout_units(
      [Records(1L, headers=4L, references=8L, words=2L)],
      [OwnedText(portal_units.to_int64(), copies=1L), OwnedText(64L, copies=1L)],
    )
    is Some(account) &&
    @execution.preparation_retained_capacity([account]) is Some(retained) &&
    @execution.add_execution_capacity(
      retained,
      @execution.project_preparation_capacity(peak, PeakAsWorkspace),
    )
    is Some(result) else {
    return None
  }
  Some(result)
}

///|
/// ProjectProperties/recheck retains the Catalog, not a derived ObjectSchema.
/// Its unchanged full byte-only fallback uses the same native Property role
/// as Source rechecks; received-body geometry bounds native output objects
/// and parser workspace.
pub fn effect_metadata_construction_capacity(
  body_bytes : Int32,
  object_units : Int32,
  limits : PropertyLimits,
) -> @execution.ExecutionCapacity? {
  effect_metadata_capacity_with_geometry(body_bytes, object_units, limits, None)
}

///|
/// The same provider-owned preflight supplies sizing DATA only. Opaque Source
/// cursors remain in that provider and transfer once after original growth.
pub fn effect_metadata_observed_construction_capacity(
  body_bytes : Int32,
  object_units : Int32,
  limits : PropertyLimits,
  data : Array[Int32],
) -> @execution.ExecutionCapacity? {
  guard property_response_geometry_data(data, body_bytes) is Some(geometry) else {
    return None
  }
  effect_metadata_capacity_with_geometry(
    body_bytes, object_units, limits, geometry,
  )
}

///|
fn effect_metadata_capacity_with_geometry(
  body_bytes : Int32,
  object_units : Int32,
  limits : PropertyLimits,
  geometry : @source.JsonSourceGeometry?,
) -> @execution.ExecutionCapacity? {
  guard property_observation_construction_capacity(
      body_bytes, object_units, limits, geometry,
    )
    is Some(peak) &&
    property_catalog_retained_units(
      body_bytes,
      object_units,
      limits,
      object_bound?=geometry.map(g => g.objects),
    )
    is Some(output) &&
    @execution.preparation_retained_capacity([output]) is Some(catalog) &&
    property_response_staging_capacity() is Some(staging) &&
    @execution.json_source_preflight_capacity(limits.max_bytes)
    is Some(preflight) &&
    effect_metadata_disposed_construction_capacity() is Some(host) &&
    @execution.add_execution_capacity(staging, host) is Some(staging) else {
    return None
  }
  // The initial byte-zero extent prepays the bounded text/preflight before
  // actual response sizing. That SAME cursor's grammar/projection follows;
  // the two workspace alternatives do not overlap. All failed prefixes stay
  // on this original token and its completed projection alone returns scratch.
  // During projection the Catalog borrows value Strings from the SAME
  // parsed/admitted tree (decode.text returns Text(value) directly). The
  // parser quote already owns that full text envelope. Catalog headers,
  // references, final digest and the separately decoded input String remain
  // coheld, but those borrowed values are not another body-sized copy.
  // Keep the complete eventual Catalog retention above and Source Reader's
  // independent failed-prefix envelope unchanged; refine only this Effect
  // constructor's simultaneous execution peak, using the shared unit owner.
  guard @execution.preparation_borrowed_text_capacity(
      catalog,
      preflight,
      peak,
      body_bytes.to_int64(),
    )
    is Some(complete) else {
    return None
  }
  @execution.add_execution_capacity(complete, staging)
}

///|
/// After the Unit check and cursor retirement, outer async Reader frames can
/// still borrow the small project/prepare/retire closures until they return.
/// Preserve those carriers; only Catalog/parser/staging material is disposed.
pub fn effect_metadata_disposed_construction_capacity() -> @execution.ExecutionCapacity? {
  @execution.preparation_workspace_capacity(
    {
      record_headers: 8L,
      reference_slots: 32L,
      scalar_words: 4L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    [],
  )
}
