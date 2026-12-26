///|
// columns_of owns the parsed schema, all element Cursors, Column/name arrays,
// and each three-field closed view. The immutable schema has already passed
// the SAME original configuration codec; its actual byte/count metadata is
// supplied by the installer, never a user capacity or a new schema verdict.
fn sheets_column_construction(
  schema_bytes : Int32,
  columns : Int32,
  depth : Int32,
) -> @installed_effect.PreparationRepresentationUnits? {
  let nodes = 1 + 4 * columns
  let cursor = @decode.cursor_construction_extent()
  let child = @decode.indexed_child_construction_extent()
  guard @installed_effect.preparation_json_input_units(
      schema_bytes,
      nodes,
      depth,
      PreservingAdmission,
    )
    is Some(parsed) &&
    @decode.closed_object_field_construction_extent(Some(3), 3, 1L)
    is Some(view) &&
    @installed_effect.preparation_layout_units(
      [
        // Column decoding encodes the original String before the byte check.
        Records(1L, headers=1L, references=0L, words=0L),
        Records(columns.to_int64(), headers=1L, references=1L, words=2L),
        Instances(columns.to_int64(), cursor, copies=1L),
        Instances(columns.to_int64(), child, copies=3L),
        Instances(columns.to_int64(), view, copies=1L),
        ReferenceArrays(1L, arrays=3L, items=0L),
        ReferenceArrays(columns.to_int64(), arrays=0L, items=3L),
      ],
      [OwnedWire(schema_bytes.to_int64(), copies=1L)],
    )
    is Some(layout) else {
    return None
  }
  @installed_effect.compose_preparation_representation([parsed, layout])
}

///|
// check_target borrows the full supplied sheets Array and keeps its IDs
// beside the private parser tree. Every object Map borrows original fields. The
// TOTAL nodes bound covers all entries, including invalid response width;
// root/sheet/properties/grid are at most four live maps. Earlier loop maps do
// not escape. No permitted-field count replaces arbitrary input fields. Lookup
// and one failure path are sequential fixed controls, not N copied paths.
pub fn sheets_target_projection_construction(
  nodes : Int32,
  _depth : Int32,
) -> @installed_effect.PreparationRepresentationUnits? {
  let n = nodes.to_int64()
  @installed_effect.preparation_layout_units(
    [
      // Root, sheet and grid views share at most sixteen lookup controls.
      // Parser failure paths already belong to the input inventory.
      Records(1L, headers=16L, references=16L, words=16L),
      ScalarArrays(1L, arrays=1L, items=0L),
      ScalarArrays(n, arrays=0L, items=1L),
      Maps(1L, maps=4L, entries=0L),
      Maps(n, maps=0L, entries=1L),
    ],
    [],
  )
}

