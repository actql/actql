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
  guard max_properties > 0 else { return None }
  @installed_effect.codec_capacity(Layout([], []), transform=[
    Layout([Maps(1L, maps=1L, entries=max_properties.to_int64())], []),
  ])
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
  let f = fields.to_int64()
  let b = body.max_input_bytes.to_int64()
  let output = body.max_output_bytes.to_int64()
  let batch = request.max_body_bytes.to_int64()
  let read_bytes = read.max_request_bytes.to_int64()
  // Original value, selector and marked string-property decoders execute
  // sequentially. A complete maximum decoder covers their failure prefixes;
  // the retained body documents above coexist with that private decoder.
  let parse_bytes = Int32::max(body.max_input_bytes, request.max_body_bytes)
  let parse_nodes = Int32::min(
    parse_bytes,
    Int32::max(body.max_nodes, request.max_body_nodes),
  )
  let parse_depth = Int32::max(body.max_depth, request.max_body_depth)
  let values = Int32::min(parse_bytes, body.max_value_nodes).to_int64()
  @installed_effect.codec_capacity(
    Layout(
      [
        // Body, selector, batches, marker, read request and finalization envelopes.
        Records(1L, headers=48L, references=192L, words=32L),
        Records(f, headers=0L, references=8L, words=0L),
      ],
      [
        // The marked body is a new document. Installed names remain borrowed.
        OwnedText(output, copies=3L),
        OwnedText(batch, copies=1L),
        OwnedText(b, copies=3L),
        OwnedText(read_bytes, copies=1L),
        OwnedText(71L, copies=1L),
      ],
    ),
    receive=[Indexed(parse_bytes, parse_nodes, parse_depth)],
    transform=[
      ObjectFields(fields, body.max_name_bytes, emission_nodes=fields),
      Layout(
        [
          // Object/field/target lookup Results, cursor alternatives, sorted names,
          // request/marker argument vectors and the active typed-cell comparison.
          // The two checked cell forests have at most V nodes each; their source
          // input and output text are disjoint fields, never F full input copies.
          Records(1L, headers=48L, references=96L, words=64L),
          Records(f, headers=20L, references=32L, words=20L),
          Records(values, headers=4L, references=8L, words=4L),
          ReferenceArrays(1L, arrays=16L, items=64L),
          ReferenceArrays(f, arrays=0L, items=12L),
          ReferenceArrays(values, arrays=0L, items=4L),
          ScalarArrays(1L, arrays=4L, items=0L),
          ScalarArrays(b, arrays=0L, items=4L),
          ScalarArrays(values, arrays=0L, items=4L),
          Maps(1L, maps=8L, entries=0L),
          Maps(f, maps=0L, entries=4L),
          Maps(values, maps=0L, entries=1L),
        ],
        [
          // Logical and physical preimages can precede the final output check.
          // Charge the full nested escaping prefix even on a failed request.
          OwnedText(b, copies=12L),
          OwnedText(batch, copies=12L),
          OwnedText(binding_units.to_int64(), copies=12L),
          OwnedText(field_units.to_int64(), copies=12L),
          OwnedText(body.max_value_text_bytes.to_int64(), copies=4L),
          OwnedText(4096L, copies=1L),
          OwnedWire(b, copies=2L),
          OwnedWire(batch, copies=2L),
        ],
      ),
    ],
    write=[
      TextCopies(
        body.max_output_bytes,
        body.max_output_nodes,
        body.max_output_depth,
        copies=2,
        held=0,
      ),
      Text(body.max_input_bytes, body.max_nodes, body.max_depth),
      TextCopies(
        request.max_body_bytes,
        request.max_body_nodes,
        request.max_body_depth,
        copies=2,
        held=0,
      ),
      Text(
        read.max_request_bytes,
        read.max_request_nodes,
        read.max_request_depth,
      ),
      Digest(0, 0),
    ],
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
  @installed_effect.codec_capacity(
    Layout([Records(1L, headers=8L, references=48L, words=8L)], [
      OwnedText(request.max_body_bytes.to_int64(), copies=1L),
      OwnedText(71L, copies=1L),
    ]),
    workspace_of=original,
  )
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
  let bytes = limits.max_bytes
  let nodes = Int32::min(bytes, limits.max_nodes)
  let values = Int32::min(bytes, limits.max_value_nodes).to_int64()
  let f = fields.to_int64()
  guard @execution.preparation_writer_bound(
      output.max_input_bytes,
      [(f, 64L), (1024L, 1L)],
      escaped_utf16=[(bytes.to_int64(), 1L), (field_units.to_int64(), 1L)],
    )
    is Some(output_bytes) &&
    @execution.preparation_writer_bound(output.max_nodes, [
      (bytes.to_int64(), 2L),
      (f, 4L),
      (16L, 1L),
    ])
    is Some(output_nodes) &&
    @execution.preparation_writer_bound(
      limits.max_value_text_bytes,
      [(f, 64L)],
      escaped_utf16=[(bytes.to_int64(), 1L)],
    )
    is Some(value_text) else {
    return None
  }
  let indexed = @installed_effect.CodecRead::Indexed(
    bytes,
    nodes,
    limits.max_depth,
  )
  @installed_effect.codec_capacity(
    Layout(
      [
        Records(1L, headers=8L, references=16L, words=8L),
        Records(output_nodes.to_int64(), headers=1L, references=2L, words=1L),
      ],
      [
        OwnedText(output_bytes.to_int64(), copies=1L),
        OwnedText(field_units.to_int64(), copies=1L),
        OwnedText(71L, copies=1L),
      ],
    ),
    receive=[indexed, indexed],
    transform=[
      Layout(
        [
          // Page/record/cell views, checked values and recheck/selector maps. One
          // row per physical child; malformed wider responses stop before admission.
          Records(1L, headers=64L, references=96L, words=48L),
          Records(f, headers=24L, references=40L, words=24L),
          Records(values, headers=4L, references=8L, words=4L),
          ReferenceArrays(1L, arrays=12L, items=48L),
          ReferenceArrays(f, arrays=0L, items=8L),
          ReferenceArrays(values, arrays=0L, items=4L),
          ScalarArrays(1L, arrays=4L, items=0L),
          ScalarArrays(bytes.to_int64(), arrays=0L, items=4L),
          Maps(1L, maps=8L, entries=0L),
          Maps(nodes.to_int64(), maps=0L, entries=2L),
          Maps(f, maps=0L, entries=4L),
        ],
        [
          // Split arrays, normalized Decimal and UTC text, the canonical row
          // and the exact guard preimage end before the target escapes.
          OwnedText(value_text.to_int64(), copies=4L),
          OwnedText(output_bytes.to_int64(), copies=8L),
          OwnedText(binding_units.to_int64(), copies=6L),
          OwnedText(1024L, copies=1L),
          OwnedWire(output.max_input_bytes.to_int64(), copies=1L),
        ],
      ),
    ],
    write=[
      Text(output_bytes, output_nodes, Int32::min(output.max_depth, 6)),
      Digest(0, 0),
    ],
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
  guard bytes > 0 && nodes > 0 && depth > 0 else { return None }
  let count = Int32::min(bytes, nodes)
  let rows = count.to_int64()
  let text = bytes.to_int64()
  @installed_effect.codec_capacity(
    Layout([Records(1L, headers=8L, references=16L, words=4L)], [
      OwnedText(text, copies=1L),
    ]),
    receive=[Indexed(bytes, count, depth)],
    transform=[
      Layout(
        [
          Records(1L, headers=48L, references=64L, words=32L),
          Records(rows, headers=8L, references=12L, words=8L),
          ReferenceArrays(1L, arrays=8L, items=24L),
          ReferenceArrays(rows, arrays=0L, items=4L),
          Maps(1L, maps=4L, entries=0L),
          Maps(rows, maps=0L, entries=2L),
        ],
        [OwnedText(text, copies=1L)],
      ),
    ],
    write=[Digest(0, 0)],
  )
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
  @installed_effect.numeric_identity_capacity(
    body_bytes,
    0,
    portal_units,
    max_bytes,
    max_nodes,
    max_depth,
    retain_identity=true,
  )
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
  @installed_effect.option_recheck_capacity(
    body_bytes,
    object_units,
    limits.catalog_limits(),
    None,
  )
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
  @installed_effect.option_recheck_capacity(
    body_bytes,
    object_units,
    limits.catalog_limits(),
    geometry,
  )
}

///|
/// After the Unit check and cursor retirement, outer async Reader frames can
/// still borrow the small project/prepare/retire closures until they return.
/// Preserve those carriers; only Catalog/parser/staging material is disposed.
pub fn effect_metadata_disposed_construction_capacity() -> @execution.ExecutionCapacity? {
  @installed_effect.retired_reader_capacity()
}
