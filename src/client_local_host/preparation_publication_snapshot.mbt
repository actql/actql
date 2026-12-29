///|
/// One tracked snapshot continuation. It owns no second grant and never exposes
/// its raw issuer. Completed/cancelled escaped handles lose their heavy issuer.
struct ClientProgramSnapshot {
  publication : ClientProgramPublication
  mut issuer : @publication_host.PublicationOutputSnapshotPreparation?
}

///|
fn program_snapshot_slot_matches(value : ClientProgramSnapshot) -> Bool {
  match value.publication.snapshot {
    Some(original) => physical_equal(original, value)
    None => false
  }
}

///|
fn program_snapshot_current(value : ClientProgramSnapshot) -> Bool {
  program_snapshot_slot_matches(value) && value.issuer is Some(_)
}

///|
/// The original finished writer supplies bytes, nodes, rows and depth.
/// When the plan could not prepay the snapshot, price that observed shape
/// before starting the constructor against the same body reservation.
/// Dimensions come from the exact live Result occurrence.
fn reserve_program_snapshot_original(
  value : ClientProgramPublication,
  output : @publication_host.PublicationOutputExport,
  replay_window~ : (Int32, Int32)? = None,
) -> Result[(Int32, Int32, Int32, Int32), ClientClosedValuesPreparationIssue] {
  guard publication_original_body(value) is Some(_) &&
    value.run is Some(run) &&
    value.row_bound is Some(row_bound) else {
    return Err(ForeignOriginal)
  }
  if value.snapshot_starting ||
    value.snapshot is Some(_) ||
    value.capture_started {
    return Err(WrongPhase)
  }
  let graph = @strategy.captured_dag_graph(run)
  guard @strategy.graph_result_occurrence(graph, value.next_snapshot_index)
    is Some(occurrence) else {
    return Err(WrongPhase)
  }
  let (bytes, nodes, rows, depth) = match
    output.snapshot_original_extent(run, occurrence) {
    Ok(extent) => extent
    Err(issue) => return Err(PublicationSnapshot(issue))
  }
  if rows < 0 || rows > row_bound || bytes < 1 || nodes < 1 {
    return Err(Policy)
  }
  if value.sealed_replay != (replay_window is Some(_)) {
    return Err(WrongPhase)
  }
  // Consume the occurrence before imported currentness can reenter. Failure
  // never reopens this occurrence or authorizes a second retained row copy.
  value.snapshot_starting = true
  value.next_snapshot_index += 1
  let mut replay_workspace = 0L
  let reservation = if value.snapshot_prequoted {
    refresh_publication_original(value).map(_ => ())
  } else {
    let schema = @results.port_schema(
      @execution.managed_result_occurrence_port(occurrence),
    )
    match replay_window {
      Some((row_bytes, chunk_bytes)) => {
        // The sealed store replays the original writer one row at a time.
        // This path only retains its descriptor and bounded replay window;
        // the full document decoder and admission tree are never built.
        guard sealed_snapshot_descriptor_layout(
            @schema.field_count(schema).to_int64(),
          ).bind(snapshot_retained_capacity)
          is Some(retained) &&
          sealed_snapshot_replay_workspace(
            schema, bytes, nodes, rows, depth, row_bytes, chunk_bytes,
          )
          is Some(workspace) else {
          value.snapshot_starting = false
          return Err(Policy)
        }
        replay_workspace = workspace
        reserve_publication_constructor(value, retained, workspace)
      }
      _ => {
        let capacity = completed_snapshot_capacity_estimate(
          schema,
          bytes,
          nodes,
          rows,
          depth,
          sealed_replay=value.sealed_replay,
        )
        let replay_capacity = match replay_window {
          None => Some(0L)
          Some((row_bytes, chunk_bytes)) =>
            sealed_snapshot_replay_workspace(
              schema, bytes, nodes, rows, depth, row_bytes, chunk_bytes,
            )
        }
        match (capacity, replay_capacity) {
          (Some(capacity), Some(workspace)) => {
            let (retained, temporary) = capacity.for_reservation()
            replay_workspace = workspace
            reserve_publication_constructor(
              value,
              retained,
              Int64::max(temporary, workspace),
            )
          }
          _ => Err(Policy)
        }
      }
    }
  }
  match reservation {
    Err(issue) => {
      value.snapshot_starting = false
      return Err(issue)
    }
    Ok(_) => ()
  }
  if publication_original_body(value) is None || value.run is None {
    value.snapshot_starting = false
    return Err(ForeignOriginal)
  }
  value.replay_workspace = Int64::max(value.replay_workspace, replay_workspace)
  if replay_window is Some((row_bytes, _)) {
    // Only one row is emitted at a time. Each open key owns a value node,
    // so the original logical export also bounds keys in nested row objects.
    value.replay_live_key_bound = Int32::max(
      value.replay_live_key_bound,
      Int32::min(row_bytes, nodes),
    )
  }
  Ok((bytes, nodes, rows, depth))
}

///|
pub let sealed_capture_replay_chunk_bytes : Int32 = 65536

