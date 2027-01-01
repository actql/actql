///|
/// Bounded serialization of an existing immutable cell representation. This is
/// conversion, never execution or a way to admit caller-supplied output values.
struct CompletedOutputExport {
  export_identity : Ref[Bool]
  mut source : CompletedOutput?
  rows : CompletedExportRows
  order : RowWireOrder
  ascii_keys : Array[@encode.PreparedOrderedAsciiKey?]
  schema : RelationSchemaIdentity?
  writer : @encode.Writer
  logical_writer : @encode.Writer?
  mut logical_mirror : @encode.ArrayHashMirror?
  budget : ValueBudget
  mut column_rows : Array[Int32]
  mut column_bytes : Array[Int32]
  mut column_nodes : Array[Int32]
  mut column_max_value_bytes : Array[Int32]
  mut column_null_rows : Array[Int32]
  mut column_admitted_depths : Array[Int32]
  mut measurement_refusal : @encode.OutputByteRefusal?
  measurement_max_bytes : Int32
  measurement_max_nodes : Int32
  measurement_max_depth : Int32
  max_batch_bytes : Int32
  mut drained_bytes : Int32
  // 0 unread, 1 individual rows, 2 fragments, 3 batched whole rows.
  mut batch_mode : Int32
  mut row : Int32
  mut reading : Bool
  mut poll_steps : Int32
  mut pending_row : CompletedExportRowProgress?
  mut spare_row : CompletedExportRowProgress?
  mut references : CompletedExportReferences?
}

///|
/// Resumable preparation for a checked Named Result view. Projection mapping
/// and stable ordering complete before the canonical row stream is exposed.
struct CompletedResultRelationExportPreparation {
  rows : CompletedResultRowsPreparation
  max_rows : Int32
  values : ValueLimits
  payload_wire : RowWireLimits
  logical_wire : RowWireLimits
  schema_limits : RelationSchemaIdentityLimits
  max_batch_bytes : Int32
  mut metadata : CompletedOutputExportPreparation?
  mut stream : CompletedOutputExport?
  mut closed : Bool
  mut advancing : Bool
  mut poll_work : Int32
}

///|
/// One exact export, consumable only with storage bound to its content receipt.
struct CompletedOutputExportReceipt {
  export_identity : Ref[Bool]
  mut source : CompletedOutput?
  content : AdmittedOutputStreamReceipt
  mut binding : Bool
  mut references : CompletedExportReferences?
}

///|
/// One publication export establishes the bare ordered-row receipt and the
/// registered logical Relation identity from the same immutable traversal.
struct CompletedRelationExportReceipt {
  rows : CompletedOutputExportReceipt
  logical : LogicalRelationIdentity
  schema : RelationSchemaIdentity
  fields : Array[String]
  measurement : CompletedRelationExportMeasurement
}

///|
/// Exact column summaries established by the same bounded traversal that
/// identifies a completed Relation. This is reusable measurement data, not an
/// issuer capability or physical-retention evidence.
pub(all) struct CompletedRelationExportMeasurement {
  row_count : Int32
  admission_nodes : Int32
  admission_text_bytes : Int32
  admission_work : Int32
  column_rows : Array[Int32]
  column_bytes : Array[Int32]
  column_nodes : Array[Int32]
  column_max_value_bytes : Array[Int32]
  column_null_rows : Array[Int32]
  column_admitted_depths : Array[Int32]
}

///|
/// An independent measurement snapshot with fixed-size column data for host boundaries.
pub(all) struct CompletedRelationExportFixedMeasurement {
  row_count : Int32
  admission_nodes : Int32
  admission_text_bytes : Int32
  admission_work : Int32
  column_rows : FixedArray[Int32]
  column_bytes : FixedArray[Int32]
  column_nodes : FixedArray[Int32]
  column_max_value_bytes : FixedArray[Int32]
  column_null_rows : FixedArray[Int32]
  column_admitted_depths : FixedArray[Int32]
}

///|
pub(all) enum CompletedExportIssue {
  Unavailable
  NotCellRepresentation
  InvalidTarget
  NotFinished
  Closed
  ForeignMaterial
  Admission(CaptureIssue)
  Wire(RowWireIssue)
  Schema(RelationSchemaIdentityIssue)
  ResultView(CompletedResultViewIssue)
  CanonicalRow
}

///|
pub fn prepare_completed_output_export(
  source : CompletedOutput,
  max_rows : Int32,
  values : ValueLimits,
  wire : RowWireLimits,
  max_batch_bytes : Int32,
) -> Result[CompletedOutputExport, CompletedExportIssue] {
  prepare_completed_export(
    source,
    None,
    max_rows,
    values,
    wire,
    None,
    None,
    max_batch_bytes,
  )
}

///|
/// Publication export hashes the registered logical Relation preimage while
/// returning only the physical ordered-row batches to the environment adapter.
pub fn prepare_completed_relation_export(
  source : CompletedOutput,
  max_rows : Int32,
  values : ValueLimits,
  payload_wire : RowWireLimits,
  logical_wire : RowWireLimits,
  schema_limits : RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
) -> Result[CompletedOutputExport, CompletedExportIssue] {
  prepare_completed_export(
    source,
    None,
    max_rows,
    values,
    payload_wire,
    Some(logical_wire),
    Some(schema_limits),
    max_batch_bytes,
  )
}

///|
/// Export one exact checked Named Result occurrence. Projection and total
/// publication order are applied as bounded index views before any identity is
/// established; cells remain in the completed producer representation.
pub fn prepare_completed_result_relation_export(
  source : CompletedOutput,
  occurrence : ManagedResultOccurrence,
  result_view : CompletedResultViewLimits,
  max_rows : Int32,
  values : ValueLimits,
  payload_wire : RowWireLimits,
  logical_wire : RowWireLimits,
  schema_limits : RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
) -> Result[CompletedOutputExport, CompletedExportIssue] {
  prepare_completed_export(
    source,
    Some((occurrence, result_view)),
    max_rows,
    values,
    payload_wire,
    Some(logical_wire),
    Some(schema_limits),
    max_batch_bytes,
  )
}

