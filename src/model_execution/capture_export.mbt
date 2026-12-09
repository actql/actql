///|
/// Installed serialization bounds, not changes to the model language. Each
/// response is already checked; nested traversal remains a bounded child.
pub(all) struct ModelCaptureExportLimits {
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_chunk_bytes : Int32
  max_work : Int32
}

///|
priv enum CaptureExportPhase {
  Begin
  SelectCapture
  Evidence
  Response(@admitted.WireEmitCursor)
  EndCapture
  EndPass
  Done
}

///|
struct CaptureExportState {
  owner : ModelExecution
  capture : VerifiedModelCapture?
  settlement : ModelCallSettlement?
  first : Int32
  end : Int32
  limits : ModelCaptureExportLimits
  mut writer : @encode.Writer
  mut phase : CaptureExportPhase
  mut index : Int32
  mut pass : Int32
  mut identity : String?
  mut chunk : String
  mut work : Int32
  mut current_observations : Bool
  mut wire_usage : (Int32, Int32, Int32)?
}

///|
/// The exact schema body is emitted twice: first to its identity sink, then
/// with bundle_cid to a bounded provisional chunk sink. No whole response
/// array or bundle-sized JSON string is synthesized by the model owner.
pub struct ModelCaptureExport {
  state : CaptureExportState
  session : @bounded.Session[CaptureExportState, String, ModelExecutionIssue]
  control : @bounded.Control
  mut token : @bounded.Token
  mut accepted : Bool
  mut reclaimed : Bool
}

///|
pub fn start_model_capture_export(
  capture : VerifiedModelCapture,
  limits : ModelCaptureExportLimits,
) -> Result[ModelCaptureExport, ModelExecutionIssue] {
  guard retain_verified_model_capture(capture) is Some(retained) else {
    return Err(OutputIdentity)
  }
  let result = start_capture_export(
    capture.owner,
    Some(retained),
    None,
    0,
    capture.owner.state.captures.length(),
    limits,
  )
  if result is Err(_) {
    release_verified_model_capture(retained) |> ignore
  }
  result
}

///|
/// Use the same bounded canonical exporter for one private settled response.
/// A partial bundle has no ObservationSet or Named Result completion authority.
pub fn start_model_call_settlement_export(
  value : ModelCallSettlement,
  limits : ModelCaptureExportLimits,
) -> Result[ModelCaptureExport, ModelExecutionIssue] {
  if check_model_original_resources_mutable(value.owner.state) is Err(issue) {
    return Err(issue)
  }
  guard model_call_settlement_slot(value) is Some(slot) &&
    model_outcome_at(value.owner.state, slot) is Some(outcome) &&
    value.owner.state.output_uses < 2147483647 else {
    return Err(OutputIdentity)
  }
  let (first, end) = match outcome {
    Success(index) => (index, index + 1)
    NoResponseFailure(_) => (0, 0)
    UnresolvedUnknown => return Err(OutputIdentity)
  }
  value.owner.state.output_uses += 1
  let result = start_capture_export(
    value.owner,
    None,
    Some(value),
    first,
    end,
    limits,
  )
  if result is Err(_) {
    value.owner.state.output_uses -= 1
  }
  result
}

///|
fn start_capture_export(
  owner : ModelExecution,
  capture : VerifiedModelCapture?,
  settlement : ModelCallSettlement?,
  first : Int32,
  end : Int32,
  limits : ModelCaptureExportLimits,
) -> Result[ModelCaptureExport, ModelExecutionIssue] {
  if limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_chunk_bytes < 1 ||
    limits.max_work < 1 {
    return Err(InvalidLimits)
  }
  let writer = @encode.hashing_writer(
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  ) catch {
    _ => return Err(InvalidLimits)
  }
  let state : CaptureExportState = {
    owner,
    capture,
    settlement,
    first,
    end,
    limits,
    writer,
    phase: Begin,
    index: first,
    pass: 0,
    identity: None,
    chunk: "",
    work: 0,
    current_observations: false,
    wire_usage: None,
  }
  let control = @bounded.control()
  let (session, token) = @bounded.start(
    control,
    state,
    advance_capture_export,
    _ => true,
    _ => true,
  )
  Ok({ state, session, control, token, accepted: false, reclaimed: false, })
}

