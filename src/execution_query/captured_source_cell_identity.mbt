///|
/// Cell identity continuation over the same captured Source. The separate
/// retained-storage scanner keeps its existing physical-frame verifier path.
/// Neither continuation exposes a raw completed input or a new source issuer.
struct CapturedSourceCellIdentityScan {
  mut origin : CapturedInputSource?
  mut scan : @execution.CompletedRelationIdentityScan?
  body_limit : Int32
  folded_wires : (@execution.RowWireLimits, @execution.RowWireLimits)?
  mut folded : (
    @execution.LogicalRelationIdentity,
    @execution.RelationSchemaIdentity,
  )?
  mut advancing : Bool
  mut closed : Bool
  mut stopped : Bool
  mut work : Int64
}

///|
// This wrapper, restricted output, optional exact input read, returned identity,
// body tuple/Some, measured-facts record/Some, two removable original aliases
// and Result carrier coexist
// at the original transfer. Source,
// schema/Values and immutable body strings are borrowed from the one
// paid scan; its own quote already includes their complete construction peak.
fn source_cell_identity_capacity(
  scan : @execution.ExecutionCapacity,
) -> @execution.ExecutionCapacity? {
  guard @execution.preparation_representation_cost({
      record_headers: 9L,
      reference_slots: 17L,
      scalar_words: 6L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) else {
    return None
  }
  // Both the original inventory and the added facts are covered before
  // construction by the same caller reservation; no unnamed slack.
  let facts = captured_source_relation_dependency_usage_capacity()
  let controls = controls + @execution.execution_capacity_retained_bytes(facts)
  let r = @execution.execution_capacity_retained_bytes(scan)
  let e = @execution.execution_capacity_execution_bytes(scan)
  if r > 9223372036854775807L - controls || e > 9223372036854775807L - controls {
    return None
  }
  @execution.execution_capacity(r + controls, e + controls)
}

///|
/// Immutable constructor DATA only: no current callback, allocation or grant.
pub fn captured_source_cell_identity_start_capacity(
  source : CapturedInputSource,
) -> @execution.ExecutionCapacity? {
  @execution.completed_relation_identity_scan_start_construction_capacity(
    source.output,
    retain_body=true,
  ).bind(source_cell_identity_capacity)
}

///|
/// Structural workspace from the SAME captured table and selected value/wire
/// bounds. This borrows metadata only; the original Source retains authority.
pub fn captured_source_cell_identity_workspace_slots(
  source : CapturedInputSource,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
) -> Int32? {
  @execution.completed_relation_identity_scan_workspace_slots(
    source.output,
    values,
    payload_wire,
    logical_wire,
  )
}

///|
/// Describe the entire admitted Source, before any downstream row selection.
/// The scanner retains its own value, wire, work and workspace limits.
pub fn start_admitted_captured_source_cell_identity(
  source : CapturedInputSource,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema_limits : @execution.RelationSchemaIdentityLimits,
  max_work : Int32,
  max_workspace_slots : Int32,
  body_limit : Int32,
) -> Result[CapturedSourceCellIdentityScan, CapturedSourceIssue] {
  guard captured_source_row_count(source) is Some(rows) else {
    return Err(Unavailable)
  }
  start_captured_source_cell_identity(
    source, rows, values, payload_wire, logical_wire, schema_limits, max_work, max_workspace_slots,
    body_limit,
  )
}

///|
pub fn start_captured_source_cell_identity(
  source : CapturedInputSource,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema_limits : @execution.RelationSchemaIdentityLimits,
  max_work : Int32,
  max_workspace_slots : Int32,
  body_limit : Int32,
) -> Result[CapturedSourceCellIdentityScan, CapturedSourceIssue] {
  if body_limit < 0 || body_limit > CAPTURED_SOURCE_MAX_DEPENDENCY_BODY_BYTES {
    return Err(DependencyBodyLimit)
  }
  // The original Core scan observes the restricted output's current before
  // its first covered constructor; do not repeat that callback here.
  let input = match source.owner {
    InputCapture(input) => Some(input.read)
    QueryCapture(_, _) | OrderedSourceCapture(_, _, _) => None
  }
  @execution.start_completed_relation_identity_scan(
    @execution.restrict_completed_output(source.output, source.live),
    max_rows,
    values,
    payload_wire,
    logical_wire,
    schema_limits,
    max_work,
    max_workspace_slots,
    incremental_metadata=true,
    retain_body=body_limit > 0,
    source_input=input,
  )
  .map_err(issue => CapturedSourceIssue::Export(issue))
  .map(scan => {
    origin: Some(source),
    scan: Some(scan),
    body_limit,
    folded_wires: if body_limit == 0 {
      Some((payload_wire, logical_wire))
    } else {
      None
    },
    folded: None,
    advancing: false,
    closed: false,
    stopped: false,
    work: 0L,
  })
}

///|
/// Advance the same captured Source under one construction quote and one
/// owner grow per slice. Reentrant stop during the grow cannot enter a scan
/// or let an unfunded constructor run.
pub fn[E] drive_captured_source_cell_identity(
  value : CapturedSourceCellIdentityScan,
  grow : (@execution.ExecutionCapacity) -> Result[Unit, E],
  quote_failure : () -> E,
  scan_failure : (CapturedSourceIssue) -> E,
  observe_work? : (Int64) -> Result[Unit, E],
) -> Result[Unit, E] {
  if value.folded is Some(_) {
    guard value.origin is Some(origin) &&
      !value.closed &&
      !value.advancing &&
      captured_source_available(origin) &&
      !value.stopped else {
      return Err(scan_failure(Unavailable))
    }
    return Ok(())
  }
  while true {
    guard !value.closed &&
      !value.advancing &&
      value.scan is Some(scan) &&
      @execution.completed_relation_identity_scan_slice_capacity(scan)
      is Some((required, quantum)) &&
      source_cell_identity_capacity(required) is Some(capacity) else {
      return Err(quote_failure())
    }
    value.advancing = true
    let funded = grow(capacity)
    match funded {
      Err(issue) => {
        value.advancing = false
        if value.stopped {
          cancel_captured_source_cell_identity(value) |> ignore
        }
        return Err(issue)
      }
      Ok(_) => ()
    }
    if value.stopped {
      value.advancing = false
      cancel_captured_source_cell_identity(value) |> ignore
      return Err(scan_failure(Unavailable))
    }
    let previous = value.work
    // Observers consume the original slice protocol. Only pure bookkeeping
    // can adopt the folded result without issuing a burst of callbacks.
    let folded = if observe_work is None &&
      value.folded_wires is Some((payload_wire, logical_wire)) &&
      value.origin is Some(origin) &&
      origin.owner is InputCapture(input) {
      @execution.completed_relation_identity_from_capture_fold(
        scan,
        input.read,
        payload_wire,
        logical_wire,
      )
    } else {
      None
    }
    if folded is Some((logical, schema, steps)) {
      value.advancing = false
      if value.stopped {
        cancel_captured_source_cell_identity(value) |> ignore
        return Err(scan_failure(Unavailable))
      }
      value.work += steps
      value.folded = Some((logical, schema))
      return Ok(())
    }
    if value.stopped {
      value.advancing = false
      cancel_captured_source_cell_identity(value) |> ignore
      return Err(scan_failure(Unavailable))
    }
    // The enclosing reservation covers the full slice. The scanner still
    // checks source availability, work, semantic limits and workspace slots.
    let result = @execution.advance_completed_relation_identity_scan_funded_slice(
      scan, quantum,
    )
    value.work = @execution.completed_relation_identity_scan_work(scan)
    let observed = match observe_work {
      Some(observe) => observe(value.work - previous)
      None => Ok(())
    }
    value.advancing = false
    if value.stopped {
      cancel_captured_source_cell_identity(value) |> ignore
    }
    match observed {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    if value.stopped {
      return Err(scan_failure(Unavailable))
    }
    match result {
      Err(issue) => return Err(scan_failure(Export(issue)))
      Ok((true, _)) => return Ok(())
      Ok((false, _)) => ()
    }
  }
  abort("unreachable")
}

///|
pub fn cancel_captured_source_cell_identity(
  value : CapturedSourceCellIdentityScan,
) -> Bool {
  value.stopped = true
  if value.advancing {
    return false
  }
  if value.scan is Some(scan) {
    @execution.cancel_completed_relation_identity_scan(scan) |> ignore
  }
  value.scan = None
  value.folded = None
  value.origin = None
  value.closed = true
  true
}

///|
/// Return exactly the one completed scan's identity and raw preimages. The
/// scan is severed after this original alias transfer; no second hash/export,
/// row admission or source read is performed. The paid caller keeps the
/// returned identity until its actual Store/dependency consumer retires.
pub fn finish_captured_source_cell_identity(
  value : CapturedSourceCellIdentityScan,
) -> Result[CapturedSourceRelationIdentity, CapturedSourceIssue] {
  if value.closed || value.advancing {
    return Err(Unavailable)
  }
  guard value.origin is Some(origin) && value.scan is Some(scan) else {
    return Err(Unavailable)
  }
  value.advancing = true
  defer {
    value.advancing = false
  }
  if value.folded is Some((logical, schema)) {
    if !captured_source_available(origin) || value.stopped {
      return Err(Unavailable)
    }
    let identity : CapturedSourceRelationIdentity = {
      origin,
      logical_relation_cid: @execution.logical_relation_cid(logical),
      schema_cid: @execution.relation_schema_cid(schema),
      row_count: @execution.logical_relation_usage(logical).2,
      dependency_bodies: None,
    }
    value.advancing = false
    cancel_captured_source_cell_identity(value) |> ignore
    return Ok(identity)
  }
  // Core finalization observes this same restricted Source at its original
  // receipt boundary. The wrapper keeps only the post-callback stop fence.
  let receipt = match @execution.finish_completed_relation_identity_scan(scan) {
    Ok(receipt) => receipt
    Err(issue) => return Err(Export(issue))
  }
  if value.stopped {
    return Err(Unavailable)
  }
  let logical_identity = @execution.completed_relation_export_identity(receipt)
  let schema_identity = @execution.completed_relation_export_schema_identity(
    receipt,
  )
  let dependency_bodies = if value.body_limit == 0 {
    None
  } else {
    guard @execution.completed_relation_identity_scan_body(scan, receipt)
      is Some(body) else {
      return Err(DependencyBodyLimit)
    }
    let schema = @execution.relation_schema_wire(schema_identity)
    let (body_bytes, logical_nodes, _) = @execution.logical_relation_usage(
      logical_identity,
    )
    let (schema_bytes, schema_nodes, _) = @execution.relation_schema_usage(
      schema_identity,
    )
    if body_bytes > value.body_limit ||
      schema_bytes > value.body_limit - body_bytes {
      return Err(DependencyBodyLimit)
    }
    Some({
      bodies: Some((body, schema)),
      logical_bytes: body_bytes,
      logical_nodes,
      schema_bytes,
      schema_nodes,
    })
  }
  let identity : CapturedSourceRelationIdentity = {
    origin,
    logical_relation_cid: @execution.logical_relation_cid(logical_identity),
    schema_cid: @execution.relation_schema_cid(schema_identity),
    row_count: @execution.completed_relation_export_measurement(receipt).row_count,
    dependency_bodies,
  }
  // Cancellation cuts the scan's aliases, never the returned identity or the
  // original Source/Read. No physical capacity is released by this operation.
  value.advancing = false
  cancel_captured_source_cell_identity(value) |> ignore
  Ok(identity)
}

///|
/// Borrow actual consumed work even after failure/cancellation. This scalar
/// issues no progress, completion, allocation refund or permission.
pub fn captured_source_cell_identity_work(
  value : CapturedSourceCellIdentityScan,
) -> Int64 {
  value.work
}

///|
/// Actual retained identity/body DATA after the cell scanner has returned.
/// The original captured Source is borrowed, not copied or re-admitted. No
/// current, row traversal, hash or Reference observation occurs in this getter.
pub fn captured_source_relation_identity_retained_capacity(
  identity : CapturedSourceRelationIdentity,
) -> @execution.ExecutionCapacity? {
  guard identity.dependency_bodies is Some(usage) &&
    usage.bodies is Some((body, schema)) &&
    @execution.preparation_representation_cost({
      // Identity1H4R1W; usage1H1R4W; two Some2H2R2W; body tuple1H2R;
      // two CIDs and two preimage Texts4H. Source backing remains original.
      record_headers: 9L,
      reference_slots: 9L,
      scalar_words: 7L,
      owned_utf16_units: identity.logical_relation_cid.length().to_int64() +
      identity.schema_cid.length().to_int64() +
      body.length().to_int64() +
      schema.length().to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(bytes) else {
    return None
  }
  @execution.execution_capacity(bytes, bytes)
}
