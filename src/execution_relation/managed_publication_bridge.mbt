///|
/// Original producer re-admission dimensions. This immutable data projection
/// is not execution authority; a backend must bind it to its sealed policy and
/// exact live Run before publication borrows it. Final Result encoding and
/// ordering workspace are deliberately absent from this ingress record.
pub(all) struct ManagedPublicationBridgeLimits {
  entries : Int32
  name_bytes : Int32
  max_rows : Int32
  values : ValueLimits
  row : RetainedRowDecodeLimits
}

///|
/// Bounded re-admission of one exact managed Relation generation for formal
/// publication. The installed representation reader supplies rows while the
/// common runtime retains the completion, schema, and occurrence authority.
struct ManagedPublicationBridge[T] {
  output : ManagedCompletedOutput[T]
  references : ManagedProducerReferences
  admitted : AdmittedOutput
  rows : Ref[AdmittedOutputRows?]
  port : TrustedOutputPort[Unit]
  live : Ref[Bool]
  mut imported_rows : Int32
  mut finished : Bool
  mut completed : CompletedOutput?
}

///|
/// Re-admission inherits the exact receiving identities already verified by
/// managed completion. It does not reacquire or require a live upstream input.
/// This private constructor cannot turn raw material into completion proof.
fn[T] prepare_managed_bridge_output_port(
  output : ManagedCompletedOutput[T],
  max_entries : Int32,
  max_name_bytes : Int32,
  verify : (Unit) -> AdmittedOutputRows?,
) -> Result[TrustedOutputPort[Unit], TrustedOutputIssue] {
  if max_entries < 0 || max_name_bytes < 0 {
    return Err(InvalidLimits)
  }
  if !managed_completed_output_available(output) {
    return Err(Unverified)
  }
  if output.bindings.length() > max_entries {
    return Err(Limit)
  }
  let (id, names, _) = match
    validate_trusted_output_contract(
      output.preparation,
      output.target,
      max_entries,
      max_name_bytes,
      None,
      verified_managed_inputs=true,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    generated: output.preparation,
    target: output.target,
    id,
    names,
    verify,
    input_bindings: output.bindings.copy(),
  })
}

///|
/// Geometry for re-admitting this already measured original. Policy ceilings
/// remain the execution checks; they are not retained row/body demand.
pub fn[T] managed_publication_bridge_import_geometry(
  output : ManagedCompletedOutput[T],
  material : ManagedRetainedOutput[T],
  max_columns : Int32,
  max_row_bytes : Int32,
) -> ManagedPublicationBridgeLimits? {
  if !managed_completed_output_available(output) ||
    !managed_completed_output_matches_material(output, material) {
    return None
  }
  let receipt = material.receipt
  guard managed_output_value_row_wire_bound(
      receipt,
      None,
      max_columns,
      max_row_bytes,
    )
    is Some(bytes) &&
    trusted_output_metadata_demand(output.preparation, output.target)
    is Some((entries, name_bytes)) else {
    return None
  }
  // Cached canonical cell nodes plus row/field wrappers bound one parser
  // window. Text/wire bytes remain a separate dimension, never node demand.
  guard checked_preparation_add_product(1L, receipt.measured.2.to_int64(), 2L)
    is Some(nodes) &&
    checked_preparation_add_product(
      nodes,
      @schema.field_count(receipt.schema).to_int64(),
      2L,
    )
    is Some(nodes) &&
    nodes <= 2147483647L &&
    receipt.measured_depth <= 2147483645 else {
    return None
  }
  Some({
    // The trusted output port reads the original schema and retained identity
    // even when the measured row envelope has no values to carry.
    entries: Int32::max(output.bindings.length(), entries),
    name_bytes,
    max_rows: receipt.rows,
    values: {
      max_nodes: receipt.usage.nodes,
      max_text_bytes: receipt.usage.text_bytes,
      max_depth: receipt.measured_depth,
      max_work: receipt.usage.work,
    },
    row: {
      max_bytes: bytes,
      max_nodes: nodes.to_int(),
      // The producer's shape includes its configured measurement depth.
      // Retained row admission still applies the existing codec ceiling.
      max_depth: Int32::min(receipt.measured_depth + 2, 64),
      max_text_bytes: bytes,
    },
  })
}

///|
/// Quote the same material's ingress and checked Result row without reading
/// any rows. A bound above the integer wire domain stays unproven.
pub fn[T] managed_publication_bridge_result_geometry(
  output : ManagedCompletedOutput[T],
  material : ManagedRetainedOutput[T],
  result : ManagedResultOccurrence,
  max_columns : Int32,
  max_row_bytes : Int32,
) -> (ManagedPublicationBridgeLimits, Int32?)? {
  managed_publication_bridge_import_geometry(
    output, material, max_columns, max_row_bytes,
  ).map(geometry => {
    let row = managed_output_value_row_wire_bound(
      material.receipt,
      Some(result),
      max_columns,
      2147483647,
    )
    (geometry, row)
  })
}