///|
pub fn start_completed_result_relation_export(
  source : CompletedOutput,
  occurrence : ManagedResultOccurrence,
  result_view : CompletedResultViewLimits,
  max_rows : Int32,
  values : ValueLimits,
  payload_wire : RowWireLimits,
  logical_wire : RowWireLimits,
  schema_limits : RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
) -> Result[CompletedResultRelationExportPreparation, CompletedExportIssue] {
  let rows = match
    start_completed_result_rows(source, occurrence, result_view) {
    Ok(value) => value
    Err(issue) => return Err(ResultView(issue))
  }
  Ok({
    rows,
    max_rows,
    values,
    payload_wire,
    logical_wire,
    schema_limits,
    max_batch_bytes,
    metadata: None,
    stream: None,
    closed: false,
    advancing: false,
    poll_work: 0,
  })
}

///|
pub fn cancel_completed_result_relation_export(
  value : CompletedResultRelationExportPreparation,
) -> Bool {
  if value.closed {
    false
  } else {
    value.closed = true
    cancel_completed_result_rows(value.rows) |> ignore
    if value.metadata is Some(metadata) {
      cancel_completed_output_export_preparation(metadata) |> ignore
    }
    value.metadata = None
    if value.stream is Some(stream) {
      cancel_completed_output_export(stream)
    }
    true
  }
}

///|
/// An optional metadata funding port admits the absolute next overlapping
/// inventory of this view. The caller has already backed Result mapping and
/// order. The original borrow is checked again before the funded step.
pub fn advance_completed_result_relation_export(
  value : CompletedResultRelationExportPreparation,
  quantum : Int32,
  before_metadata~ : ((ExecutionCapacity) -> Bool)? = None,
) -> Result[(Bool, Int32), CompletedExportIssue] {
  if value.closed || value.advancing || quantum <= 0 {
    return Err(Closed)
  }
  value.poll_work = 0
  value.advancing = true
  let result = (fn() -> Result[(Bool, Int32), CompletedExportIssue] {
    if !completed_output_available(value.rows.source) || value.closed {
      return Err(ResultView(Unavailable))
    }
    if value.stream is Some(_) {
      return Ok((true, 0))
    }
    let mut steps = 0
    while steps < quantum {
      if value.metadata is Some(metadata) {
        let (done, used) = match
          advance_completed_export_metadata_owned(
            metadata,
            quantum - steps,
            None,
            before_metadata~,
          ) {
          Ok(value) => value
          Err(issue) => {
            value.poll_work = steps + metadata.poll_work
            return Err(issue)
          }
        }
        steps += used
        value.poll_work = steps
        if done {
          value.stream = Some(
            match finish_completed_output_export_preparation(metadata) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            },
          )
          value.metadata = None
          return Ok((true, steps))
        }
      } else if value.rows.done {
        steps += 1
        value.poll_work = steps
        if before_metadata is Some(fund) {
          guard completed_export_metadata_start_capacity(
              value.rows.names.capacity().to_int64(),
              false,
            )
            is Some(capacity) else {
            return Err(Admission(CaptureLimit))
          }
          let funded = fund(capacity)
          if value.closed {
            return Err(Closed)
          }
          if !completed_output_available(value.rows.source) || value.closed {
            return Err(ResultView(Unavailable))
          }
          if !funded {
            return Err(Admission(CaptureLimit))
          }
        }
        let rows = match finish_completed_result_rows(value.rows) {
          Ok(value) => value
          Err(issue) => return Err(ResultView(issue))
        }
        guard completed_export_preparation_workspace_slots(
            value.payload_wire.max_columns,
          )
          is Some(slots) else {
          return Err(Wire(InvalidLimits))
        }
        value.metadata = Some(
          match
            start_completed_export_rows_metadata(
              value.rows.source,
              rows,
              value.max_rows,
              value.values,
              value.payload_wire,
              Some(value.logical_wire),
              Some(value.schema_limits),
              value.max_batch_bytes,
              slots,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          },
        )
      } else {
        let (_, used) = match
          advance_completed_result_rows(value.rows, quantum - steps) {
          Ok(value) => value
          Err(issue) => {
            value.poll_work = steps + value.rows.poll_work
            return Err(ResultView(issue))
          }
        }
        steps += used
        value.poll_work = steps
      }
    }
    Ok((false, steps))
  })()
  value.advancing = false
  if result is Err(_) {
    cancel_completed_result_relation_export(value) |> ignore
  }
  result
}

///|
/// Transport the SAME bounded view's observed poll work even if a later frame
/// fails. Successful work is unchanged; failure/cancel/re-read never synthesizes
/// work or releases the borrowed producer. Reentrant/closed entry performs none.
pub fn advance_completed_result_relation_export_progress(
  value : CompletedResultRelationExportPreparation,
  quantum : Int32,
) -> (Bool, Int32, CompletedExportIssue?) {
  if value.closed || value.advancing || quantum <= 0 {
    return (false, 0, Some(Closed))
  }
  match advance_completed_result_relation_export(value, quantum) {
    Ok((ready, work)) => (ready, work, None)
    Err(issue) => (false, value.poll_work, Some(issue))
  }
}