///|
/// Every value is bounded by its observed maximum in the exact checked
/// export. Six ASCII bytes per UTF-16 unit bound JSON field-name escapes.
pub fn sealed_capture_row_bound(
  output : @publication_host.PublicationOutputExport,
  fields : Array[String],
  bytes : Int64,
) -> Int32? {
  guard output.fixed_measurement() is Ok(measured) &&
    measured.column_max_value_bytes.length() == fields.length() else {
    return None
  }
  let mut bound = 2L
  for index, field in fields {
    bound += 4L +
      field.length().to_int64() * 6L +
      measured.column_max_value_bytes[index].to_int64()
    if bound >= bytes {
      return Some(bytes.to_int())
    }
  }
  Some(bound.to_int())
}

///|
pub fn register_program_replayed_snapshot(
  value : ClientProgramPublication,
  output : @publication_host.PublicationOutputExport,
  artifact : @publication.PublicationContract,
  row_bytes : Int32,
  stream_wire~ : Bool,
) -> Result[
  @publication.CapturedResultSnapshot,
  ClientClosedValuesPreparationIssue,
] {
  let replay_window = if stream_wire {
    Some((row_bytes, sealed_capture_replay_chunk_bytes))
  } else {
    None
  }
  let (_, nodes, rows, depth) = match
    reserve_program_snapshot_original(value, output, replay_window~) {
    Ok(extent) => extent
    Err(issue) => return Err(issue)
  }
  value.snapshot_starting = false
  // The reservation includes the logical Relation envelope. The payload
  // reference covers only the canonical row bytes stored by the codec.
  guard output.definition() is Ok(definition) &&
    output.result_fields() is Ok(fields) &&
    output.content_bytes() is Ok(bytes) &&
    output.content_cid() is Ok(physical_cid) &&
    physical_cid.has_prefix("sha256:") else {
    return Err(Policy)
  }
  match
    @publication.prepare_captured_result_replay_snapshot(
      definition,
      artifact,
      fields,
      (bytes, nodes, rows, depth),
      @publication.captured_result_replay(() => (), stream_wire~),
      physical_sha256=Some(physical_cid[7:].to_owned()),
    ) {
    Ok(snapshot) => {
      value.completed_snapshots.push(snapshot)
      Ok(snapshot)
    }
    Err(issue) => Err(PublicationCapture(issue))
  }
}

///|
pub fn begin_program_snapshot(
  value : ClientProgramPublication,
  output : @publication_host.PublicationOutputExport,
) -> Result[ClientProgramSnapshot, ClientClosedValuesPreparationIssue] {
  let (bytes, nodes, _, depth) = match
    reserve_program_snapshot_original(value, output) {
    Ok(extent) => extent
    Err(issue) => return Err(issue)
  }
  let issuer = match output.start_captured_snapshot(bytes, nodes, depth) {
    Ok(issuer) => issuer
    Err(issue) => {
      value.snapshot_starting = false
      return Err(PublicationSnapshot(issue))
    }
  }
  let snapshot : ClientProgramSnapshot = {
    publication: value,
    issuer: Some(issuer),
  }
  value.snapshot = Some(snapshot)
  value.snapshot_starting = false
  Ok(snapshot)
}

///|
pub fn advance_program_snapshot(
  value : ClientProgramSnapshot,
  quantum : Int32,
) -> Result[(Bool, Int32), ClientClosedValuesPreparationIssue] {
  if !program_snapshot_current(value) {
    return Err(ForeignOriginal)
  }
  match refresh_publication_original(value.publication) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard program_snapshot_current(value) && value.issuer is Some(issuer) else {
    return Err(ForeignOriginal)
  }
  match issuer.advance(quantum) {
    Ok(progress) => Ok(progress)
    Err(issue) => Err(PublicationSnapshot(issue))
  }
}

///|
pub fn finish_program_snapshot(
  value : ClientProgramSnapshot,
) -> Result[
  @publication.CapturedResultSnapshot,
  ClientClosedValuesPreparationIssue,
] {
  if !program_snapshot_current(value) {
    return Err(ForeignOriginal)
  }
  match refresh_publication_original(value.publication) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard program_snapshot_current(value) && value.issuer is Some(issuer) else {
    return Err(ForeignOriginal)
  }
  match issuer.finish() {
    Err(issue) => Err(PublicationSnapshot(issue))
    Ok(snapshot) => {
      value.issuer = None
      value.publication.snapshot = None
      value.publication.completed_snapshots.push(snapshot)
      Ok(snapshot)
    }
  }
}

///|
/// Cleanup is permitted after retirement, but only for the exact tracked
/// original. A stale finished handle is inert and cannot cancel its successor.
pub fn cancel_program_snapshot(value : ClientProgramSnapshot) -> Unit {
  if !program_snapshot_slot_matches(value) {
    return
  }
  if value.issuer is Some(issuer) {
    issuer.cancel()
  }
  value.issuer = None
  value.publication.snapshot = None
}

///|
/// Called by the original preparation owner before cutting publication/Run
/// aliases. No currentness refresh is required to discharge cleanup custody.
fn cancel_active_program_snapshot(value : ClientProgramPublication) -> Unit {
  if value.snapshot is Some(snapshot) {
    if snapshot.issuer is Some(issuer) {
      issuer.cancel()
    }
    snapshot.issuer = None
  }
  value.snapshot = None
  value.snapshot_starting = false
}