///|
fn emit_capture_export_step(
  state : CaptureExportState,
) -> Unit raise @encode.EncodeFailure {
  let writer = state.writer
  let owner = state.owner.state
  match state.phase {
    Begin => {
      @encode.begin_object(writer)
      @encode.key(writer, "barrier_receipts")
      @encode.begin_array(writer)
      @encode.end_array(writer)
      if state.pass == 1 {
        @encode.key(writer, "bundle_cid")
        @encode.string_value(writer, state.identity.unwrap())
      }
      @encode.key(writer, "captures")
      @encode.begin_array(writer)
      state.phase = SelectCapture
    }
    SelectCapture =>
      if state.index == state.end {
        state.phase = EndPass
      } else {
        @encode.begin_object(writer)
        @encode.key(writer, "evidence")
        state.phase = Evidence
      }
    Evidence => {
      // Invocation evidence is a flat admitted 16-KiB/1,024-node document.
      // This cap does not permit an entire response subtree in one step.
      let evidence = owner.invocation_evidence[state.index]
      match @publication.model_invocation_evidence_version(evidence) {
        Some("actql-model-invocation-evidence/0.1") => ()
        Some("actql-model-invocation-evidence/0.2") =>
          state.current_observations = true
        _ => raise @encode.InvalidStructure
      }
      let document = @publication.run_evidence_value_document(
        evidence, 16384, 1024, 16,
      )
      @encode.emit_document(writer, document)
      let slot = owner.captures[state.index]
      @encode.key(writer, "model_call_slot_cid")
      @encode.string_value(writer, slot.slot_cid)
      @encode.key(writer, "semantic_request_cid")
      @encode.string_value(writer, slot.fixed_request_cid)
      @encode.key(writer, "structured_response")
      state.phase = Response(
        @admitted.start_wire_emit(owner.responses[state.index], writer),
      )
    }
    Response(cursor) =>
      if @admitted.advance_wire_emit(cursor) {
        state.phase = EndCapture
      }
    EndCapture => {
      @encode.end_object(writer)
      state.index += 1
      state.phase = SelectCapture
    }
    EndPass => {
      @encode.end_array(writer)
      @encode.key(writer, "version")
      @encode.string_value(
        writer,
        if state.current_observations {
          "actql-model-capture-bundle/0.2"
        } else {
          "actql-model-capture-bundle/0.1"
        },
      )
      @encode.end_object(writer)
      if state.pass == 0 {
        state.identity = Some("sha256:" + @encode.finish_hash(writer))
        state.writer = @encode.buffered_hashing_writer(
          state.limits.max_bytes,
          state.limits.max_nodes,
          state.limits.max_depth,
          state.limits.max_chunk_bytes,
        )
        state.pass = 1
        state.index = state.first
        state.phase = Begin
      } else {
        state.phase = Done
      }
    }
    Done => ()
  }
}

