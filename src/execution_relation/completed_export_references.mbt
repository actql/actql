///|
/// Exact row/column authority from one export. This is private custody of the
/// original opaque references, not a second issuer or a part of content CID.
/// Optional slots allow bounded retirement to scrub Native/Wasm array backing.
priv struct CompletedExportReferences {
  workspace : RowWorkspace
  mut rows : Array[Array[Array[@admitted.ReferenceValue?]]]
  mut complete : Bool
  mut revoked : Bool
}

///|
/// Borrow one original Content occurrence from the exact successful export.
/// Coordinates select the admitted export view, not a caller's envelope/CID.
/// The caller must keep its original Result pin and physical Store custody;
/// this read neither reissues a Reference nor admits byte acquisition.
pub fn completed_relation_export_content_reference(
  value : CompletedRelationExportReceipt,
  row : Int32,
  column : Int32,
) -> @admitted.ReferenceValue? {
  guard value.rows.source is Some(source) &&
    completed_output_available(source) &&
    @schema.field_at(value.rows.content.schema, column) is Some(field) &&
    field.contract.shape is @contract.ContentRef(..) &&
    value.rows.references is Some(references) &&
    original_export_content_reference(references, row, column)
    is Some(reference) else {
    return None
  }
  guard value.rows.source is Some(current_source) &&
    physical_equal(current_source, source) &&
    value.rows.references is Some(current_references) &&
    physical_equal(current_references, references) else {
    return None
  }
  Some(reference)
}

///|
/// Borrow the original export's Content identity occurrences, including nested
/// cells, without traversing rows again or restoring References from wire.
/// The caller backs the bounded result array before entry. Identity metadata
/// is not current byte availability, read permission or retained Ref custody.
pub fn completed_relation_export_content_reference_cids(
  value : CompletedRelationExportReceipt,
  max_references : Int32,
  max_work : Int32,
) -> Result[Array[String], CompletedExportIssue] {
  completed_export_content_reference_cids(value.rows, max_references, max_work)
}

///|
fn completed_export_content_reference_cids(
  value : CompletedOutputExportReceipt,
  max_references : Int32,
  max_work : Int32,
) -> Result[Array[String], CompletedExportIssue] {
  if max_references < 0 || max_work < 1 {
    return Err(Wire(InvalidLimits))
  }
  let references = value.references
  let empty = value.content.rows == 0
  guard !value.binding &&
    value.source is Some(source) &&
    (
      empty ||
      (
        references is Some(inventory) &&
        inventory.complete &&
        !inventory.revoked
      )
    ) &&
    completed_output_available(source) else {
    return Err(Unavailable)
  }
  // This is the only external current callback. It can retire the export;
  // the following walk reads retained immutable metadata with no callbacks.
  guard !value.binding &&
    value.source.map(current => physical_equal(current, source)) == Some(true) else {
    return Err(Unavailable)
  }
  if empty {
    return Ok([])
  }
  guard references is Some(references) &&
    value.references.map(current => physical_equal(current, references)) ==
    Some(true) &&
    references.complete &&
    !references.revoked else {
    return Err(Unavailable)
  }
  let result : Array[String] = []
  let mut remaining = max_work
  for row in references.rows {
    if remaining == 0 {
      return Err(Wire(OrderLimit))
    }
    remaining -= 1
    for cell in row {
      if remaining == 0 {
        return Err(Wire(OrderLimit))
      }
      remaining -= 1
      for slot in cell {
        if remaining == 0 {
          return Err(Wire(OrderLimit))
        }
        remaining -= 1
        if slot is Some(reference) &&
          @admitted.reference_content_metadata(reference) is Some(_) {
          if result.length() == max_references {
            return Err(Wire(Encoding(@encode.OutputLimit)))
          }
          result.push(@admitted.reference_identity_cid(reference))
        }
      }
    }
  }
  Ok(result)
}

///|
/// Both the transient export and its explicit retained successor use this
/// same per-cell inventory. Reading it never creates another Reference.
fn original_export_content_reference(
  references : CompletedExportReferences,
  row : Int32,
  column : Int32,
) -> @admitted.ReferenceValue? {
  guard references.complete &&
    !references.revoked &&
    references.rows.get(row) is Some(cells) &&
    cells.get(column) is Some(cell) &&
    cell.length() == 1 &&
    cell[0] is Some(reference) &&
    @admitted.reference_content_metadata(reference) is Some(_) &&
    @admitted.reference_available(reference) else {
    return None
  }
  // Availability calls the original Host. A callback may retire this export
  // while still returning true; do not cache its pre-callback custody check.
  guard references.complete &&
    !references.revoked &&
    references.rows.get(row) is Some(current_cells) &&
    current_cells.get(column) is Some(current_cell) &&
    current_cell.length() == 1 &&
    current_cell[0] is Some(current_reference) &&
    physical_equal(current_reference, reference) else {
    return None
  }
  Some(reference)
}