///|
pub fn finish_completed_result_relation_export_preparation(
  value : CompletedResultRelationExportPreparation,
) -> Result[CompletedOutputExport, CompletedExportIssue] {
  if value.closed || value.advancing {
    return Err(Closed)
  }
  guard value.stream is Some(stream) else { return Err(NotFinished) }
  value.advancing = true
  let available = completed_output_available(value.rows.source)
  value.advancing = false
  if value.closed {
    return Err(Closed)
  }
  if !available {
    cancel_completed_result_relation_export(value) |> ignore
    return Err(ResultView(Unavailable))
  }
  value.closed = true
  Ok(stream)
}

///|
/// A completed receipt may be used as evidence for this checked preparation
/// only when it came from the exact export stream owned by that preparation.
pub fn completed_result_export_preparation_matches_receipt(
  value : CompletedResultRelationExportPreparation,
  receipt : CompletedRelationExportReceipt,
  completed? : CompletedOutput,
) -> Bool {
  guard value.closed &&
    value.stream is Some(stream) &&
    receipt.rows.source is Some(source) &&
    completed.map(expected => physical_equal(expected, source)).unwrap_or(true) else {
    return false
  }
  let available = completed_output_available(source)
  // Availability may synchronously cancel this exact receipt/stream. Its
  // earlier alias is not a successful observation after that callback.
  available &&
  value.closed &&
  (value.stream is Some(actual) && physical_equal(actual, stream)) &&
  (receipt.rows.source is Some(actual) && physical_equal(actual, source)) &&
  physical_equal(stream.export_identity, receipt.rows.export_identity)
}

///|
/// Lend the exact finished Result order to its checked receiving ports. The
/// receiving Reader still owns its column projection. The export retains the
/// row index and the original producer remains the source of dependency proof.
pub fn borrow_completed_result_export_input(
  preparation : CompletedResultRelationExportPreparation,
  receipt : CompletedRelationExportReceipt,
  original : CompletedOutput,
  retained : () -> Bool,
) -> CompletedOutput? {
  guard completed_result_export_preparation_matches_receipt(
      preparation,
      receipt,
      completed=original,
    ) &&
    retained() &&
    receipt.rows.source is Some(source) &&
    physical_equal(source, original) else {
    return None
  }
  let current = () => retained() && receipt.rows.source is Some(_)
  if @results.port_order_term_count(preparation.rows.port) == 0 {
    return Some(restrict_completed_output(original, current))
  }
  guard preparation.stream is Some(stream) &&
    stream.rows.rows is Some(indices) &&
    original.table is Some(table) &&
    physical_equal(stream.rows.table, table) else {
    return None
  }
  let view = ResultOrderTable(
    table,
    indices,
    completed_output_original_occurrence(original),
  )
  Some({
    ..original,
    completion: {
      ..original.completion,
      result_identity: Ref(()),
      readmitted: true,
      store: ImportedStore(
        original.completion.store.input_count(),
        original.target,
        view,
      ),
      live: Some(restrict_completed_lifetime(original.completion, current)),
    },
    table: Some(view),
    representation: None,
  })
}

///|
/// The existing export reservation owns the row index. Only the ordered
/// table, original occurrence, distinct view identity, restricted store,
/// table Option and receipt liveness closure are the retained objects.
pub fn completed_result_export_input_view_capacity(
  preparation : CompletedResultRelationExportPreparation,
) -> ExecutionCapacity? {
  if @results.port_order_term_count(preparation.rows.port) == 0 {
    return preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 2L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).bind(bytes => execution_capacity(bytes, bytes))
  }
  preparation_representation_cost({
    record_headers: 6L,
    reference_slots: 10L,
    scalar_words: 2L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).bind(bytes => execution_capacity(bytes, bytes))
}

///|
/// The prepared view must belong to this exact named Result occurrence and
/// the completed generation returned by its managed import bridge.
pub fn completed_result_export_preparation_matches_owner(
  value : CompletedResultRelationExportPreparation,
  occurrence : ManagedResultOccurrence,
  completed : CompletedOutput,
) -> Bool {
  managed_result_occurrence_same(value.rows.occurrence, occurrence) &&
  physical_equal(value.rows.source, completed) &&
  completed_output_available(completed)
}

///|
fn prepare_completed_export(
  source : CompletedOutput,
  result_view : (ManagedResultOccurrence, CompletedResultViewLimits)?,
  max_rows : Int32,
  values : ValueLimits,
  wire : RowWireLimits,
  logical_wire : RowWireLimits?,
  schema_limits : RelationSchemaIdentityLimits?,
  max_batch_bytes : Int32,
) -> Result[CompletedOutputExport, CompletedExportIssue] {
  start_completed_export(
    source, result_view, max_rows, values, wire, logical_wire, schema_limits, max_batch_bytes,
  ).bind(drain_completed_export_preparation)
}

///|
// Same export owner and original validation order, without hiding metadata,
// schema or writer construction inside a draining constructor. Its caller can
// back each next transition before advancing this original preparation.
fn start_completed_export(
  source : CompletedOutput,
  result_view : (ManagedResultOccurrence, CompletedResultViewLimits)?,
  max_rows : Int32,
  values : ValueLimits,
  wire : RowWireLimits,
  logical_wire : RowWireLimits?,
  schema_limits : RelationSchemaIdentityLimits?,
  max_batch_bytes : Int32,
) -> Result[CompletedOutputExportPreparation, CompletedExportIssue] {
  if !completed_output_available(source) {
    return Err(Unavailable)
  }
  guard source.table is Some(_) else { return Err(NotCellRepresentation) }
  guard admitted_relation_output_target(
    @lower.sequence_owner(source.completion.sequence),
    source.target,
  ) else {
    return Err(InvalidTarget)
  }
  let rows = match result_view {
    None => completed_output_export_rows(source)
    Some((occurrence, limits)) =>
      match completed_result_export_rows(source, occurrence, limits) {
        Ok(value) => value
        Err(issue) => return Err(ResultView(issue))
      }
  }
  guard completed_export_preparation_workspace_slots(wire.max_columns)
    is Some(slots) else {
    return Err(Wire(InvalidLimits))
  }
  start_completed_export_rows_metadata(
    source, rows, max_rows, values, wire, logical_wire, schema_limits, max_batch_bytes,
    slots,
  )
}

