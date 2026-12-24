///|
/// Selected JSON-page reader representation. Inputs are rejection bounds,
/// never Ledger limits, permission, reservations or runtime heap measurements.
/// The original acquisition still reserves this declaration on its B parent.
pub fn installed_source_reader_policy() -> Array[Int32] {
  let preparation = @publication_host.client_standard_program_preparation_limits()
  let values = @publication_host.client_standard_values_sequence_limits()
  [
    preparation.checking.input.tree.max_string_bytes,
    preparation.checking.compilation.structure.bindings,
    values.max_cells / values.max_rows,
  ]
}

///|
/// One response's Source-owned non-ASCII parser, exact indexed admission and
/// key-normalization workspace. The original received Bytes are borrowed;
/// parse_json_bytes owns a separate decoded String. No ASCII eligibility or
/// string-value normalization is inferred, and no capacity is granted here.
fn installed_source_response_workspace(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.PreparationRepresentationUnits? {
  installed_source_response_workspace_with_key_extent(
    bytes, nodes, depth, bytes, bytes,
  )
}

///|
fn installed_source_response_workspace_with_key_extent(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  key_bytes : Int32,
  largest_key_bytes : Int32,
) -> @execution.PreparationRepresentationUnits? {
  guard @source.json_literal_construction_extent(bytes, nodes, depth)
    is Some(literal) &&
    scalar_snapshot_name_normalization_layout(largest_key_bytes)
    is Some(normalization) else {
    return None
  }
  // Reuse ONLY the decoder's structural families. Each category is separately
  // bounded by all parsed nodes; simultaneous objects+arrays deliberately
  // overcount. These are constructor bounds, not facts from the ASCII scan.
  // Its parser/text/ASCII-control inventories are not consumed below.
  let indexed = closed_values_source_inventories({
    input_bytes: bytes,
    node_upper: nodes,
    objects: nodes,
    arrays: nodes,
    fields_upper: nodes,
    quoted_tokens: 0,
    quoted_utf16_units: 0,
    longest_quoted_utf16: 0,
    longest_atom_utf16: 0,
    depth_upper: Int32::min(nodes, depth),
  })
  let source : @execution.PreparationRepresentationUnits = {
    record_headers: literal.record_headers,
    reference_slots: literal.reference_slots,
    scalar_words: literal.scalar_words,
    owned_utf16_units: literal.owned_utf16_units,
    owned_wire_bytes: 0L,
  }
  // Use the SAME canonical Owner's generated UTF16 expansion, including
  // supplementary mappings. Sum all normalized key output with the
  // non-normalizing tree bound, even if old text would already be unrooted.
  // The separate one-key normalization workspace includes scalar arrays,
  // stable ordering, builder, LF passes and bounded recursive controls.
  let input_and_keys : @execution.PreparationRepresentationUnits = {
    record_headers: 1L + nodes.to_int64(),
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: bytes.to_int64() +
    @canonical.nfc_lf_retained_output_units(key_bytes.to_int64()).unwrap(),
    owned_wire_bytes: 0L,
  }
  @execution.compose_preparation_representation([
    source,
    indexed.indexed_additional,
    indexed.key_admission_peak,
    indexed.decoder_ancestry_peak,
    indexed.decoder_controls_peak,
    normalization,
    input_and_keys,
  ])
}

///|
fn installed_source_response_preserving_workspace(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.PreparationRepresentationUnits? {
  guard @decode.preserving_json_admission_construction_inventory(
      bytes, nodes, depth,
    )
    is Some(original) else {
    return None
  }
  Some({
    record_headers: original.record_headers,
    reference_slots: original.reference_slots,
    scalar_words: original.scalar_words,
    owned_utf16_units: original.owned_utf16_units,
    owned_wire_bytes: 0L,
  })
}

///|
/// The selected Calendar artifact shares the final Environment's Source
/// owner. The original Bytes are already held. The returned checker keeps
/// its new profile, table and selection while borrowing the prior checker.
pub fn installed_calendar_artifact_construction_capacity(
  bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_zones : Int32,
  max_transitions : Int32,
  policy_fields : Int32,
) -> @execution.ExecutionCapacity? {
  guard bytes >= 0 &&
    max_nodes >= 0 &&
    max_depth >= 0 &&
    max_zones >= 0 &&
    max_transitions >= 0 &&
    policy_fields >= 0 else {
    return None
  }
  // Each parsed node and each object key consumes original input bytes.
  let nodes = Int32::min(bytes, max_nodes)
  let depth = Int32::min(max_depth, nodes)
  let zones = Int32::min(max_zones, nodes).to_int64()
  let transitions = Int32::min(max_transitions, nodes).to_int64()
  let n = nodes.to_int64()
  guard installed_source_response_workspace(bytes, nodes, depth) is Some(parser) &&
    @encode.hash_writer_construction_inventory(nodes, depth) is Some(hash) &&
    @decode.closed_object_field_construction_extent(
      Some(nodes),
      6,
      depth.to_int64(),
    )
    is Some(object) &&
    @decode.closed_object_field_construction_extent(
      Some(Int32::max(4, policy_fields)),
      4,
      2L,
    )
    is Some(selection) &&
    @shape.map_retained_extent(1L, 8L + 4L * zones, zones) is Some(map) &&
    @shape.map_construction_extent(1L, zones) is Some(growth) &&
    @execution.preparation_array_representation(zones, transitions, false)
    is Some(tables) &&
    @execution.preparation_array_representation(
      zones + 3L,
      transitions + 3L * n,
      true,
    )
    is Some(staging) &&
    @canonical.nfc_lf_retained_output_units(bytes.to_int64()) is Some(text) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained: {
      // Table and Transition bodies, names, the CID and Profile, Selection,
      // decoded selection Cursor, new CheckEnvironment and their carriers.
      record_headers: map.record_headers +
      tables.record_headers +
      12L +
      2L * zones +
      transitions,
      reference_slots: map.reference_slots +
      tables.reference_slots +
      20L +
      zones,
      scalar_words: map.scalar_words +
      tables.scalar_words +
      16L +
      3L * zones +
      2L * transitions,
      owned_utf16_units: 71L + text,
      owned_wire_bytes: 0L,
    },
    workspace: {
      // Parsing precedes the table fold and canonical hash. Keep the parser
      // peak here with the live decoder views and their original Map growth.
      // The hashing sink also bounds the preceding input SHA.
      record_headers: parser.record_headers +
      hash.record_headers +
      4L * object.record_headers +
      2L * selection.record_headers +
      growth.record_headers +
      staging.record_headers +
      16L +
      3L * n,
      reference_slots: parser.reference_slots +
      hash.reference_slots +
      4L * object.reference_slots +
      2L * selection.reference_slots +
      growth.reference_slots +
      staging.reference_slots +
      18L +
      3L * n,
      scalar_words: parser.scalar_words +
      hash.scalar_words +
      4L * object.scalar_words +
      2L * selection.scalar_words +
      growth.scalar_words +
      staging.scalar_words +
      20L +
      3L * n,
      owned_utf16_units: parser.owned_utf16_units + hash.owned_utf16_units + 64L,
      owned_wire_bytes: hash.owned_wire_bytes,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
pub fn installed_json_source_reader_capacity(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  installed_json_source_reader_capacity_with_decoder(
    limits, columns, secret_bytes, installed_source_response_workspace,
  )
}

///|
/// The same JSON reader with portable Core cursor progress. This replaces its
/// old cursor Set entries, not the identity Set, physical reader or parent.
pub fn installed_json_cursor_source_reader_capacity(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  installed_json_source_reader_capacity_with_decoder(
    limits,
    columns,
    secret_bytes,
    installed_source_response_workspace,
    cursor_progress=true,
  )
}

///|
fn installed_source_cursor_progress_inventory(
  pages : Int64,
) -> @execution.PreparationRepresentationUnits? {
  if pages < 1L {
    return None
  }
  // The pinned Map constructor Owner includes buckets, spare capacity,
  // entries, tagged links and old/new backing during growth. Keep this whole
  // bounded construction allowance held until the SAME reader retires; it is
  // not an observed no-growth footprint or permission to refund a prior peak.
  guard @shape.map_construction_extent(1L, pages - 1L) is Some(map) else {
    return None
  }
  @execution.compose_preparation_representation([
    {
      record_headers: map.record_headers,
      reference_slots: map.reference_slots,
      scalar_words: map.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    {
      // The fixed reader's former cursor-Set header is now the progress record.
      // Its ten fields add3R/7W; its present cursor adds Some1H/1R/1W. The
      // original cursor String is shared with the Map, counted separately once.
      record_headers: 1L,
      reference_slots: 4L,
      scalar_words: 8L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
  ])
}

///|
fn installed_source_reader_retained_inventory(
  limits : InstalledJsonSourceReaderLimits,
  columns : Int32,
  secret_bytes : Int32,
  track_row_identity~ : Bool = true,
  fund_row_keys~ : Bool = false,
  received~ : (Int64, Int32)? = None,
  streamed~ : Bool = false,
  cursor_progress~ : Bool = false,
  codec_identities~ : Bool = false,
) -> @execution.PreparationRepresentationUnits? {
  guard limits.positive() && columns > 0 && secret_bytes >= 0 else {
    return None
  }
  let response = limits.response_bytes.to_int64()
  let total = limits.total_response_bytes
  // JSON page decoding owns its id/cursor duplicate-tracking state. A native
  // managed sequence never constructs it; its selected codec owns and quotes
  // the original protocol's actual identity/locator material instead.
  let ids = if track_row_identity && !fund_row_keys {
    limits.max_rows.to_int64()
  } else {
    0L
  }
  let pages = limits.quoted_responses.to_int64()
  let cursors = if track_row_identity {
    if cursor_progress {
      pages - 1L
    } else {
      pages
    }
  } else {
    0L
  }
  let cursor_set_entries = if cursor_progress { 0L } else { cursors }
  let identity_set_entries = if codec_identities { 0L } else { ids }
  let (total, originals) = match received {
    None => (total, pages + 1L)
    Some((bytes, count)) => {
      if bytes < 0L ||
        count < 0 ||
        count > limits.quoted_responses ||
        bytes > total + response {
        return None
      }
      // Retain actual received originals plus one next physical body. Future
      // page maxima are not already allocated retained response buffers.
      (bytes, count.to_int64() + 1L)
    }
  }
  let fields = columns.to_int64()
  // Charge/retain the original received body before a total-byte refusal.
  // One offending response overlaps the admitted total; no new request is
  // allowed after it. The response inventory includes that same original.
  guard @execution.checked_preparation_add_product(
      total,
      if streamed {
        0L
      } else {
        response
      },
      1L,
    )
    is Some(raw) else {
    return None
  }
  guard @execution.checked_preparation_add_product(
      0L,
      ids,
      limits.identity_bytes.to_int64(),
    )
    is Some(id_text) else {
    return None
  }
  guard @execution.checked_preparation_add_product(
      id_text,
      cursors,
      limits.cursor_bytes,
    )
    is Some(text) else {
    return None
  }
  // The exact use CID is retained by each received response; credential text
  // stays only in the original per-read binding, never in provider rows.
  guard @execution.checked_preparation_add_product(text, originals, 71L)
    is Some(text) else {
    return None
  }
  guard @execution.checked_preparation_add_product(
      text,
      secret_bytes.to_int64(),
      1L,
    )
    is Some(text) else {
    return None
  }
  let fixed = installed_source_reader_fixed_retention_inventory()
  let retained : @execution.PreparationRepresentationUnits = {
    record_headers: fixed.record_headers + 3L * originals,
    reference_slots: fixed.reference_slots +
    2L * fields +
    9L * originals +
    2L * identity_set_entries +
    2L * cursor_set_entries,
    scalar_words: fixed.scalar_words +
    3L * originals +
    identity_set_entries +
    cursor_set_entries,
    owned_utf16_units: text,
    owned_wire_bytes: raw,
  }
  if cursor_progress {
    guard installed_source_cursor_progress_inventory(pages) is Some(progress) else {
      return None
    }
    if codec_identities {
      guard @shape.map_construction_extent(1L, ids) is Some(map) else {
        return None
      }
      // The codec's bounded progress record replaces the fixed identity Set
      // header. Add its map reference and row ceiling, complete Map growth,
      // and one extra captured method at each of the two provider boundaries
      // (two function headers, seven closure and provider-table references).
      // Map extent covers links, not key bodies. One String header per ID
      // outlives the parsed page. id_text already covers its UTF16 units.
      let identity_progress : @execution.PreparationRepresentationUnits = {
        record_headers: map.record_headers + 2L + ids,
        reference_slots: map.reference_slots + 8L,
        scalar_words: map.scalar_words + 1L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }
      @execution.compose_preparation_representation([
        retained, progress, identity_progress,
      ])
    } else {
      @execution.compose_preparation_representation([retained, progress])
    }
  } else {
    Some(retained)
  }
}

///|
// Shared original reader frame; protocol-specific inventories add only DATA.
fn installed_source_reader_fixed_retention_inventory() -> @execution.PreparationRepresentationUnits {
  // Source-owned reader frame, handle/custody/binding envelopes, captured
  // methods and callback environments, provider invocation context/limits,
  // prepared reader/state, two projected-name vectors and two protocol-state
  // headers. Legacy JSON uses identity/cursor Sets. Portable cursor mode
  // reuses the cursor-Set header for its one progress record; its fields,
  // cursor Some and complete Map growth backing are added separately.
  // Original installation/schema/Account/Journal backing remains borrowed.
  // The same reader retains one optional direct sequence reference in its
  // existing frame until original read/binding retirement; no child Owner.
  // RowRun's existing preparation flag now retains its SAME original response
  // borrow through workspace return and final cleanup. The reference replaces
  // that flag in the SAME resident slot; they never coexist in that frame.
  let common_fields = 38L + 4L + 1L + 3L + 3L + 21L + 6L + 2L + 2L + 1L
  let provider_fields = 5L + 5L + 6L + 3L + 18L + 16L + 5L + 6L + 8L + 4L
  let closures = 13L
  // One resolver-close carrier (six fields), its original binding field and
  // four joined callback environments. The same FD remains with its existing
  // file Owner; these are managed control records, not a physical FD price.
  let resolver_headers = 5L
  let resolver_slots = 11L
  // Two typed-value callbacks share the original RowRun/sequence state.
  let native_callback_headers = 2L
  let native_callback_slots = 4L
  // The root and borrowed credential keep their SAME captured current pairs
  // until binding retirement (2H/6R). A bound Site carries its two resource-
  // child method references (2R); the generic factory/reader retains five
  // selection/method slots (5R). Actual separately bound children and their
  // credentials/secret/current closures belong to the selected domain quote.
  let resource_current_headers = 2L
  let resource_current_slots = 13L
  {
    record_headers: 39L +
    resolver_headers +
    native_callback_headers +
    resource_current_headers,
    reference_slots: common_fields +
    provider_fields +
    closures +
    resolver_slots +
    native_callback_slots +
    resource_current_slots +
    4L,
    // The one native-prepared selection flag survives until reader retirement.
    scalar_words: 20L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}

///|
fn installed_source_reader_control_inventory() -> @execution.PreparationRepresentationUnits {
  let native_control_headers = 7L
  // One private prepare argument and one factory input property forward the
  // SAME bound response borrow. One context slot exposes the SAME combined
  // cancellation signal, not another owner. No new selection/Run is created.
  let native_control_slots = 14L + 2L + 1L
  let native_control_words = 11L
  {
    record_headers: 20L + native_control_headers,
    reference_slots: 3L +
    18L +
    3L +
    18L +
    5L +
    6L +
    2L +
    1L +
    6L +
    4L +
    4L +
    15L +
    native_control_slots,
    scalar_words: 12L + native_control_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}

///|
fn installed_json_source_reader_capacity_with_decoder(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  response_workspace : (Int32, Int32, Int32) -> @execution.PreparationRepresentationUnits?,
  sequential_preserving~ : Bool = false,
  cursor_progress~ : Bool = false,
  codec_identities~ : Bool = false,
  streamed~ : (Int64, Int32, Int32)? = None,
) -> @execution.ExecutionCapacity? {
  guard secret_bytes > 0 else { return None }
  InstalledJsonSourceReaderLimits::from_legacy_fields(limits).bind(limits => {
    installed_json_source_reader_capacity_for_limits(
      limits,
      columns,
      secret_bytes,
      response_workspace,
      sequential_preserving~,
      cursor_progress~,
      codec_identities~,
      streamed~,
    )
  })
}

///|
fn installed_json_source_reader_capacity_for_limits(
  limits : InstalledJsonSourceReaderLimits,
  columns : Int32,
  secret_bytes : Int32,
  response_workspace : (Int32, Int32, Int32) -> @execution.PreparationRepresentationUnits?,
  sequential_preserving~ : Bool = false,
  cursor_progress~ : Bool = false,
  codec_identities~ : Bool = false,
  streamed~ : (Int64, Int32, Int32)? = None,
  fund_row_keys~ : Bool = false,
  observed_response_nodes~ : Int32? = None,
) -> @execution.ExecutionCapacity? {
  let received = streamed.map(sample => (sample.0, sample.1))
  let response_bytes = match streamed {
    None => limits.response_bytes
    Some((_, _, bytes)) => {
      guard bytes >= 0 && bytes <= limits.response_bytes else { return None }
      // The existing JSON parser requires a positive bound. A 0-byte response
      // still owns its physical reader control and cannot enter the parser.
      bytes.max(1)
    }
  }
  guard installed_source_reader_retained_inventory(
      limits,
      columns,
      secret_bytes,
      cursor_progress~,
      codec_identities~,
      fund_row_keys~,
      received~,
      streamed=streamed is Some(_),
    )
    is Some(retained) else {
    return None
  }
  let response = response_bytes.to_int64()
  let response_nodes = match observed_response_nodes {
    Some(nodes) => Int32::min(limits.response_nodes, nodes)
    None =>
      if fund_row_keys {
        Int32::min(limits.response_nodes, response_bytes)
      } else {
        limits.response_nodes
      }
  }
  let rows = limits.page_rows.to_int64()
  let fields = columns.to_int64()
  // Provider projection, admitted values and the parsed output row page
  // coexist with the Source/indexed workspace below. JSON-node pricing comes
  // from B's shared
  // fold, not another provider-specific byte tariff.
  // The fixed preserving Sheets codecs parse the response with Source and
  // return only projected rows/scalars. They never JSON.parse the raw body in
  // Host JS. Its complete Source tree is already owned by response_workspace;
  // do not price that SAME raw tree again as generic Host value-node slots.
  // Returned row/value nodes, Strings, output wire and failure peaks stay.
  let response_value_nodes = if sequential_preserving {
    0L
  } else {
    response_nodes.to_int64()
  }
  guard @execution.checked_preparation_add_product(
      response_value_nodes,
      limits.wire_nodes.to_int64(),
      1L,
    )
    is Some(nodes) else {
    return None
  }
  guard @execution.checked_preparation_add_product(
      nodes,
      limits.value_nodes.to_int64(),
      1L,
    )
    is Some(nodes) else {
    return None
  }
  guard @execution.checked_preparation_add_product(nodes, rows, fields)
    is Some(nodes) else {
    return None
  }
  // Current raw decode, provider row wire, parsed-row serialization, target
  // encoding and literal admission text are distinct live work buffers.
  // A native signed child retains both original field descriptors, the
  // two-field handoff and its extra argument through the current await.
  // Include the optional method envelope and typed-consumption callback
  // controls alongside that whole prefix, even though those calls ordinarily
  // complete in sequence. No new variable payload or credential is copied.
  // Prepared-native entry adds one own-field descriptor (one reference and
  // three Boolean words), two original-fact references in the existing input
  // record and one first-invocation reference in the existing read arguments.
  // These are borrowed originals, never copied acquisition or grant payloads.
  let controls = installed_source_reader_control_inventory()
  let controls = if cursor_progress {
    // One synchronous Core Result may overlap the retained progress and page
    // workspace. Pointer/count/Bool results use at most1H/1R/2W. This is not
    // another physical response or an admission/cleanup acknowledgement.
    @execution.compose_preparation_representation([
      controls,
      {
        record_headers: 1L,
        reference_slots: 1L,
        scalar_words: 2L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
    ])
  } else {
    Some(controls)
  }
  guard controls is Some(controls) else { return None }
  let controls = if codec_identities {
    // One synchronous checked identity Result and the extra captured-method
    // entry/call controls can coexist with the retained cursor and page.
    @execution.compose_preparation_representation([
      controls,
      {
        record_headers: 2L,
        reference_slots: 8L,
        scalar_words: 2L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
    ])
  } else {
    Some(controls)
  }
  guard controls is Some(controls) else { return None }
  let workspace : @execution.PreparationRepresentationUnits = {
    ..controls,
    owned_utf16_units: response +
    3L * limits.wire_bytes.to_int64() +
    limits.target_bytes.to_int64() +
    limits.value_text_bytes.to_int64(),
    owned_wire_bytes: response + limits.wire_bytes.to_int64(),
  }
  guard response_workspace(
      response_bytes,
      response_nodes,
      limits.response_depth,
    )
    is Some(response_parse) else {
    return None
  }
  if sequential_preserving {
    // The fixed Sheets bridge returns only Json rows/scalars (or a scalar
    // refusal) from project_grid/check_target. Its raw Source Cursor/index
    // cannot escape into the later stringify/Host JSON.parse/acceptPage call.
    // Keep all received bodies and the returned row/value envelope. Only the
    // two complete parser peaks are sequential; neither is omitted, including
    // a failed response or a failed output-page admission.
    let response_buffers = {
      ..workspace,
      owned_utf16_units: response +
      limits.target_bytes.to_int64() +
      limits.value_text_bytes.to_int64(),
      owned_wire_bytes: response,
    }
    guard response_workspace(
        limits.wire_bytes,
        limits.wire_nodes,
        limits.wire_depth,
      )
      is Some(row_parse) &&
      @execution.compose_preparation_representation([
        response_buffers, response_parse,
      ])
      is Some(response_peak) &&
      @execution.compose_preparation_representation([workspace, row_parse])
      is Some(row_peak) &&
      @execution.preparation_execution_capacity({
        retained,
        workspace: response_peak,
        retained_nodes: 0L,
        workspace_nodes: nodes,
        retained_bytes: 0L,
        workspace_bytes: 0L,
      })
      is Some(response_capacity) &&
      @execution.preparation_execution_capacity({
        retained,
        workspace: row_peak,
        retained_nodes: 0L,
        workspace_nodes: nodes,
        retained_bytes: 0L,
        workspace_bytes: 0L,
      })
      is Some(row_capacity) else {
      return None
    }
    return @execution.execution_capacity(
      @execution.execution_capacity_retained_bytes(response_capacity),
      Int64::max(
        @execution.execution_capacity_execution_bytes(response_capacity),
        @execution.execution_capacity_execution_bytes(row_capacity),
      ),
    )
  }
  guard @execution.compose_preparation_representation([
      workspace, response_parse,
    ])
    is Some(workspace) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained,
    workspace,
    retained_nodes: 0L,
    workspace_nodes: nodes,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
/// Slack's installed reader retains the original conversation pages and the
/// Catalog history/reply controls through coalescence, including failed child
/// prefixes. Compose this selected inventory with the existing JSON/HTTP
/// recipe; neither amount issues an Account grant or a new Resource owner.
pub fn installed_slack_source_reader_capacity(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  protocol_pages : Int32,
) -> @execution.ExecutionCapacity? {
  guard limits.length() == 16 &&
    columns == 11 &&
    protocol_pages > 0 &&
    protocol_pages < 2147483647 &&
    limits[6] == protocol_pages + 1 &&
    installed_json_source_reader_capacity(limits, columns, secret_bytes)
    is Some(json) else {
    return None
  }
  let pages = limits[6].to_int64()
  let rows = limits[5].to_int64()
  let fields = columns.to_int64()
  // The messages caller counts conversation, history AND reply rows against
  // the same total before retaining them. One history per selected channel,
  // one reply control per original history row, at most two controls per row.
  let controls = 2L * rows
  guard @execution.checked_preparation_add_product(0L, rows, fields)
    is Some(cells) &&
    @execution.checked_preparation_add_product(
      0L,
      rows,
      fields + 2L * limits[11].to_int64(),
    )
    is Some(values) &&
    @execution.checked_preparation_add_product(0L, cells, limits[12].to_int64())
    is Some(value_text) &&
    @execution.checked_preparation_add_product(
      value_text,
      pages,
      limits[8].to_int64() + 2L * limits[9].to_int64() + 256L,
    )
    is Some(text) else {
    return None
  }
  // Sequence frame/closures, captured 39 provider functions, two sets and
  // original page/id vectors. Per control: the <=20-field Catalog control,
  // page/comparison limits, pending Option/request and cursor/id maps. Per
  // page: original response hash/rows/cursor/facts and request associations.
  // Three row/field reference views cover original, replies and coalescence;
  // checked values are retained once while all views overlap. The existing
  // 11-field message schema has two composite cells (reactions/files); the
  // other cells and both list schemas are scalar, not columns * valueNodes.
  let retained : @execution.PreparationRepresentationUnits = {
    record_headers: 24L + 39L + 12L * controls + 8L * pages + 8L * rows,
    reference_slots: 70L +
    39L +
    60L * controls +
    24L * pages +
    20L * rows +
    3L * cells,
    scalar_words: 24L + 30L * controls + 12L * pages + 6L * rows,
    owned_utf16_units: text,
    owned_wire_bytes: 0L,
  }
  // Original request JSON/target, comparison ancestry and coalescence maps
  // coexist with the received body and the full retained prefix. The existing
  // JSON recipe already funds its Source parser/NFC and row-wire workspace.
  let workspace : @execution.PreparationRepresentationUnits = {
    record_headers: 12L + 3L * rows,
    reference_slots: 40L + 8L * rows + 3L * cells,
    scalar_words: 16L + 4L * rows,
    owned_utf16_units: 6L * (limits[8].to_int64() + 2L * limits[9].to_int64()) +
    256L,
    // The original auth.test POST body is exactly the two UTF8 bytes {}.
    owned_wire_bytes: 2L,
  }
  guard @execution.preparation_execution_capacity({
      retained,
      workspace,
      retained_nodes: values,
      workspace_nodes: 0L,
      retained_bytes: 0L,
      workspace_bytes: 0L,
    })
    is Some(sequence) else {
    return None
  }
  @execution.add_execution_capacity(json, sequence)
}

///|
/// Add the selected implementation's original request-constructor DATA to
/// the SAME existing JSON reader recipe. This neither issues capacity nor
/// infers HTTP permission from a byte limit; Core still admits the full reader
/// on its original acquisition. Missing/overflowing constructors fail closed.
pub fn installed_json_source_reader_capacity_with_request(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  guard request is Some(request) &&
    installed_json_source_reader_capacity(limits, columns, secret_bytes)
    is Some(reader) else {
    return None
  }
  @execution.add_execution_capacity(reader, request)
}

///|
/// The shared reader keeps the selected child keys and one batch of exact
/// requests while processing the individual responses.
pub fn installed_json_followup_source_reader_capacity(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  max_children_per_page : Int32,
  max_child_body_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  guard secret_bytes > 0 else { return None }
  InstalledJsonSourceReaderLimits::from_legacy_fields(limits).bind(limits => {
    installed_followup_source_reader_capacity(
      limits, columns, secret_bytes, max_children_per_page, max_child_body_bytes,
    )
  })
}

///|
fn installed_followup_source_reader_capacity(
  limits : InstalledJsonSourceReaderLimits,
  columns : Int32,
  secret_bytes : Int32,
  max_children_per_page : Int32,
  max_child_body_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  guard max_children_per_page > 0 &&
    max_children_per_page <= limits.max_rows &&
    max_children_per_page <= limits.page_size &&
    max_child_body_bytes >= 0 &&
    installed_json_source_reader_capacity_for_limits(
      limits, columns, secret_bytes, installed_source_response_workspace,
    )
    is Some(reader) else {
    return None
  }
  let children = limits.max_rows.to_int64()
  let batch = max_children_per_page.to_int64()
  guard @shape.map_construction_extent(1L, children) is Some(keys) &&
    @execution.checked_preparation_add_product(
      0L,
      children,
      limits.identity_bytes.to_int64(),
    )
    is Some(key_text) &&
    @execution.checked_preparation_add_product(
      0L,
      batch,
      limits.target_bytes.to_int64(),
    )
    is Some(target_text) else {
    return None
  }
  // The child-key Set persists after each batch. Parsed key strings may
  // coexist with row keys. The codec's growing list, its fixed request
  // array and the reader's snapshot overlap until the first child is sent.
  let retained : @execution.PreparationRepresentationUnits = {
    record_headers: keys.record_headers + children,
    reference_slots: keys.reference_slots,
    scalar_words: keys.scalar_words,
    owned_utf16_units: key_text,
    owned_wire_bytes: 0L,
  }
  let workspace : @execution.PreparationRepresentationUnits = {
    record_headers: 6L + 8L * batch,
    reference_slots: 12L + 24L * batch,
    scalar_words: 6L + 9L * batch,
    owned_utf16_units: target_text,
    owned_wire_bytes: batch * max_child_body_bytes.to_int64(),
  }
  guard @execution.preparation_execution_capacity({
      retained,
      workspace,
      retained_nodes: 0L,
      workspace_nodes: 0L,
      retained_bytes: 0L,
      workspace_bytes: 0L,
    })
    is Some(followups) else {
    return None
  }
  @execution.add_execution_capacity(reader, followups)
}

///|
/// The SAME portable cursor reader plus its original closed request DATA.
/// Both components remain held through the existing acquisition; this is not
/// sequential peak reuse, a new allowance, or permission to construct/send.
/// Preserve the legacy Set reader's request entry above unchanged.
pub fn installed_json_cursor_source_reader_capacity_with_request(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  guard request is Some(request) &&
    installed_json_cursor_source_reader_capacity(limits, columns, secret_bytes)
    is Some(reader) else {
    return None
  }
  @execution.add_execution_capacity(reader, request)
}

///|
/// Quote the already received prefix, the current original body and the
/// existing bounded decoder, using the same inventory as the fixed reader.
pub fn installed_streamed_json_source_reader_capacity(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request : @execution.ExecutionCapacity,
  received : Int64,
  responses : Int32,
  body : Int32,
) -> @execution.ExecutionCapacity? {
  guard installed_json_source_reader_capacity_with_decoder(
      limits,
      columns,
      secret_bytes,
      installed_source_response_workspace,
      cursor_progress=true,
      streamed=Some((received, responses, body)),
    )
    is Some(reader) else {
    return None
  }
  @execution.add_execution_capacity(reader, request)
}

///|
/// A bounded declared read sequence owns its ID/cursor sets and constructs
/// one original request at a time. Reserve the received prefix and its
/// observed body workspace with the same streamed reader inventory.
pub fn installed_streamed_source_sequence_reader_capacity(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request_bytes : Int32,
  received : Int64,
  responses : Int32,
  body : Int32,
) -> @execution.ExecutionCapacity? {
  guard secret_bytes > 0 &&
    InstalledJsonSourceReaderLimits::from_legacy_fields(limits) is Some(limits) else {
    return None
  }
  installed_streamed_source_sequence_capacity_for_limits(
    limits, columns, secret_bytes, request_bytes, received, responses, body,
  )
}

///|
fn installed_streamed_source_sequence_capacity_for_limits(
  limits : InstalledJsonSourceReaderLimits,
  columns : Int32,
  secret_bytes : Int32,
  request_bytes : Int32,
  received : Int64,
  responses : Int32,
  body : Int32,
  fund_row_keys~ : Bool = false,
  observed_response_nodes~ : Int32? = None,
  response_workspace~ : (Int32, Int32, Int32) -> @execution.PreparationRepresentationUnits? = installed_source_response_workspace,
) -> @execution.ExecutionCapacity? {
  guard installed_json_source_reader_capacity_for_limits(
      limits,
      columns,
      secret_bytes,
      response_workspace,
      streamed=Some((received, responses, body)),
      fund_row_keys~,
      observed_response_nodes~,
    )
    is Some(reader) &&
    @execution.execution_capacity(0L, request_bytes.to_int64()) is Some(request) else {
    return None
  }
  @execution.add_execution_capacity(reader, request)
}

///|
/// Quote the actual portable cursor reader with provider codec-owned typed
/// identity progress. The same original request and reader remain charged
/// on both axes. This selects construction DATA, never a read grant.
pub fn installed_json_identity_cursor_source_reader_capacity_with_request(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  guard request is Some(request) &&
    installed_json_source_reader_capacity_with_decoder(
      limits,
      columns,
      secret_bytes,
      installed_source_response_workspace,
      cursor_progress=true,
      codec_identities=true,
    )
    is Some(reader) else {
    return None
  }
  @execution.add_execution_capacity(reader, request)
}

///|
/// The fixed preserving Source decoder keeps the SAME common Reader/response/
/// projection inventory. Only its absent normalization constructor is omitted.
/// The installing caller must actually use preserving parsing and exact-key
/// admission; this quantity grants no parser mode, admission or capacity.
pub fn installed_preserving_json_source_reader_capacity_with_request(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  guard request is Some(request) &&
    installed_json_source_reader_capacity_with_decoder(
      limits,
      columns,
      secret_bytes,
      installed_source_response_preserving_workspace,
      sequential_preserving=true,
    )
    is Some(reader) else {
    return None
  }
  // The fixed standard Reader calls its synchronous request projector before
  // sending, and invokes the response decoder only after that request returns.
  // An invalid async/throwing request cannot proceed to receive/decode. Keep
  // all original response-prefix and returned request data simultaneously;
  // only their completed constructor workspaces are sequential.
  standard_create_sequence_pair_capacity(reader, request)
}

///|
/// Decode the existing positional Node bridge input before quoting the Reader.
pub fn installed_native_source_reader_capacity(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  native : @execution.ExecutionCapacity?,
  received~ : (Int64, Int32)? = None,
  max_query_bytes~ : Int32 = 0,
) -> @execution.ExecutionCapacity? {
  InstalledJsonSourceReaderLimits::from_legacy_fields(limits).bind(limits => {
    limits.native_capacity(
      columns,
      secret_bytes,
      native,
      received~,
      max_query_bytes~,
    )
  })
}

///|
/// Same shared Reader/response/binding controls for a native typed protocol.
/// Its original domain recipe supplies all parser/index/typed-codec material;
/// no generic JSON row serialization or a second raw decoder is selected.
/// A missing native constructor quote remains unavailable, never zero/default.
pub fn InstalledJsonSourceReaderLimits::native_capacity(
  self : Self,
  columns : Int32,
  secret_bytes : Int32,
  native : @execution.ExecutionCapacity?,
  received~ : (Int64, Int32)? = None,
  max_query_bytes~ : Int32 = 0,
) -> @execution.ExecutionCapacity? {
  guard secret_bytes > 0 else { return None }
  self.native_capacity_with_secret(
    columns,
    secret_bytes,
    native,
    received~,
    max_query_bytes~,
  )
}

///|
/// The installed HTTP Host quotes and owns credentials separately.
pub fn InstalledJsonSourceReaderLimits::native_http_capacity(
  self : Self,
  columns : Int32,
  native : @execution.ExecutionCapacity?,
  received~ : (Int64, Int32)? = None,
  max_query_bytes~ : Int32 = 0,
) -> @execution.ExecutionCapacity? {
  self.native_capacity_with_secret(
    columns,
    0,
    native,
    received~,
    max_query_bytes~,
  )
}

///|
fn InstalledJsonSourceReaderLimits::native_capacity_with_secret(
  self : Self,
  columns : Int32,
  secret_bytes : Int32,
  native : @execution.ExecutionCapacity?,
  received~ : (Int64, Int32)? = None,
  max_query_bytes~ : Int32 = 0,
) -> @execution.ExecutionCapacity? {
  if max_query_bytes < 0 {
    return None
  }
  guard native is Some(native) &&
    installed_source_reader_retained_inventory(
      self,
      columns,
      secret_bytes,
      track_row_identity=false,
      received~,
    )
    is Some(retained) else {
    return None
  }
  if max_query_bytes > self.target_bytes {
    return None
  }
  let controls = installed_source_reader_control_inventory()
  let preflight = @source.json_source_preflight_control_extent()
  let staged = if received is Some(_) { 1L } else { 0L }
  guard @execution.preparation_execution_capacity({
      retained,
      workspace: {
        record_headers: controls.record_headers +
        staged * (preflight.record_headers + 4L),
        reference_slots: controls.reference_slots +
        staged * (preflight.reference_slots + 10L),
        scalar_words: controls.scalar_words +
        staged * (preflight.scalar_words + 4L),
        // Fund the next bounded decoded Source String before its preflight.
        // The grammar tree is admitted separately from that original geometry.
        owned_utf16_units: self.target_bytes.to_int64() +
        (if received is Some(_) { self.response_bytes.to_int64() } else { 0L }),
        owned_wire_bytes: self.response_bytes.to_int64(),
      },
      retained_nodes: 0L,
      workspace_nodes: 0L,
      retained_bytes: 0L,
      workspace_bytes: 0L,
    })
    is Some(reader) else {
    return None
  }
  guard @execution.add_execution_capacity(reader, native) is Some(reader) else {
    return None
  }
  if max_query_bytes == 0 {
    return Some(reader)
  }
  // The same Reader owns one serial HTTP query constructor. Input pairs and
  // strings are borrowed. Up to 32 pairs retain two encoded components and
  // their pair strings during map/join; the final ASCII target includes the
  // separately bounded path. This is quantity DATA, not permission, a body
  // allowance, a reservation or another Owner. Failures retain this quote.
  let bytes = max_query_bytes.to_int64()
  guard @execution.preparation_execution_capacity({
      retained: {
        record_headers: 1L,
        reference_slots: 1L,
        scalar_words: 1L,
        owned_utf16_units: 2L * bytes + 1L,
        owned_wire_bytes: 0L,
      },
      workspace: {
        record_headers: 34L,
        reference_slots: 98L,
        scalar_words: 34L,
        owned_utf16_units: 4L * bytes,
        owned_wire_bytes: 0L,
      },
      retained_nodes: 0L,
      workspace_nodes: 0L,
      retained_bytes: 0L,
      workspace_bytes: 0L,
    })
    is Some(query) else {
    return None
  }
  @execution.add_execution_capacity(reader, query)
}

///|
/// One additional independently issued read Grant uses the existing Credential
/// codec and Journal construction recipe. This quantity does not issue a Grant
/// or replace its original decision/current checks. Shared readers already fund
/// their root; a selected distinct-Resource child composes this once separately.
pub fn installed_source_child_grant_construction_capacity() -> @execution.ExecutionCapacity? {
  standard_create_grant_capacity()
}