///|
/// Resolve the checked source field in the exact export view. The bounded
/// scan borrows the existing names; it neither copies their inventory nor
/// interprets a caller's row/Reference envelope.
pub fn completed_relation_export_content_field(
  value : CompletedRelationExportReceipt,
  row : Int32,
  field : @schema.Field,
  max_fields : Int32,
  max_work : Int32,
) -> Result[@admitted.ReferenceValue, CompletedExportIssue] {
  original_export_content_field(
    value.fields,
    row,
    field,
    max_fields,
    max_work,
    column => completed_relation_export_content_reference(value, row, column),
  )
}

///|
fn original_export_content_field(
  names : Array[String],
  row : Int32,
  field : @schema.Field,
  max_fields : Int32,
  max_work : Int32,
  read : (Int32) -> @admitted.ReferenceValue?,
) -> Result[@admitted.ReferenceValue, CompletedExportIssue] {
  if row < 0 || max_fields < 0 || max_work < 0 {
    return Err(Admission(InvalidCaptureLimits))
  }
  guard field.contract.shape is @contract.ContentRef(..) else {
    return Err(InvalidTarget)
  }
  if names.length() > max_fields || names.length() > max_work {
    return Err(Admission(CaptureLimit))
  }
  let expected = @schema.field_reference_name(field)
  let mut remaining = max_work - names.length()
  for column, name in names {
    if name.length() > remaining {
      return Err(Admission(CaptureLimit))
    }
    remaining -= name.length()
    if expected.length() > remaining {
      return Err(Admission(CaptureLimit))
    }
    remaining -= expected.length()
    if name == expected {
      guard read(column) is Some(reference) else { return Err(Unavailable) }
      if !@admitted.reference_compatible(reference, field.contract) {
        return Err(ForeignMaterial)
      }
      return Ok(reference)
    }
  }
  Err(InvalidTarget)
}

///|
// Even a reference-typed schema has no row authority to retain when its
// completed view has zero rows.
fn completed_export_needs_reference_inventory(
  schema : @schema.Schema,
  rows : Int32,
  max_schema_nodes : Int32,
  reserve~ : ((Int32) -> Bool)? = None,
) -> Bool {
  rows != 0 &&
  managed_schema_reference_free(schema, max_schema_nodes, reserve~) !=
  Some(true)
}

///|
/// Use the completed export's original schema predicate before quoting its
/// reference table. The caller funds each new pending-schema extent first.
/// A structural proof that exceeds its node limit retains the table, just
/// as the actual export does. Workspace refusal stops this preparation.
pub fn completed_export_reference_capacity(
  schema : @schema.Schema,
  rows : Int32,
  max_schema_nodes : Int32,
  limits : ValueLimits,
  reserve_pending : (Int32) -> Bool,
) -> ExecutionCapacity? {
  let funded = Ref(true)
  let needs_inventory = completed_export_needs_reference_inventory(
    schema,
    rows,
    max_schema_nodes,
    reserve=Some(count => {
      funded.val = reserve_pending(count)
      funded.val
    }),
  )
  if !funded.val {
    return None
  }
  if !needs_inventory {
    return execution_capacity(0L, 0L)
  }
  completed_export_reference_array_capacity(
    rows,
    @schema.field_count(schema),
    limits,
  )
}

///|
// The table owns new arrays and Some records. Reference values remain
// borrowed. Each appending cursor has first measured its Reference as a
// value node, and every row, cell and Reference push spends a structural slot.
fn completed_export_reference_array_capacity(
  rows : Int32,
  columns : Int32,
  limits : ValueLimits,
) -> ExecutionCapacity? {
  guard rows >= 0 &&
    columns >= 0 &&
    checked_row_slots_add(limits.max_nodes, limits.max_nodes)
    is Some(slot_limit) else {
    return None
  }
  let slot_limit = slot_limit.to_int64()
  let children = Int64::min(
    slot_limit,
    completed_export_reference_structure(rows, columns),
  )
  let refs = if columns == 0 { 0L } else { limits.max_nodes.to_int64() }
  completed_export_reference_capacity_for_slots(
    children,
    Int64::min(slot_limit, children + refs),
    refs,
  )
}

///|
fn completed_export_reference_capacity_for_slots(
  structure : Int64,
  slots : Int64,
  references : Int64,
) -> ExecutionCapacity? {
  let cost = fn(growing) {
    preparation_array_representation(structure + 1L, slots, growing).bind(arrays => {
      preparation_representation_cost({
        ..arrays,
        record_headers: arrays.record_headers + 2L + references,
        reference_slots: arrays.reference_slots + 2L + references,
        scalar_words: arrays.scalar_words + 5L + references,
      })
    })
  }
  guard cost(false) is Some(retained) && cost(true) is Some(execution) else {
    return None
  }
  execution_capacity(retained, execution)
}

///|
fn completed_export_reference_structure(rows : Int32, columns : Int32) -> Int64 {
  rows.to_int64() * (1L + columns.to_int64())
}

