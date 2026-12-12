///|
/// The original export's reference inventory can outlive its transient row
/// stream only through an explicit custody move. No rows or references copy.
priv struct CompletedContentReferencesOriginal {
  mut view : CompletedContentReferences?
  mut references : CompletedExportReferences?
  mut receipt : CompletedRelationExportReceipt?
  mut replay : CompletedContentReplay?
}

///|
priv enum CompletedContentReplay {
  Available(CompletedOutput)
  Issued(CompletedOutput)
}

///|
struct CompletedContentReferences {
  mut original : CompletedContentReferencesOriginal?
}

///|
/// Must run while the exact finished export is still current, before its
/// normal finally retires that receipt. The caller retains its original pin
/// and owns bounded retirement of this same inventory, not a second export.
pub fn take_completed_relation_content_references(
  receipt : CompletedRelationExportReceipt,
  retain_replay~ : Bool = false,
) -> Result[CompletedContentReferences, CompletedExportIssue] {
  guard !receipt.rows.binding &&
    receipt.rows.source is Some(source) &&
    receipt.rows.references is Some(references) &&
    references.complete &&
    !references.revoked &&
    completed_output_available(source) else {
    return Err(Unavailable)
  }
  // The source liveness callback may itself retire this receipt.
  guard receipt.rows.source is Some(current) &&
    physical_equal(current, source) &&
    receipt.rows.references is Some(current_references) &&
    physical_equal(current_references, references) &&
    references.complete &&
    !references.revoked else {
    return Err(Unavailable)
  }
  // Consume the transient owner's right to bind or reissue this export.
  // Immutable row/schema/CID facts stay on the original receipt as DATA.
  receipt.rows.source = None
  receipt.rows.references = None
  let original : CompletedContentReferencesOriginal = {
    view: None,
    references: Some(references),
    receipt: Some(receipt),
    replay: if retain_replay {
      Some(Available(source))
    } else {
      None
    },
  }
  let view : CompletedContentReferences = { original: Some(original), }
  original.view = Some(view)
  Ok(view)
}

///|
fn current_completed_content_replay(
  value : CompletedContentReferences,
  receipt : CompletedRelationExportReceipt,
) -> (CompletedContentReferencesOriginal, CompletedContentReplay)? {
  guard value.original is Some(original) &&
    original.view is Some(view) &&
    physical_equal(view, value) &&
    original.receipt is Some(retained) &&
    physical_equal(retained, receipt) &&
    original.references is Some(references) &&
    original.replay is Some(replay) &&
    !references.revoked else {
    return None
  }
  let source = match replay {
    Available(source) | Issued(source) => source
  }
  guard completed_output_available(source) &&
    value.original is Some(current) &&
    physical_equal(current, original) &&
    !references.revoked &&
    original.replay is Some(current_replay) else {
    return None
  }
  Some((original, current_replay))
}

///|
/// The source payload may seal only while its moved inventory and exact
/// export still belong to the live owner that issued the replay.
pub fn completed_content_replay_current(
  value : CompletedContentReferences,
  receipt : CompletedRelationExportReceipt,
) -> Bool {
  current_completed_content_replay(value, receipt) is Some((_, Issued(_)))
}

///|
/// Consume the one replay retained at the move. The old receipt remains
/// closed, and neither another export nor a copied view can borrow this one.
pub fn replay_completed_content_export(
  value : CompletedContentReferences,
  stream : CompletedOutputExport,
  receipt : CompletedRelationExportReceipt,
  values : ValueLimits,
  wire : RowWireLimits,
  max_batch_bytes : Int32,
) -> Result[CompletedOutputExport, CompletedExportIssue] {
  guard physical_equal(stream.export_identity, receipt.rows.export_identity) else {
    return Err(ForeignMaterial)
  }
  guard current_completed_content_replay(value, receipt)
    is Some((original, Available(source))) else {
    return Err(Closed)
  }
  original.replay = Some(Issued(source))
  let replay = replay_finished_completed_export(
    stream, receipt, source, values, wire, max_batch_bytes,
  )
  guard replay is Ok(child) else { return replay }
  if !completed_content_replay_current(value, receipt) {
    cancel_completed_output_export(child)
    return Err(Unavailable)
  }
  Ok(child)
}

///|
fn completed_content_reference_at(
  value : CompletedContentReferences,
  row : Int32,
  column : Int32,
) -> @admitted.ReferenceValue? {
  guard value.original is Some(original) &&
    original.view.map(issued => physical_equal(issued, value)) == Some(true) &&
    original.references is Some(references) &&
    original.receipt is Some(receipt) &&
    @schema.field_at(receipt.rows.content.schema, column) is Some(field) &&
    field.contract.shape is @contract.ContentRef(..) &&
    original_export_content_reference(references, row, column)
    is Some(reference) else {
    return None
  }
  guard value.original is Some(current) &&
    physical_equal(current, original) &&
    original.references.map(current => physical_equal(current, references)) ==
    Some(true) else {
    return None
  }
  Some(reference)
}

///|
pub fn completed_content_reference_field(
  value : CompletedContentReferences,
  row : Int32,
  field : @schema.Field,
  max_fields : Int32,
  max_work : Int32,
) -> Result[@admitted.ReferenceValue, CompletedExportIssue] {
  guard value.original is Some(original) && original.receipt is Some(receipt) else {
    return Err(Unavailable)
  }
  original_export_content_field(
    receipt.fields,
    row,
    field,
    max_fields,
    max_work,
    column => completed_content_reference_at(value, row, column),
  )
}

///|
/// Logical revocation is immediate; actual array scrubbing consumes bounded
/// work. False retains the same inventory and its original parent's custody.
pub fn advance_release_completed_content_references(
  value : CompletedContentReferences,
  quantum : Int32,
) -> Bool {
  guard value.original is Some(original) else { return true }
  if original.view.map(issued => physical_equal(issued, value)) != Some(true) {
    return false
  }
  guard original.references is Some(references) else { return false }
  references.revoked = true
  original.replay = None
  if !advance_completed_export_reference_reclamation(references, quantum) {
    return false
  }
  original.references = None
  original.receipt = None
  original.view = None
  value.original = None
  true
}