///|
fn advance_capture_export(
  state : CaptureExportState,
  quantum : Int32,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[String, ModelExecutionIssue] {
  state.chunk = ""
  if @bounded.stop_requested(reader) is Some(reason) {
    return @bounded.Stopped(reason, 0, 0)
  }
  if quantum < 1 {
    return @bounded.Failed(InvalidLimits, 0, 0)
  }
  if state.work >= state.limits.max_work {
    return @bounded.Failed(WorkLimit, 0, 0)
  }
  if state.owner.state.reclaimed ||
    (state.capture is Some(capture) && capture.released) ||
    (
      state.settlement is Some(settlement) &&
      model_call_settlement_slot(settlement) is None
    ) {
    return @bounded.Failed(OutputIdentity, 0, 0)
  }
  state.work += 1
  let pass = state.pass
  emit_capture_export_step(state) catch {
    _ => return @bounded.Failed(OutputValue, 1, 1)
  }
  if pass == 1 {
    state.chunk = @encode.drain_hash_output(state.writer) catch {
      _ => return @bounded.Failed(OutputValue, 1, 1)
    }
  }
  if state.phase is Done {
    // The transported document includes its self field; its hash is not the
    // semantic bundle CID, which was established by the first pass.
    let (_, bytes, nodes, depth) = @encode.finish_hash_metrics(state.writer) catch {
      _ => return @bounded.Failed(OutputValue, 1, 1)
    }
    state.wire_usage = Some((bytes, nodes, depth))
    @bounded.Complete(state.identity.unwrap(), 1, 1)
  } else {
    @bounded.Continue(1, 1)
  }
}

///|
/// Chunks are provisional. Only a terminal accepted CID can bind Store
/// custody, and Store durability must still be acknowledged separately.
pub fn advance_model_capture_export(
  active : ModelCaptureExport,
  quantum : Int32,
) -> Result[(Bool, String, Int64), ModelExecutionIssue] {
  if check_model_original_resources_mutable(active.state.owner.state)
    is Err(issue) {
    return Err(issue)
  }
  match @bounded.advance(active.session, active.token, quantum) {
    Err(issue) => Err(Session(issue))
    Ok(@bounded.ContinueWith(token, work~, ..)) => {
      active.token = token
      Ok((false, active.state.chunk, work))
    }
    Ok(@bounded.Completed(_, work~, ..)) => {
      active.accepted = true
      Ok((true, active.state.chunk, work))
    }
    Ok(@bounded.FailedWith(issue, ..)) => Err(issue)
    Ok(@bounded.StoppedWith(_, ..)) => Err(Cancelled)
  }
}

///|
pub fn model_capture_export_identity(active : ModelCaptureExport) -> String? {
  if active.accepted && !active.reclaimed {
    active.state.identity
  } else {
    None
  }
}

///|
/// Cached usage of the SAME completed second-pass transport. No response is
/// traversed, re-encoded or admitted to quote the following bounded copy.
pub fn model_capture_export_wire_usage(
  active : ModelCaptureExport,
) -> (Int32, Int32, Int32)? {
  if active.accepted && !active.reclaimed {
    active.state.wire_usage
  } else {
    None
  }
}

///|
/// Admit the wire of this completed export while its settlement is still
/// held. The existing caller funds the parse and retains the admitted bytes
/// until the same settlement Write and its confirmation have returned.
pub fn admit_model_call_settlement_bundle(
  exporter : ModelCaptureExport,
  settlement : ModelCallSettlement,
  wire : String,
  fund : (Int64) -> Bool,
) -> Result[(@publication.RunEvidenceValue, Int64), ModelCallEntryJournalIssue] {
  guard exporter.state.settlement is Some(original) &&
    physical_equal(original.owner, settlement.owner) &&
    physical_equal(original.progress, settlement.progress) &&
    original.slot == settlement.slot &&
    model_call_settlement_slot(settlement) is Some(_) &&
    model_capture_export_identity(exporter) is Some(cid) &&
    model_capture_export_wire_usage(exporter) is Some((bytes, nodes, depth)) else {
    return Err(ForeignOriginal)
  }
  let input = 2L * bytes.to_int64()
  guard quote_model_journal_evidence(bytes, nodes, depth)
    is Some((retained, working)) &&
    fund(working + input) else {
    return Err(Limit)
  }
  guard @publication.admit_run_evidence_value(
      "model_capture_bundle", wire, bytes, nodes, depth,
    )
    is Ok(bundle) &&
    @publication.run_evidence_value_identity(bundle) == cid &&
    @publication.run_evidence_value_json(bundle) == wire else {
    return Err(ForeignOriginal)
  }
  Ok((bundle, retained + input))
}

///|
/// A physical progress observation, not evidence or a completion token.
pub fn model_capture_export_response_pending(
  active : ModelCaptureExport,
) -> Bool {
  !active.reclaimed &&
  !@bounded.session_stopped(active.session) &&
  active.state.pass == 0 &&
  active.state.phase is Response(_)
}

///|
pub fn cancel_model_capture_export(active : ModelCaptureExport) -> Bool {
  if check_model_original_resources_mutable(active.state.owner.state) is Err(_) {
    return false
  }
  if active.accepted ||
    active.reclaimed ||
    @bounded.session_stopped(active.session) {
    return false
  }
  @bounded.request_cancel(active.control)
}

///|
pub fn cleanup_model_capture_export(
  active : ModelCaptureExport,
) -> Result[Bool, ModelExecutionIssue] {
  if active.reclaimed {
    return Ok(true)
  }
  if check_model_original_resources_mutable(active.state.owner.state)
    is Err(issue) {
    return Err(issue)
  }
  if !@bounded.session_stopped(active.session) {
    return Ok(false)
  }
  match @bounded.cleanup(active.session) {
    Err(issue) => Err(Session(issue))
    Ok(false) => Ok(false)
    Ok(true) => {
      if active.state.phase is Response(cursor) {
        @admitted.cancel_wire_emit(cursor)
      }
      @encode.cancel_writer(active.state.writer)
      active.state.phase = Done
      active.state.chunk = ""
      match active.state.capture {
        Some(capture) => release_verified_model_capture(capture) |> ignore
        None => active.state.owner.state.output_uses -= 1
      }
      active.reclaimed = true
      Ok(true)
    }
  }
}