///|
fn prepare_completed_export_rows(
  source : CompletedOutput,
  rows : CompletedExportRows,
  max_rows : Int32,
  values : ValueLimits,
  wire : RowWireLimits,
  logical_wire : RowWireLimits?,
  schema_limits : RelationSchemaIdentityLimits?,
  max_batch_bytes : Int32,
) -> Result[CompletedOutputExport, CompletedExportIssue] {
  guard completed_export_preparation_workspace_slots(wire.max_columns)
    is Some(slots) else {
    return Err(Wire(InvalidLimits))
  }
  start_completed_export_rows_metadata(
    source, rows, max_rows, values, wire, logical_wire, schema_limits, max_batch_bytes,
    slots,
  ).bind(drain_completed_export_preparation)
}

///|
/// Re-open the exact finished Result view as a bounded physical byte stream.
/// The first traversal establishes logical identity; this traversal lets a
/// durable adapter consume the same immutable view after its exact binding is
/// known. It neither re-evaluates the task nor re-admits caller data.
pub fn replay_completed_relation_export(
  value : CompletedOutputExport,
  receipt : CompletedRelationExportReceipt,
  values : ValueLimits,
  wire : RowWireLimits,
  max_batch_bytes : Int32,
) -> Result[CompletedOutputExport, CompletedExportIssue] {
  guard receipt.rows.source is Some(source) else { return Err(Closed) }
  replay_finished_completed_export(
    value, receipt, source, values, wire, max_batch_bytes,
  )
}

///|
fn replay_finished_completed_export(
  value : CompletedOutputExport,
  receipt : CompletedRelationExportReceipt,
  source : CompletedOutput,
  values : ValueLimits,
  wire : RowWireLimits,
  max_batch_bytes : Int32,
) -> Result[CompletedOutputExport, CompletedExportIssue] {
  if !physical_equal(value.export_identity, receipt.rows.export_identity) ||
    value.source is Some(_) ||
    value.row != IndexedRows::row_count(value.rows) {
    return Err(NotFinished)
  }
  if !completed_output_available(source) {
    return Err(Unavailable)
  }
  if !row_wire_valid_limits(wire) || max_batch_bytes < 1 {
    return Err(Wire(InvalidLimits))
  }
  prepare_completed_export_rows(
    source,
    value.rows,
    IndexedRows::row_count(value.rows),
    values,
    wire,
    None,
    None,
    max_batch_bytes,
  )
}

///|
pub fn cancel_completed_output_export(value : CompletedOutputExport) -> Unit {
  value.source = None
  if value.references is Some(references) && !references.complete {
    references.revoked = true
  }
  // An active callback only revokes; the enclosing poll closes its private
  // cursor after the current emitter transition has returned.
  if !value.reading {
    if value.pending_row is Some(cursor) {
      close_completed_export_row(cursor)
    }
    value.pending_row = None
    value.spare_row = None
    @encode.cancel_writer(value.writer)
    if value.logical_writer is Some(writer) {
      @encode.cancel_writer(writer)
    }
    value.logical_mirror = None
  }
}

///|
fn next_completed_output_export_with_growth(
  value : CompletedOutputExport,
  batch : Bool,
  before_batch_growth : ((Int32) -> Result[Bool, CompletedExportIssue])?,
  before_row_start~ : (() -> Result[Bool, CompletedExportIssue])? = None,
  fund_references~ : ((Int64, Int64) -> Bool)? = None,
) -> Result[String?, CompletedExportIssue] {
  guard completed_output_export_workspace_slots(value.budget.limits, {
      max_columns: 0,
      max_order_work: 0,
      max_bytes: value.measurement_max_bytes,
      max_nodes: value.measurement_max_nodes,
      max_depth: value.measurement_max_depth,
    })
    is Some(slots) else {
    return Err(Admission(InvalidCaptureLimits))
  }
  while true {
    let result = match
      advance_completed_output_export_with_row_start(
        value,
        64,
        slots,
        batch,
        before_batch_growth,
        before_row_start,
        fund_references~,
      ) {
      Ok(result) => result
      Err(issue) => return Err(issue)
    }
    if result.batch is Some(batch) {
      return Ok(Some(batch))
    }
    if result.complete {
      return Ok(None)
    }
  } nobreak {
    Err(Closed)
  }
}

///|
/// Returns one canonical row batch, or None once all original rows were read.
/// The final array delimiter and receipt still require finish; None is not proof
/// of storage, success, or a complete identity.
/// The funding callbacks cover the original writer and cursor before they
/// traverse, emit or retain the next measured part of the export.
pub fn next_completed_output_export(
  value : CompletedOutputExport,
  batch~ : Bool = false,
  before_emit~ : ((ExecutionCapacity) -> Bool)? = None,
  before_measure~ : ((ExecutionCapacity) -> Bool)? = None,
  fund_references~ : ((Int64, Int64) -> Bool)? = None,
) -> Result[String?, CompletedExportIssue] {
  let traversal = if before_measure is Some(_) {
    guard completed_output_export_workspace_slots(value.budget.limits, {
        max_columns: 0,
        max_order_work: 0,
        max_bytes: value.measurement_max_bytes,
        max_nodes: value.measurement_max_nodes,
        max_depth: value.measurement_max_depth,
      })
      is Some(slots) &&
      completed_export_row_traversal_capacity(value, slots) is Some(capacity) else {
      return Err(Admission(CaptureLimit))
    }
    Some(capacity)
  } else {
    None
  }
  let fund_measure = before_measure.map(fund => {
    fn() {
      let pending = @encode.observed_writer_usage(value.writer).0 -
        value.drained_bytes
      guard traversal is Some(traversal) &&
        completed_export_row_writer_capacity(value, pending).bind(writers => {
          add_execution_capacity(writers, traversal)
        })
        is Some(capacity) else {
        return Err(CompletedExportIssue::Admission(CaptureLimit))
      }
      Ok(fund(capacity))
    }
  })
  let fund_emit = before_emit.map(fund => {
    fn(bytes) {
      let writers = completed_export_row_writer_capacity(value, bytes)
      let quote = match traversal {
        Some(traversal) =>
          writers.bind(writers => add_execution_capacity(writers, traversal))
        None => writers
      }
      guard quote is Some(capacity) else {
        return Err(CompletedExportIssue::Admission(CaptureLimit))
      }
      Ok(fund(capacity))
    }
  })
  next_completed_output_export_with_growth(
    value,
    batch,
    fund_emit,
    before_row_start=fund_measure,
    fund_references~,
  )
}