///|
/// Row and column entries are bounded by admitted row/key nodes, and authority
/// entries by admitted value nodes. Logical value work is not charged twice.
fn prepare_completed_export_references(
  rows : Int32,
  columns : Int32,
  limits : ValueLimits,
) -> Result[CompletedExportReferences, CompletedExportIssue] {
  let structural_slots = completed_export_reference_structure(rows, columns)
  if structural_slots > 2147483647L {
    return Err(Admission(InvalidCaptureLimits))
  }
  let slots = Int64::min(
    2147483647L,
    structural_slots + limits.max_nodes.to_int64(),
  ).to_int()
  Ok({
    workspace: row_workspace(slots),
    rows: [],
    complete: false,
    revoked: false,
  })
}

///|
// The original owner's growth receives retained growth and serial scratch.
// Fund all row/column slots before the first push and each measured reference
// before holding it. The admitted value and the already measured wire stay
// borrowed from the same export.
fn fund_completed_export_references(
  stream : CompletedOutputExport,
  references : CompletedExportReferences,
  occurrences : Int64,
  fund : (Int64, Int64) -> Bool,
) -> CompletedExportIssue? {
  let structure = completed_export_reference_structure(
    IndexedRows::row_count(stream.rows),
    IndexedRows::column_count(stream.rows),
  )
  guard completed_export_reference_capacity_for_slots(
      structure,
      structure + occurrences,
      occurrences,
    )
    is Some(next) else {
    return Some(Admission(CaptureLimit))
  }
  let retained = if occurrences == 0L {
    next.retained_bytes
  } else {
    guard completed_export_reference_capacity_for_slots(
        structure,
        structure + occurrences - 1L,
        occurrences - 1L,
      )
      is Some(previous) else {
      return Some(Admission(CaptureLimit))
    }
    next.retained_bytes - previous.retained_bytes
  }
  let scratch = next.execution_bytes - next.retained_bytes
  let accepted = fund(retained, scratch)
  // The original owner can revoke the active stream while reserving backing.
  if stream.source is None || references.revoked {
    return Some(Unavailable)
  }
  if !accepted {
    return Some(Admission(CaptureLimit))
  }
  None
}

///|
fn advance_completed_export_reference_reclamation(
  value : CompletedExportReferences,
  quantum : Int32,
) -> Bool {
  if !value.revoked || quantum <= 0 {
    return false
  }
  for _ in 0..<quantum {
    guard value.rows.last() is Some(row) else {
      value.rows = []
      return value.workspace.live == 0
    }
    if row.last() is Some(cell) {
      if cell.is_empty() {
        row[row.length() - 1] = []
        row.pop() |> ignore
      } else {
        cell[cell.length() - 1] = None
        cell.pop() |> ignore
      }
    } else {
      value.rows[value.rows.length() - 1] = []
      value.rows.pop() |> ignore
    }
    release_slots(value.workspace, 1)
  }
  if value.rows.is_empty() {
    value.rows = []
    value.workspace.live == 0
  } else {
    false
  }
}

///|
/// Re-admission borrows only this exact exported row, never a search through
/// other rows or old cell buffers. The parser's own finite row budget bounds
/// the temporary immutable authority view used by its existing reissuer.
fn completed_export_reference_row(
  value : CompletedExportReferences,
  row : Int32,
  max_nodes : Int32,
) -> Array[Array[@admitted.ReferenceValue]]? {
  if !value.complete || value.revoked || max_nodes < 0 {
    return None
  }
  guard value.rows.get(row) is Some(cells) && cells.length() <= max_nodes else {
    return None
  }
  let mut remaining = max_nodes - cells.length()
  let result = []
  for cell in cells {
    if cell.length() > remaining {
      return None
    }
    remaining -= cell.length()
    let references = []
    for item in cell {
      guard item is Some(reference) else { return None }
      references.push(reference)
    }
    result.push(references)
  }
  Some(result)
}

///|
/// Revocation of an unfinished export is immediate; retirement is separately
/// driven before its existing owner may return the retained allowance.
pub fn advance_cancel_completed_output_export(
  value : CompletedOutputExport,
  quantum : Int32,
) -> Bool {
  cancel_completed_output_export(value)
  if value.reading {
    return false
  }
  match value.references {
    None => true
    Some(references) =>
      advance_completed_export_reference_reclamation(references, quantum)
  }
}

///|
pub fn advance_cancel_completed_export_receipt(
  value : CompletedOutputExportReceipt,
  quantum : Int32,
) -> Bool {
  cancel_completed_export_receipt(value)
  if value.binding {
    return false
  }
  match value.references {
    None => true
    Some(references) =>
      advance_completed_export_reference_reclamation(references, quantum)
  }
}

///|
/// Attached authority requires an unavailable physical Store. Reference-free
/// material has no authority roots to retire; this does not establish physical
/// release, which remains a separate obligation of its existing Store owner.
pub fn advance_retained_output_reference_reclamation(
  material : RetainedOutputMaterial,
  quantum : Int32,
) -> Bool {
  match material.references {
    None => true
    Some(references) => {
      if (material.available)() {
        return false
      }
      references.revoked = true
      advance_completed_export_reference_reclamation(references, quantum)
    }
  }
}