///|
/// Fixed field and binding slots from the original managed output. This
/// sizing read does not inspect rows or grant permission to copy them.
pub fn[T] managed_publication_bridge_fixed_entries(
  output : ManagedCompletedOutput[T],
) -> Int32 {
  Int32::max(
    output.bindings.length(),
    @schema.field_count(output.material.receipt.schema),
  )
}

///|
/// Check the original one-row ingress limits from its sealed schema and
/// column measurements. The receipt's total scan nodes describe all rows,
/// whereas a decoder could only ever inspect one encoded row at a time.
pub fn[T] managed_publication_original_fits_row_limits(
  output : ManagedCompletedOutput[T],
  material : ManagedRetainedOutput[T],
  limits : RetainedRowDecodeLimits,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Bool {
  guard managed_completed_output_available(output) &&
    managed_completed_output_matches_material(output, material) &&
    limits.max_depth >= 0 &&
    limits.max_depth <= 64 &&
    output.bindings.length() <= max_entries else {
    return false
  }
  let receipt = material.receipt
  guard managed_output_value_row_wire_bound(
      receipt,
      None,
      max_entries,
      limits.max_bytes,
    )
    is Some(bytes) &&
    bytes <= limits.max_text_bytes &&
    bytes <= max_name_bytes else {
    return false
  }
  let fields = @schema.field_count(receipt.schema)
  let flat = for index in 0..<fields {
    let field = @schema.field_at(receipt.schema, index).unwrap()
    // The canonical wire emits these admitted scalar shapes as one
    // JSON token, even when their typed representation carries extra data.
    match @schema.field_contract(field).shape {
      @contract.Text(_)
      | @contract.Number
      | @contract.Boolean
      | @contract.Timestamp
      | @contract.Date
      | @contract.Decimal(..)
      | @contract.Signed64
      | @contract.Bytes => ()
      @contract.Json
      | @contract.Array(_, ..)
      | @contract.Object(_)
      | @contract.Vector(..)
      | @contract.ResourceRef(..)
      | @contract.ContentRef(..) => break false
    }
  } nobreak {
    true
  }
  if flat {
    // One enclosing object, with at most one key and one JSON leaf per field.
    // A flat member is at depth one in the original decoder.
    limits.max_depth >= 1 &&
    1L + 2L * fields.to_int64() <= limits.max_nodes.to_int64()
  } else {
    // Each lexical node consumes at least one wire byte. Reserve two outer
    // levels over the measurement's admitted value-depth bound.
    bytes <= limits.max_nodes &&
    receipt.measured_depth.to_int64() + 2L <= limits.max_depth.to_int64()
  }
}

///|
pub fn[T] prepare_managed_publication_bridge(
  output : ManagedCompletedOutput[T],
  material : ManagedRetainedOutput[T],
  max_rows : Int32,
  values : ValueLimits,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[ManagedPublicationBridge[T], ManagedProducerBridgeIssue] {
  if !managed_completed_output_available(output) ||
    !managed_completed_output_matches_material(output, material) {
    return Err(Unavailable)
  }
  let receipt = output.material.receipt
  let references = if receipt.reference_rows.length() == receipt.rows {
    ExactRows
  } else if receipt.reference_rows.length() == 0 &&
    managed_schema_reference_free(receipt.schema, max_entries) == Some(true) {
    ReferenceFree
  } else {
    return Err(Wire(InvalidShape))
  }
  let admitted = match
    prepare_admitted_output(
      completion_preparation_owner(output.preparation),
      output.target,
      max_rows,
      values,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Admission(issue))
  }
  let rows : Ref[AdmittedOutputRows?] = Ref(None)
  let live = Ref(true)
  let port = match
    prepare_managed_bridge_output_port(output, max_entries, max_name_bytes, fn(
      _,
    ) {
      if live.val && managed_completed_output_available(output) {
        rows.val
      } else {
        None
      }
    }) {
    Ok(value) => value
    Err(issue) => {
      cancel_admitted_output(admitted) |> ignore
      return Err(Completion(issue))
    }
  }
  Ok({
    output,
    references,
    admitted,
    rows,
    port,
    live,
    imported_rows: 0,
    finished: false,
    completed: None,
  })
}

///|
pub fn[T] append_managed_publication_bridge_wire(
  bridge : ManagedPublicationBridge[T],
  text : String,
  limits : RetainedRowDecodeLimits,
) -> Result[Unit, ManagedProducerBridgeIssue] {
  if !bridge.live.val ||
    bridge.finished ||
    !managed_completed_output_available(bridge.output) {
    return Err(Closed)
  }
  let receipt = bridge.output.material.receipt
  let appended = match bridge.references {
    ReferenceFree => append_admitted_output_wire(bridge.admitted, text, limits)
    ExactRows => {
      guard receipt.reference_rows.get(bridge.imported_rows)
        is Some(source_references) else {
        close_managed_publication_bridge(bridge)
        return Err(Wire(InvalidShape))
      }
      append_admitted_output_wire_references(
        bridge.admitted,
        text,
        limits,
        reference_cells=source_references,
      )
    }
  }
  match appended {
    Ok(_) => {
      bridge.imported_rows += 1
      Ok(())
    }
    Err(Wire(issue)) => {
      close_managed_publication_bridge(bridge)
      Err(Wire(issue))
    }
    Err(Admission(issue)) => {
      close_managed_publication_bridge(bridge)
      Err(Admission(issue))
    }
  }
}

///|
/// Completed value admission from this same live publication copy. This reads
/// DATA only, after append has returned its transient decoder workspace.
pub fn[T] managed_publication_bridge_import_usage(
  bridge : ManagedPublicationBridge[T],
) -> ValueUsage? {
  if !bridge.live.val ||
    bridge.finished ||
    !bridge.admitted.buffer.open ||
    bridge.admitted.buffer.reading {
    return None
  }
  let budget = bridge.admitted.buffer.budget
  Some({ nodes: budget.nodes, text_bytes: budget.text, work: budget.work, })
}

///|
/// Immutable schema of the same receiving bridge. Omitted cells can still
/// consume retained value and name slots under this original schema.
pub fn[T] managed_publication_bridge_import_schema(
  bridge : ManagedPublicationBridge[T],
) -> @schema.Schema {
  bridge.admitted.buffer.schema
}

///|
/// A private Table projection still belongs to this exact completed generation.
/// It is not a public Result occurrence or publication capability.
pub fn[T] managed_publication_bridge_matches_table_input_export(
  bridge : ManagedPublicationBridge[T],
  output : ManagedCompletedOutput[T],
  preparation : CompletedTableInputRelationExportPreparation,
  occurrence : ManagedTableInputOccurrence,
) -> Bool {
  bridge.live.val &&
  managed_completed_output_available(output) &&
  managed_completed_same_occurrence(bridge.output, output) &&
  (match bridge.completed {
    Some(value) =>
      completed_table_input_export_preparation_matches_owner(
        preparation, occurrence, value,
      )
    None => false
  })
}

///|
pub fn[T] finish_managed_publication_bridge(
  bridge : ManagedPublicationBridge[T],
) -> Result[CompletedOutput, ManagedProducerBridgeIssue] {
  if !bridge.live.val ||
    bridge.finished ||
    !managed_completed_output_available(bridge.output) ||
    bridge.imported_rows != bridge.output.material.receipt.rows {
    return Err(Closed)
  }
  bridge.finished = true
  let rows = match finish_admitted_output(bridge.admitted) {
    Ok(value) => value
    Err(issue) => {
      bridge.live.val = false
      return Err(Admission(issue))
    }
  }
  bridge.rows.val = Some(rows)
  match complete_trusted_output(bridge.port, ()) {
    Ok(value) => {
      // Only the existing full-copy rule can seal this original occurrence.
      // Keep the bridge's readmission, generation and live callback unchanged.
      let converted = match
        bridge.output.material.receipt.completed_projection {
        Some((identity, target)) if target == value.target &&
          physical_equal(
            bridge.output.material.receipt.owner,
            @lower.sequence_owner(value.completion.sequence),
          ) =>
          {
            ..value,
            completion: { ..value.completion, result_identity: identity, },
          }
        _ => value
      }
      bridge.completed = Some(converted)
      Ok(converted)
    }
    Err(issue) => {
      bridge.live.val = false
      Err(Completion(issue))
    }
  }
}

///|
/// Match the exact re-admitted output owned by this bridge, not its value or
/// logical CID. A closed bridge cannot issue new export evidence.
pub fn[T] managed_publication_bridge_matches_result_export(
  bridge : ManagedPublicationBridge[T],
  output : ManagedCompletedOutput[T],
  preparation : CompletedResultRelationExportPreparation,
  occurrence : ManagedResultOccurrence,
) -> Bool {
  bridge.live.val &&
  managed_completed_output_available(output) &&
  managed_completed_same_occurrence(bridge.output, output) &&
  (match bridge.completed {
    Some(value) =>
      completed_result_export_preparation_matches_owner(
        preparation, occurrence, value,
      )
    None => false
  })
}

///|
pub fn[T] close_managed_publication_bridge(
  bridge : ManagedPublicationBridge[T],
) -> Unit {
  if bridge.live.val {
    bridge.live.val = false
    if !bridge.finished {
      cancel_admitted_output(bridge.admitted) |> ignore
    }
  }
}

///|
/// Callback-free derived-view lifetime only. It does not observe physical
/// availability, authorize a read, or acknowledge original reader cleanup.
pub fn[T] managed_publication_bridge_retained(
  bridge : ManagedPublicationBridge[T],
) -> Bool {
  bridge.live.val
}