///|
/// Return the next checked Result row as an owned canonical value alongside
/// the same bounded bytes already hashed by the export. Only one row is
/// parsed at a time; no environment adapter reconstructs the full Relation.
/// The leading array delimiter is part of the stored byte batch, but not of
/// the row value. A conversion failure poisons this export occurrence.
/// before_measure funds the row cursor, measurement writer and open export
/// writers before traversal. before_emit uses the measured row bound before
/// either writer emits it. before_decode then receives the emitted
/// batch bytes, row nodes and enclosing-array-adjusted depth before decoding.
/// The original owner can fund reference inventory at each measured slot.
pub fn next_completed_output_export_canonical_row(
  value : CompletedOutputExport,
  max_nodes : Int32,
  max_depth : Int32,
  max_utf16_units : Int32,
  before_decode~ : ((Int32, Int32, Int32) -> Bool)? = None,
  before_emit~ : ((ExecutionCapacity) -> Bool)? = None,
  before_measure~ : ((ExecutionCapacity) -> Bool)? = None,
  fund_references~ : ((Int64, Int64) -> Bool)? = None,
) -> Result[(Int32, String, @identity.CanonicalValue)?, CompletedExportIssue] {
  if max_nodes < 1 || max_depth < 1 || max_utf16_units < 0 {
    return Err(CanonicalRow)
  }
  let index = value.row
  let (before_bytes, before_nodes, _) = if before_decode is Some(_) {
    @encode.observed_writer_usage(value.writer)
  } else {
    (0, 0, 0)
  }
  let batch = match
    next_completed_output_export(
      value,
      before_emit~,
      before_measure~,
      fund_references~,
    ) {
    Ok(Some(batch)) => batch
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  if batch.length() < 2 ||
    batch[0].to_int() != (if index == 0 { 91 } else { 44 }) {
    value.source = None
    return Err(CanonicalRow)
  }
  if before_decode is Some(reserve) {
    let (bytes, nodes, depth) = @encode.observed_writer_usage(value.writer)
    let prefix = if index == 0 { 1 } else { 0 }
    guard value.source is Some(source) &&
      !value.reading &&
      value.row == index + 1 &&
      bytes > before_bytes &&
      nodes > before_nodes &&
      depth > 1 else {
      cancel_completed_output_export(value)
      return Err(CanonicalRow)
    }
    value.reading = true
    let admitted = reserve(
      bytes - before_bytes + prefix,
      nodes - before_nodes,
      depth - 1,
    )
    let current = value.source is Some(_) &&
      completed_output_available(source) &&
      value.source.map(original => physical_equal(original, source)) ==
      Some(true)
    value.reading = false
    if !current || !admitted {
      cancel_completed_output_export(value)
      return Err(if current { Admission(CaptureLimit) } else { Unavailable })
    }
  }
  let row = @identity.from_json(
    @json.parse(batch[1:].to_owned()),
    max_nodes,
    max_depth,
    max_utf16_units,
    data_keys=true,
  ) catch {
    _ => {
      value.source = None
      return Err(CanonicalRow)
    }
  }
  if @identity.object_field_count(row) is None {
    value.source = None
    return Err(CanonicalRow)
  }
  Ok(Some((index, batch, row)))
}

///|
/// Reify the already admitted Result view for a Captured Run without routing
/// cells through an environment adapter. The finished receipt keeps the exact
/// completed output alive while this second, bounded canonical encoding is
/// produced. Its logical identity is checked again by the publication owner.
pub fn completed_relation_export_snapshot(
  value : CompletedOutputExport,
  receipt : CompletedRelationExportReceipt,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(String, Array[String]), CompletedExportIssue] {
  guard receipt.rows.source is Some(source) else { return Err(Closed) }
  // A snapshot must borrow the exact finished export view that issued this
  // receipt. Equal rows or even the same completion cannot substitute it.
  if !physical_equal(value.export_identity, receipt.rows.export_identity) {
    return Err(ForeignMaterial)
  }
  if !completed_output_available(source) {
    return Err(Unavailable)
  }
  if value.source is Some(_) ||
    value.row != IndexedRows::row_count(value.rows) ||
    max_bytes < 0 ||
    max_nodes < 0 ||
    max_depth < 0 {
    return Err(NotFinished)
  }
  let writer = @encode.writer(max_bytes, max_nodes, max_depth) catch {
    issue => return Err(Wire(Encoding(issue)))
  }
  try {
    @encode.begin_array(writer)
    for row = 0; row < IndexedRows::row_count(value.rows); row = row + 1 {
      @encode.begin_object(writer)
      for (name, column) in value.order.columns {
        if !IndexedRows::cell_present(value.rows, row, column) {
          continue
        }
        let cell = IndexedRows::read_cell(value.rows, row, column)
        @encode.key(writer, name)
        emit_runtime_value(cell, writer)
      }
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    let wire = @encode.finish(writer)
    Ok((wire, completed_export_field_names(value.rows)))
  } catch {
    issue => Err(Wire(Encoding(issue)))
  }
}

///|
pub fn finish_completed_output_export(
  value : CompletedOutputExport,
) -> Result[(CompletedOutputExportReceipt, String), CompletedExportIssue] {
  if value.reading {
    return Err(Closed)
  }
  value.reading = true
  let result = finish_completed_export_stream(value)
  value.reading = false
  result.map(finished => (finished.0, finished.1))
}

///|
pub fn finish_completed_relation_export(
  value : CompletedOutputExport,
  before_finish~ : ((ExecutionCapacity) -> Bool)? = None,
) -> Result[(CompletedRelationExportReceipt, String), CompletedExportIssue] {
  if value.reading {
    return Err(Closed)
  }
  value.reading = true
  let result = finish_completed_export_stream(value, before_finish~)
  value.reading = false
  result.bind(finished => {
    guard finished.2 is Some(logical) else { return Err(Closed) }
    guard value.schema is Some(schema) else { return Err(Closed) }
    Ok(
      (
        {
          rows: finished.0,
          logical,
          schema,
          // Names belong to this immutable export view and are never exposed
          // directly; public readers still return independent snapshots.
          fields: value.rows.names,
          measurement: take_completed_export_measurement(value),
        },
        finished.1,
      ),
    )
  })
}

///|
fn take_completed_export_measurement(
  value : CompletedOutputExport,
) -> CompletedRelationExportMeasurement {
  let measurement : CompletedRelationExportMeasurement = {
    row_count: value.row,
    admission_nodes: value.budget.nodes,
    admission_text_bytes: value.budget.text,
    admission_work: value.budget.work,
    column_rows: value.column_rows,
    column_bytes: value.column_bytes,
    column_nodes: value.column_nodes,
    column_max_value_bytes: value.column_max_value_bytes,
    column_null_rows: value.column_null_rows,
    column_admitted_depths: value.column_admitted_depths,
  }
  value.column_rows = []
  value.column_bytes = []
  value.column_nodes = []
  value.column_max_value_bytes = []
  value.column_null_rows = []
  value.column_admitted_depths = []
  measurement
}

///|
/// Return the checked Result field order retained by the same immutable
/// export receipt that established the logical and physical identities.
pub fn completed_relation_export_field_names(
  value : CompletedRelationExportReceipt,
) -> Array[String] {
  value.fields.copy()
}

///|
/// Borrow the field names from the immutable receipt without copying them.
pub fn completed_relation_export_field_names_view(
  value : CompletedRelationExportReceipt,
) -> ArrayView[String] {
  value.fields[:]
}

///|
/// Observe the finished original logical writer, not a new traversal or a
/// policy ceiling. The receipt and stream must be the same completed export.
/// The existing writer retains peak open-container depth even after finish.
pub fn completed_relation_export_snapshot_extent(
  stream : CompletedOutputExport,
  receipt : CompletedRelationExportReceipt,
) -> Result[(Int32, Int32, Int32, Int32), CompletedExportIssue] {
  if !physical_equal(stream.export_identity, receipt.rows.export_identity) {
    return Err(ForeignMaterial)
  }
  guard completed_relation_export_receipt_live(receipt) &&
    stream.source is None &&
    stream.row == IndexedRows::row_count(stream.rows) &&
    stream.logical_writer is Some(writer) else {
    return Err(NotFinished)
  }
  let (bytes, nodes, depth) = @encode.observed_writer_usage(writer)
  let (original_bytes, original_nodes, rows) = logical_relation_usage(
    receipt.logical,
  )
  if bytes != original_bytes || nodes != original_nodes {
    return Err(ForeignMaterial)
  }
  Ok((bytes, nodes, rows, depth))
}

///|
// Price the row keys of this canonical export from the completed writer and
// its original per-column census. A structured cell can emit additional
// keys; its measured value extent conservatively covers those nested keys.
pub fn completed_relation_export_snapshot_key_extent(
  stream : CompletedOutputExport,
  receipt : CompletedRelationExportReceipt,
) -> Result[(Int32, Int32), CompletedExportIssue] {
  let bytes = match completed_relation_export_snapshot_extent(stream, receipt) {
    Ok((bytes, _, _, _)) => bytes
    Err(issue) => return Err(issue)
  }
  let measurement = receipt.measurement
  // The logical Relation body wraps the rows in {"sort":"relation","value": ...}.
  let mut key_bytes = 9L
  let mut largest_key = 5
  for index, (name, _) in stream.order.columns {
    let rows = measurement.column_rows[index]
    if rows == 0 {
      continue
    }
    guard @scalar.admit_utf8_length(name, bytes) is Ok(name_bytes) else {
      return Err(ForeignMaterial)
    }
    key_bytes += rows.to_int64() * name_bytes.to_int64()
    largest_key = Int32::max(largest_key, name_bytes)
    if measurement.column_nodes[index] > rows {
      key_bytes += measurement.column_bytes[index].to_int64()
      largest_key = Int32::max(
        largest_key,
        measurement.column_max_value_bytes[index],
      )
    }
  }
  Ok(
    (
      Int64::min(key_bytes, bytes.to_int64()).to_int(),
      Int32::min(largest_key, bytes),
    ),
  )
}

///|
/// An export receipt attests only to its exact immutable completed source.
/// Equal content or an independently reconstructed completion is insufficient.
/// Upstream liveness is not rechecked after completion.
pub fn completed_relation_export_matches_output(
  value : CompletedRelationExportReceipt,
  output : CompletedOutput,
) -> Bool {
  guard value.rows.source is Some(source) &&
    completed_output_occurrence_identity_matches(output, source) else {
    return false
  }
  // The expected original and the receipt's converted view have separate
  // availability. Observe each once, then fence the exact mutable receipt alias.
  let available = completed_output_available(output) &&
    completed_output_available(source)
  available &&
  value.rows.source is Some(actual) &&
  physical_equal(actual, source)
}

///|
/// Project immutable completion/target identity only, before selecting a
/// current-aware direct or derived consumer. This observes no availability,
/// Source, Host or current callback and cannot authorize use of the receipt.
pub fn completed_relation_export_has_output_identity(
  value : CompletedRelationExportReceipt,
  output : CompletedOutput,
) -> Bool {
  match value.rows.source {
    Some(source) => completed_output_occurrence_identity_matches(output, source)
    None => false
  }
}

///|
/// Return an independent snapshot of the exact successful export
/// measurement. Mutating the returned arrays cannot alter the receipt.
pub fn completed_relation_export_measurement(
  value : CompletedRelationExportReceipt,
) -> CompletedRelationExportMeasurement {
  let measurement = value.measurement
  {
    ..measurement,
    column_rows: measurement.column_rows.copy(),
    column_bytes: measurement.column_bytes.copy(),
    column_nodes: measurement.column_nodes.copy(),
    column_max_value_bytes: measurement.column_max_value_bytes.copy(),
    column_null_rows: measurement.column_null_rows.copy(),
    column_admitted_depths: measurement.column_admitted_depths.copy(),
  }
}

///|
pub fn completed_relation_export_fixed_measurement(
  value : CompletedRelationExportReceipt,
) -> CompletedRelationExportFixedMeasurement {
  let measurement = value.measurement
  {
    row_count: measurement.row_count,
    admission_nodes: measurement.admission_nodes,
    admission_text_bytes: measurement.admission_text_bytes,
    admission_work: measurement.admission_work,
    column_rows: FixedArray::from_array(measurement.column_rows[:]),
    column_bytes: FixedArray::from_array(measurement.column_bytes[:]),
    column_nodes: FixedArray::from_array(measurement.column_nodes[:]),
    column_max_value_bytes: FixedArray::from_array(
      measurement.column_max_value_bytes[:],
    ),
    column_null_rows: FixedArray::from_array(measurement.column_null_rows[:]),
    column_admitted_depths: FixedArray::from_array(
      measurement.column_admitted_depths[:],
    ),
  }
}

///|
fn finish_completed_export_stream(
  value : CompletedOutputExport,
  before_finish~ : ((ExecutionCapacity) -> Bool)? = None,
) -> Result[
  (CompletedOutputExportReceipt, String, LogicalRelationIdentity?),
  CompletedExportIssue,
] {
  guard value.source is Some(source) else { return Err(Closed) }
  if !completed_output_available(source) {
    value.source = None
    return Err(Unavailable)
  }
  if value.source is None {
    return Err(Closed)
  }
  if value.row != IndexedRows::row_count(value.rows) {
    return Err(NotFinished)
  }
  if before_finish is Some(reserve) {
    guard completed_relation_export_finish_workspace(value) is Some(capacity) else {
      return Err(Admission(CaptureLimit))
    }
    let funded = reserve(capacity)
    if value.source is None ||
      !completed_output_available(source) ||
      value.source.map(original => physical_equal(original, source)) !=
      Some(true) {
      return Err(Unavailable)
    }
    if !funded {
      return Err(Admission(CaptureLimit))
    }
  }
  value.source = None
  let owner = @lower.sequence_owner(source.completion.sequence)
  try {
    @encode.end_array(value.writer)
    let tail = drain_completed_export_output(value)
    let (hash, bytes, nodes, depth) = @encode.finish_hash_metrics(value.writer)
    let logical = value.logical_writer.map(writer => {
      @encode.end_array(writer)
      @encode.end_object(writer)
      let (logical_hash, logical_bytes, logical_nodes, _) = @encode.finish_hash_metrics(
        writer,
      )
      {
        cid: "sha256:" + logical_hash,
        bytes: logical_bytes,
        nodes: logical_nodes,
        rows: value.row,
      }
    })
    let content : AdmittedOutputStreamReceipt = {
      owner,
      target: source.target,
      schema: value.rows.schema,
      rows: value.row,
      cid: "sha256:" + hash,
      bytes,
      nodes,
      depth,
      usage: {
        nodes: value.budget.nodes,
        text_bytes: value.budget.text,
        work: value.budget.work,
      },
      measurement_identity: None,
      value_measurement: None,
    }
    let references = value.references
    if references is Some(references) {
      references.complete = true
    }
    value.references = None
    Ok(
      (
        {
          export_identity: value.export_identity,
          source: Some(source),
          content,
          binding: false,
          references,
        },
        tail,
        logical,
      ),
    )
  } catch {
    issue => Err(Wire(Encoding(issue)))
  }
}

///|
// Fund the last delimiter, two original hash sinks and their final hash
// scratch, plus the new receipt records and CIDs. The original schema,
// field names and six populated summary arrays transfer without a copy.
// Their still-live backing is supplied by the caller's open view quote.
fn completed_relation_export_finish_workspace(
  value : CompletedOutputExport,
) -> ExecutionCapacity? {
  let pending = @encode.observed_writer_usage(value.writer).0 -
    value.drained_bytes
  guard pending >= 0 &&
    pending < 2147483647 &&
    completed_export_row_writer_capacity(value, pending + 1) is Some(writers) &&
    @shape.reference_array_retained_extent(6L, 0L) is Some(empty) else {
    return None
  }
  // Logical identity and two CIDs, row/content receipt and usage,
  // result/tuple/Option carriers, measurement/Relation receipt, and the
  // six empty arrays installed after their populated backing moves.
  preparation_representation_cost({
    record_headers: 17L + empty.record_headers,
    reference_slots: 41L + empty.reference_slots,
    scalar_words: 26L + empty.scalar_words,
    owned_utf16_units: 2L * 71L,
    owned_wire_bytes: 0L,
  }).bind(bytes => {
    execution_capacity(0L, bytes).bind(receipt => {
      add_execution_capacity(writers, receipt)
    })
  })
}

///|
pub fn completed_export_content(
  receipt : CompletedOutputExportReceipt,
) -> AdmittedOutputStreamReceipt {
  receipt.content
}

///|
pub fn completed_relation_export_content(
  receipt : CompletedRelationExportReceipt,
) -> AdmittedOutputStreamReceipt {
  receipt.rows.content
}

///|
pub fn completed_relation_export_identity(
  receipt : CompletedRelationExportReceipt,
) -> LogicalRelationIdentity {
  receipt.logical
}

///|
/// The same nominal export identity records whether the writer traversed the
/// whole original Relation directly. A checked Result view is distinct even
/// when it retains all rows and fields and happens to hash to the same value.
pub fn completed_relation_export_is_unprojected(
  receipt : CompletedRelationExportReceipt,
) -> Bool {
  receipt.rows.export_identity.val
}

///|
pub fn completed_relation_export_schema_identity(
  receipt : CompletedRelationExportReceipt,
) -> RelationSchemaIdentity {
  receipt.schema
}

///|
pub fn cancel_completed_export_receipt(
  receipt : CompletedOutputExportReceipt,
) -> Unit {
  receipt.source = None
  if receipt.references is Some(references) {
    references.revoked = true
  }
}

///|
/// Discard the already-revoked reference view when the caller retains only
/// the receipt's immutable metadata. Transferred reference custody remains
/// with the owner that already took it from the receipt.
pub fn cancel_completed_relation_export_receipt(
  receipt : CompletedRelationExportReceipt,
  discard_reference_inventory~ : Bool = false,
) -> Unit {
  cancel_completed_export_receipt(receipt.rows)
  if discard_reference_inventory {
    receipt.rows.references = None
  }
}

///|
/// Preserve the same completion identity and logical liveness, replacing only
/// its physical representation. Installed Store wiring must verify its batches
/// before supplying material; a matching CID cannot replace the exact receipt.
pub fn bind_completed_output_export(
  receipt : CompletedOutputExportReceipt,
  material : RetainedOutputMaterial,
) -> Result[CompletedOutput, CompletedExportIssue] {
  if receipt.binding {
    return Err(Closed)
  }
  receipt.binding = true
  let result = bind_completed_export_material(receipt, material)
  receipt.binding = false
  result
}

///|
/// Bind the same exact row receipt carried by a logical Relation export.
/// This preserves the original completion and all receiving-grant checks;
/// a logical identity alone never authorizes retained representation.
pub fn bind_completed_relation_export(
  receipt : CompletedRelationExportReceipt,
  material : RetainedOutputMaterial,
) -> Result[CompletedOutput, CompletedExportIssue] {
  bind_completed_output_export(receipt.rows, material)
}

///|
fn bind_completed_export_material(
  receipt : CompletedOutputExportReceipt,
  material : RetainedOutputMaterial,
) -> Result[CompletedOutput, CompletedExportIssue] {
  guard receipt.source is Some(source) else { return Err(Closed) }
  if !completed_output_available(source) {
    receipt.source = None
    return Err(Unavailable)
  }
  if receipt.source is None {
    return Err(Closed)
  }
  if !retained_output_matches_receipt(material, receipt.content) {
    return Err(ForeignMaterial)
  }
  // The installed liveness callback cannot revoke the source during admission.
  if !completed_output_available(source) {
    receipt.source = None
    return Err(Unavailable)
  }
  if receipt.source is None {
    return Err(Closed)
  }
  receipt.source = None
  material.references = receipt.references
  receipt.references = None
  let completion : CompletedSequence = {
    ..source.completion,
    store: RetainedStore(
      source.completion.store.input_count(),
      source.target,
      material,
    ),
    _producer_inputs: [],
  }
  Ok({
    completion,
    target: source.target,
    table: None,
    representation: Some(material),
    reference_free: source.reference_free,
  })
}

///|
/// Borrow this export's same full physical completion, before or after view
/// preparation. A Result projection does not replace the original input body.
pub fn completed_result_export_preparation_source(
  value : CompletedResultRelationExportPreparation,
) -> CompletedOutput? {
  if value.closed || !completed_output_available(value.rows.source) {
    None
  } else {
    Some(value.rows.source)
  }
}

///|
/// Borrow only the exact completed source retained by this successful export.
/// This neither admits another output nor restores a released receipt alias.
pub fn completed_relation_export_original_source(
  value : CompletedRelationExportReceipt,
) -> CompletedOutput? {
  guard value.rows.source is Some(source) else { return None }
  let available = completed_output_available(source)
  if available &&
    value.rows.source is Some(actual) &&
    physical_equal(actual, source) {
    Some(source)
  } else {
    None
  }
}

///|
/// SAME traversal's scalar geometry. Unlike the public measurement copy this
/// borrows no mutable arrays and allocates no per-column projection to quote.
pub fn completed_relation_export_scalar_geometry(
  value : CompletedRelationExportReceipt,
) -> (Int32, Int32, Int32, Int32, Int32) {
  let (_, bytes, nodes, _) = output_stream_identity(value.rows.content)
  (
    value.measurement.row_count,
    bytes,
    nodes,
    value.rows.content.depth,
    value.fields.length(),
  )
}