///|
/// Native append constructor DATA for the existing standard four-role owner.
/// Actual selected schema geometry and existing implementation/input limits
/// arrive unchanged from the installer. This neither constructs a business
/// request nor grants capacity, I/O, retries, permission or cleanup.
/// The return stays opaque through JS into the SAME typed Core composer.
/// Order: write request, absent GET body, write response, metadata response.
pub fn sheets_append_construction_profile(
  schema_bytes : Int32,
  columns : Int32,
  input_wire_bytes : Int32,
  request_bytes : Int32,
  response_bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Array[
  (
    @installed_effect.ExecutionCapacity,
    @installed_effect.ParseLimits?,
    @installed_effect.ParseLimits?,
  ),
]? {
  sheets_append_request_construction_profile(
    schema_bytes, columns, input_wire_bytes, nodes, depth, request_bytes, response_bytes,
    nodes, depth,
  )
}

///|
// Actual same-Request proposal bounds were enforced before the provider call.
// Keep those inputs separate from arbitrary physical response geometry.

pub fn sheets_append_request_construction_profile(
  schema_bytes : Int32,
  columns : Int32,
  input_wire_bytes : Int32,
  input_nodes : Int32,
  input_depth : Int32,
  request_bytes : Int32,
  response_bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Array[
  (
    @installed_effect.ExecutionCapacity,
    @installed_effect.ParseLimits?,
    @installed_effect.ParseLimits?,
  ),
]? {
  if schema_bytes < 1 ||
    columns < 1 ||
    columns > 64 ||
    input_wire_bytes < 1 ||
    input_nodes < 1 ||
    input_depth < 1 ||
    request_bytes < 1 ||
    response_bytes < 1 ||
    nodes < 1 ||
    depth < 1 ||
    depth == 2147483647 {
    return None
  }
  let c = columns.to_int64()
  // SAME document builder as append_request, with no cells. The longest
  // existing cell-key branch and fixed Int32 sheet ID bound the fixed text;
  // values/Unicode are original input borrows, never a synthetic accepted row.
  let fixed = @catalog.append_request_document(2147483647, [])
    .stringify()
    .length()
  let cell = @catalog.literal_cell_document(Text, Json("x"))
    .unwrap()
    .stringify()
    .length()
  let input = input_wire_bytes.to_int64()
  guard @installed_effect.preparation_count([
      (fixed.to_int64(), 1L),
      (cell.to_int64() + 26L, c),
    ])
    is Some(fixed_units) &&
    @installed_effect.preparation_count([(fixed_units, 1L)], escaped_utf16=[
      (input, 1L),
    ])
    is Some(inner) &&
    @installed_effect.preparation_count(
      [
        ("{\"body\":\"\"}".length().to_int64(), 1L),
        (fixed_units, 2L),
        (input, 1L),
      ],
      escaped_utf16=[(input, 1L)],
    )
    is Some(outer) &&
    outer <= 2147483647L &&
    inner <= 2147483647L else {
    return None
  }
  let body_nodes = 9 + 3 * columns
  // Only an exact closed scalar-row width reaches the borrowed field Map.
  // Full arbitrary malformed input remains funded by its private parser.
  // Outgoing validation instead consumes the SAME closed literal forest:
  // exactly9+3C nodes, depth<=9, and only after its byte check succeeded.
  guard sheets_column_construction(schema_bytes, columns, depth) is Some(schema) &&
    @shape.collection_layout_extent([
      Maps(1L, maps=1L, entries=0L),
      Maps(c, maps=0L, entries=1L),
    ])
    is Some(row_view) &&
    @installed_effect.preparation_layout_units(
      [
        // Original row and both body encodings coexist before outgoing
        // admission, including a prefix that exceeds the later HTTP limit.
        Records(1L, headers=3L, references=0L, words=0L),
        // Native Json scalar variants and lookup/branch result carriers.
        // The values Array owns references; no decoded Cursor is copied here.
        Records(c, headers=2L, references=2L, words=2L),
        ReferenceArrays(1L, arrays=1L, items=0L),
        ReferenceArrays(c, arrays=0L, items=1L),
      ],
      [OwnedWire(input, copies=3L), OwnedWire(inner, copies=6L)],
    )
    is Some(values) &&
    @installed_effect.preparation_json_tree_units(
      body_nodes,
      6 + 2 * columns,
      4 + 2 * columns,
      3,
      0L,
    )
    is Some(forest) &&
    @installed_effect.preparation_json_writer_units(
      inner.to_int(),
      body_nodes,
      9,
    )
    is Some(inner_writer) &&
    @installed_effect.preparation_json_writer_units(outer.to_int(), 4, 2)
    is Some(outer_writer) &&
    @installed_effect.preparation_json_input_units(
      Int32::min(request_bytes, inner.to_int()),
      body_nodes,
      9,
      PreservingAdmission,
    )
    is Some(outgoing) &&
    @installed_effect.preparation_json_input_units(
      request_bytes,
      nodes,
      depth,
      SourceLiteral,
    )
    is Some(row_input) &&
    @installed_effect.preparation_json_input_units(
      response_bytes,
      nodes,
      depth,
      SourceLiteral,
    )
    is Some(response_input) &&
    // Only the result String survives each synchronous export. The schema,
    // parser, native tree and writer coexist until that export returns.
    @installed_effect.preparation_workspace_capacity(
      @installed_effect.preparation_string_units(outer),
      [
        schema,
        @installed_effect.preparation_collection_units(row_view),
        values,
        forest,
        inner_writer,
        outer_writer,
        outgoing,
        row_input,
      ],
    )
    is Some(write) &&
    sheets_target_projection_construction(nodes, depth) is Some(target) else {
    return None
  }
  // The actual response exports have no unbounded provider text. This wider
  // ORIGINAL issue projection also covers every metadata-refusal branch.
  let refusal = (
      {
        "refused": sheets_issue_json(
          MissingEffectiveValue(row=2147483647, column=""),
        ),
      } : Json)
    .stringify()
    .length()
  let response_export : @installed_effect.ParseLimits = {
    max_input_bytes: refusal,
    max_nodes: 5,
    max_depth: 2,
  }
  guard @installed_effect.preparation_json_writer_units(refusal, 5, 2)
    is Some(reply_writer) &&
    // Append shares the same private fresh-Source acknowledgement classifier.
    // Metadata borrows its same complete private parse below.
    sheets_range_response_capacity(response_bytes, nodes, depth) is Some(reply) &&
    @installed_effect.preparation_workspace_capacity(
      @installed_effect.preparation_string_units(refusal.to_int64()),
      [schema, response_input, target, reply_writer],
    )
    is Some(metadata) else {
    return None
  }
  // Native quantities above already own the exact non-normalizing byte
  // parsers. None requests no ADDITIONAL generic normalizing input inventory;
  // it does not assert that these native functions have no physical input.
  Some([
    (
      write,
      None,
      Some({ max_input_bytes: outer.to_int(), max_nodes: 5, max_depth: 2, }),
    ),
    (@installed_effect.execution_capacity(0L, 0L).unwrap(), None, None),
    (reply, None, Some(response_export)),
    (metadata, None, Some(response_export)),
  ])
}

///|
/// Additional standard Source constructor DATA only. The existing reader
/// already owns raw response parsing, provider rows and output-row workspace.
/// This adds BOTH schema decoders, fixed grid request/output builders, Host
/// literal decode and body encoding before the existing HTTP size refusal.
/// It neither validates a range nor grants Source or Credential authority.
pub fn sheets_grid_read_construction_capacity(
  schema_bytes : Int32,
  columns : Int32,
  sheet_id : Int32,
  start_row : Int32,
  end_row : Int32,
  start_column : Int32,
  end_column : Int32,
) -> @installed_effect.ExecutionCapacity? {
  if schema_bytes < 1 || columns < 1 || columns > 64 {
    return None
  }
  let body = @catalog.read_request_document({
    sheet_id,
    start_row,
    end_row,
    start_column,
    end_column,
  }).stringify()
  let output = ({ "body": Json(body) } : Json).stringify()
  let b = body.length()
  let refused = ({ "refused": sheets_issue_json(BudgetExceeded) } : Json).stringify()
  let o = Int32::max(output.length(), refused.length())
  guard sheets_column_construction(schema_bytes, columns, 2) is Some(schema) &&
    @installed_effect.preparation_json_input_units(
      b,
      10,
      4,
      PreservingAdmission,
    )
    is Some(validation) &&
    @installed_effect.preparation_json_writer_units(b, 10, 4)
    is Some(body_writer) &&
    @installed_effect.preparation_json_writer_units(o, 5, 2)
    is Some(output_writer) &&
    @installed_effect.preparation_json_input_units(o, 5, 2, SourceLiteral)
    is Some(host) &&
    @installed_effect.preparation_layout_units(
      [Records(1L, headers=2L, references=0L, words=0L)],
      [OwnedText(schema_bytes.to_int64(), copies=1L)],
      base=host,
    )
    is Some(envelope) &&
    @installed_effect.preparation_layout_units(
      [],
      [OwnedWire(b.to_int64(), copies=2L)],
      base=envelope,
    )
    is Some(encoding) &&
    // The page reader keeps the schema, request and projection after
    // columns, parser and writer workspaces have ended.
    @installed_effect.preparation_layout_units(
      [],
      [OwnedText(b.to_int64(), copies=1L), OwnedText(o.to_int64(), copies=1L)],
      base=envelope,
    )
    is Some(output) else {
    return None
  }
  @installed_effect.preparation_closed_capacity(
    [schema, schema, validation, body_writer, output_writer, encoding],
    [output],
  )
}

///|
/// Original range/clear declaration constructor only. The fixed document
/// shapes come from their SAME Catalog builders; native Source/index, JSON
/// trees, NFC identity copies, writers, escaped outputs and Host parser overlap
/// are composed here before those original builders run. No Command, Catalog,
/// permission, current observation or reservation is issued by this quote.
pub fn sheets_range_declaration_construction_capacity(
  schema_bytes : Int32,
  columns : Int32,
  range_bytes : Int32,
  connector_bytes : Int32,
  declared_bytes : Int32,
) -> @installed_effect.ExecutionCapacity? {
  if range_bytes < 1 || declared_bytes < 1 {
    return None
  }
  guard @catalog.range_declaration_construction_bounds(
      schema_bytes, columns, connector_bytes,
    )
    is Some(command) else {
    return None
  }
  let d = declared_bytes.to_int64()
  let c = command.bundle_bytes.to_int64()
  // The old declaration embeds its Catalog/contracts as strings. Their
  // aggregate decoded input is <=the original declared wire (including keys
  // and escaping). Parse that whole inner forest conservatively as well.
  // The final Catalog and the declared contract list both retain the added
  // contracts. Two complete input forests cover that duplication. New
  // Catalog/contract/Command strings add one JSON quoting layer: <=7 units
  // per original UTF16 unit, including escaped control characters.
  guard @installed_effect.preparation_count(
      [
        ("{\"command_bodies\":[\"\"]}".length().to_int64(), 1L),
        (d, 2L),
        (c, 2L),
      ],
      escaped_utf16=[(d, 2L), (c, 2L)],
    )
    is Some(result) &&
    @installed_effect.preparation_count([
      (d, 1L),
      (command.bundle_nodes.to_int64(), 1L),
    ])
    is Some(native_nodes) &&
    @installed_effect.preparation_count([(d, 8L), (c, 8L)])
    is Some(normalized_units) &&
    result <= 2147483647L &&
    native_nodes <= 2147483647L &&
    normalized_units <= 2147483647L else {
    return None
  }
  let n = native_nodes.to_int()
  // The native body parser itself rejects depths beyond32. An outer declared
  // view adds no more than its own bounded envelope beside the inner forest.
  let depth = 32
  guard sheets_column_construction(schema_bytes, columns, depth) is Some(schema) &&
    @installed_effect.preparation_json_input_units(
      range_bytes,
      6,
      1,
      PreservingAdmission,
    )
    is Some(range_input) &&
    @installed_effect.preparation_json_input_units(
      declared_bytes,
      declared_bytes,
      depth,
      PreservingAdmission,
    )
    is Some(declared) &&
    @installed_effect.preparation_json_input_units(
      command.bundle_bytes,
      command.bundle_nodes,
      command.bundle_depth,
      PreservingAdmission,
    )
    is Some(bundle) &&
    // range_configuration_value normalizes the ORIGINAL decoded key/value
    // strings, bounded by the two input wires. Returned NFC text is retained
    // separately below; it is not another expanded normalization input.
    @installed_effect.preparation_normalization_units(
      (d + c).to_int(),
      scratch_only=true,
    )
    is Some((normalization, _)) &&
    @installed_effect.preparation_json_writer_units(result.to_int(), n, depth)
    is Some(writer) &&
    @installed_effect.preparation_json_input_units(
      result.to_int(),
      n,
      depth,
      SourceLiteral,
    )
    is Some(host) &&
    @installed_effect.preparation_native_json_units(
      0,
      n,
      GrowingJsonWithPayload,
    )
    is Some(native_json) &&
    @installed_effect.preparation_layout_units(
      [
        // One of six output families uses the active writer. Earlier strings
        // and per-contract wrappers survive with the complete declaration.
        Records(native_nodes, headers=1L, references=1L, words=0L),
        Records(1L, headers=6L, references=6L, words=0L),
      ],
      [OwnedText(result, copies=5L), OwnedText(normalized_units, copies=1L)],
      base=normalization,
    )
    is Some(outputs) &&
    @installed_effect.preparation_layout_units(
      [],
      [
        OwnedText(result, copies=1L),
        OwnedWire(d, copies=1L),
        OwnedWire(c, copies=1L),
        OwnedWire(schema_bytes.to_int64(), copies=1L),
        OwnedWire(range_bytes.to_int64(), copies=1L),
      ],
      base=host,
    )
    is Some(envelope) &&
    @installed_effect.preparation_retained_capacity([
      // Outer declaration, embedded catalog and parsed native bundle.
      schema, range_input, declared, declared, bundle,
      // Original JSON, normalized identity and canonical projection coexist.
       native_json, native_json, native_json, outputs, writer, envelope,
    ])
    is Some(peak) &&
    @installed_effect.execution_capacity_inventory(
      [
        // Returned Host definition forest plus the final outer declaration.
        // Replacing catalog/CID Strings adds no node; two new contract
        // Strings and command_bodies key/Array/String add five. The shared
        // commands Array, projected record and prepared record add three.
        { unit: ValueNodeSlots, count: native_nodes, copies: 1, },
        { unit: ValueNodeSlots, count: 8L, copies: 1, },
        // Final wire, its parsed declaration text, parsed definition text,
        // and the original captured columns/range wires remain co-held.
        { unit: DecodedTextBytes, count: result, copies: 2, },
        { unit: DecodedTextBytes, count: c, copies: 1, },
        { unit: DecodedTextBytes, count: schema_bytes.to_int64(), copies: 1, },
        { unit: DecodedTextBytes, count: range_bytes.to_int64(), copies: 1, },
      ],
      [],
      RetainedAlongsideExecution,
    )
    is Some(output) else {
    return None
  }
  @installed_effect.preparation_branch_capacity(
    [peak, output],
    outputs=Some([output]),
  )
}

///|
/// The original Source Reference constructor outlives individual Readers.
/// Its full native/Host peak is retained on the original Source initializer;
/// the per-Run Reader quote never supplies this installation lifetime.
pub fn sheets_range_reference_construction_capacity(
  origin_bytes : Int32,
  spreadsheet_bytes : Int32,
) -> @installed_effect.ExecutionCapacity? {
  guard @catalog.range_reference_construction_bounds(
      origin_bytes, spreadsheet_bytes,
    )
    is Some(bounds) else {
    return None
  }
  let bytes = bounds.identity_bytes
  let nodes = bounds.identity_nodes
  let depth = bounds.identity_depth
  guard @installed_effect.preparation_normalization_units(bytes)
    is Some((normalization, _)) &&
    @installed_effect.preparation_json_writer_units(bytes, nodes, depth)
    is Some(identity_writer) &&
    @installed_effect.preparation_json_writer_units(
      bounds.reference_bytes,
      bounds.reference_nodes,
      1,
    )
    is Some(reference_writer) &&
    @installed_effect.preparation_json_input_units(
      bounds.reference_bytes,
      bounds.reference_nodes,
      1,
      SourceLiteral,
    )
    is Some(host) &&
    @installed_effect.preparation_native_json_units(0, nodes, GrowingJson)
    is Some(identity_json) &&
    @installed_effect.preparation_layout_units(
      [],
      [
        OwnedText(bytes.to_int64(), copies=1L),
        OwnedWire(bytes.to_int64(), copies=2L),
        OwnedWire(32L, copies=2L),
        OwnedWire(71L, copies=4L),
      ],
      base=normalization,
    )
    is Some(identity) &&
    @installed_effect.preparation_layout_units(
      [
        Records(1L, headers=4L, references=0L, words=0L),
        Records(
          bounds.reference_nodes.to_int64(),
          headers=0L,
          references=1L,
          words=0L,
        ),
      ],
      [
        OwnedText(bounds.reference_bytes.to_int64(), copies=1L),
        OwnedText(bytes.to_int64(), copies=1L),
        OwnedText(71L, copies=4L),
        OwnedWire(bounds.reference_bytes.to_int64(), copies=1L),
        OwnedWire(bytes.to_int64(), copies=1L),
      ],
      base=host,
    )
    is Some(reference) else {
    return None
  }
  @installed_effect.preparation_retained_capacity([
    identity_json, identity_json, identity_json, identity_json, identity, identity_writer,
    identity_writer, reference_writer, reference,
  ])
}

///|
/// The installed range/clear Source supports BOTH the original grid rows and
/// the one-reference metadata read. Those native callbacks are alternatives in
/// one Reader, so take their per-dimension maximum, not two live full parses.
/// The common preserving Reader still supplies received Bytes, Source/index,
/// provider page/output and failed-response overlap at the unchanged bounds.
pub fn sheets_range_read_construction_capacity(
  schema_bytes : Int32,
  columns : Int32,
  sheet_id : Int32,
  start_row : Int32,
  end_row : Int32,
  start_column : Int32,
  end_column : Int32,
  nodes : Int32,
  depth : Int32,
) -> @installed_effect.ExecutionCapacity? {
  if nodes < 1 || depth < 1 || depth == 2147483647 {
    return None
  }
  let reply_bytes = ({ "refused": sheets_issue_json(BudgetExceeded) } : Json)
    .stringify()
    .length()
  guard sheets_grid_read_construction_capacity(
      schema_bytes, columns, sheet_id, start_row, end_row, start_column, end_column,
    )
    is Some(grid) &&
    sheets_column_construction(schema_bytes, columns, depth) is Some(schema) &&
    sheets_target_projection_construction(nodes, depth) is Some(target) &&
    @installed_effect.preparation_json_writer_units(reply_bytes, 5, 2)
    is Some(writer) &&
    @installed_effect.preparation_json_input_units(
      reply_bytes,
      5,
      2,
      SourceLiteral,
    )
    is Some(host) else {
    return None
  }
  guard @installed_effect.preparation_layout_units(
      [Records(1L, headers=2L, references=3L, words=0L)],
      [OwnedText(schema_bytes.to_int64(), copies=1L)],
      base=host,
    )
    is Some(envelope) &&
    @installed_effect.preparation_retained_capacity([
      schema,
      target,
      writer,
      { ..envelope, owned_wire_bytes: schema_bytes.to_int64(), },
    ])
    is Some(metadata) &&
    // The Source initializer retains the target. Metadata returns no maps
    // or ID vector alongside the response.
    @installed_effect.preparation_retained_capacity([
      envelope,
      {
        ..@installed_effect.empty_preparation_units(),
        owned_utf16_units: reply_bytes.to_int64(),
      },
    ])
    is Some(output) else {
    return None
  }
  @installed_effect.preparation_branch_capacity(
    [grid, metadata],
    outputs=Some([grid, output]),
  )
}
