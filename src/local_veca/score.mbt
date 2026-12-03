///|
priv struct ScoredRecord {
  source_index : Int32
  score : Double
  identities : Array[@value.CheckedValue]
}

///|
priv enum ScoreSource {
  Stored(@records.ProducerRead, @storage.Storage)
  Viewed(@carrier_runtime.ProducerView)
}

///|
fn score_source_available(source : ScoreSource) -> Bool {
  match source {
    Stored(input, _) => @records.producer_read_available(input)
    Viewed(view) => @carrier_runtime.producer_view_record_count(view) is Some(_)
  }
}

///|
fn score_source_record_count(source : ScoreSource) -> Int32? {
  match source {
    Stored(_, storage) => Some(@storage.record_count(storage))
    Viewed(view) => @carrier_runtime.producer_view_record_count(view)
  }
}

///|
fn score_source_field_count(source : ScoreSource, record : Int32) -> Int32? {
  match source {
    Stored(_, storage) => @storage.record_field_count(storage, record)
    Viewed(view) =>
      match @carrier_runtime.producer_view_record_field_count(view, record) {
        Ok(value) => Some(value)
        Err(_) => None
      }
  }
}

///|
fn score_source_field(
  source : ScoreSource,
  record : Int32,
  field : Int32,
) -> (@schema.FieldName, @value.CheckedValue)? {
  match source {
    Stored(_, storage) => @storage.record_field_at(storage, record, field)
    Viewed(view) =>
      match @carrier_runtime.producer_view_record_field(view, record, field) {
        Ok(value) => Some(value)
        Err(_) => None
      }
  }
}

///|
priv enum ScorePhase {
  ScoreValidateQuery
  ScoreInitializeScratch
  ScoreBeginRecord
  ScoreInitializeIdentities
  ScoreReadField
  ScoreMatchComponent
  ScoreMatchIdentity
  ScoreValidateIdentities
  ScoreFoldComponents
  ScoreFinishFold
  ScorePreparePass
  ScorePrepareMerge
  ScoreMerge
  ScoreCompareTie
  ScoreCopyPass
  ScoreBeginEmit
  ScoreReadEmitFields
  ScoreAppendValue
  ScoreCommitRecord
  ScoreAppendRecord
  ScoreFinish
}

///|
priv struct ScoreState {
  source : ScoreSource
  vectors : @carrier.Vectors
  prepared : @lower.PreparedVector
  mut output : @records.OutputBuilder?
  score_contract : @contract.Contract
  metric : @numeric.Metric
  dimensions : Int32
  identity_count : Int32
  caller_workspace : Int32
  component_name : @schema.FieldName
  mut name_offset : Int32
  mut key_comparison : @value.BoundedKeyComparison?
  mut output_append : @records.RecordAppend?
  mut query : Array[Double]
  mut phase : ScorePhase
  mut record : Int32
  mut field : Int32
  mut identity_probe : Int32
  mut current_field : (@schema.FieldName, @value.CheckedValue)?
  mut source_vector : @value.CheckedValue?
  mut identity_values : Array[@value.CheckedValue?]
  mut collected_identities : Array[@value.CheckedValue]
  mut component : Int32
  mut fold : @numeric.ScoreFold?
  mut finished_score : Double
  mut order : Array[ScoredRecord]
  mut scratch : Array[ScoredRecord?]
  mut width : Int32
  mut run_start : Int32
  mut left_index : Int32
  mut middle : Int32
  mut right_index : Int32
  mut run_end : Int32
  mut merge_index : Int32
  mut tie_index : Int32
  mut copy_index : Int32
  mut emit_index : Int32
  mut emit_field : Int32
  mut emit_fields : Array[(@schema.FieldName, @value.CheckedValue)]
  mut control_work_remaining : Int32
}

///|
/// Private observation only; Session retains execution and cleanup authority.
#warnings("-unused_field")
struct ScoreExecution {
  state : ScoreState
  session : @bounded.Session[ScoreState, @records.Completed, ScoreIssue]
  mut token : @bounded.Token?
  max_noninterruptible_value_nodes : Int32
  max_noninterruptible_value_bytes : Int32
}

///|
pub enum ScorePoll {
  ScoreContinue(progress~ : Int64, work~ : Int64)
  ScoreComplete(@records.Completed, progress~ : Int64, work~ : Int64)
  ScoreFailed(ScoreIssue, progress~ : Int64, work~ : Int64)
  ScoreStopped(@bounded.StopReason, progress~ : Int64, work~ : Int64)
}

///|
#derive(Eq, Debug)
pub(all) enum ScoreIssue {
  InvalidScoreKernel
  InvalidScoreLimits
  ScoreInputUnavailable
  InvalidScoreRecord(Int32)
  InvalidScoreVector(Int32)
  InvalidScoreIdentity(Int32)
  ScoreWorkspaceLimit
  ScoreWorkLimit
  ScoreNumeric(@numeric.Issue)
  ScoreKeyOrder(@value.KeyOrderIssue)
  ScoreOutput(@records.Issue)
  ScoreExecutionIssue(@bounded.Issue)
}

///|
fn checked_add(left : Int32, right : Int32) -> Int32? {
  if left < 0 || right < 0 || right > 2147483647 - left {
    None
  } else {
    Some(left + right)
  }
}

///|
fn checked_multiply(left : Int32, right : Int32) -> Int32? {
  if left < 0 || right < 0 || (left != 0 && right > 2147483647 / left) {
    None
  } else {
    Some(left * right)
  }
}

///|
fn score_workspace(
  records : Int32,
  dimensions : Int32,
  identities : Int32,
  output_fields : Int32,
  append_slots : Int32,
) -> (Int32, Int32)? {
  guard checked_add(identities, 2) is Some(score_slots) &&
    checked_multiply(records, score_slots) is Some(scored) &&
    checked_add(output_fields, 2) is Some(record_slots) &&
    checked_multiply(records, record_slots) is Some(retained) &&
    checked_add(dimensions, scored) is Some(first) &&
    checked_add(first, output_fields) is Some(second) &&
    checked_add(second, identities) is Some(third) &&
    // Name position, append handle, key handle and six borrowed key slots.
    checked_add(third, 9) is Some(caller) &&
    checked_add(caller, append_slots) is Some(appending) &&
    checked_add(appending, retained) is Some(total) else {
    return None
  }
  // Append owns its internal cursor and retained rows; only this caller part
  // must stay reserved while deeper contract or identity comparisons grow.
  Some((total, caller))
}

///|
fn query_component(state : ScoreState, index : Int32) -> Double? {
  @lower.vector_score_query_at(state.prepared, index)
}

///|
fn validate_query_component(state : ScoreState) -> Result[Unit, ScoreIssue] {
  guard query_component(state, state.component) is Some(raw) else {
    return Err(InvalidScoreKernel)
  }
  match @numeric.quantize(raw) {
    Ok(value) => {
      state.query.push(value)
      state.component += 1
      Ok(())
    }
    Err(issue) => Err(ScoreNumeric(issue))
  }
}

///|
fn begin_score_record(state : ScoreState) -> Result[Unit, ScoreIssue] {
  guard score_source_field_count(state.source, state.record) is Some(_) else {
    return Err(InvalidScoreRecord(state.record))
  }
  state.field = 0
  state.identity_probe = 0
  state.current_field = None
  state.source_vector = None
  state.identity_values = []
  state.collected_identities = []
  state.component = 0
  state.fold = None
  state.finished_score = 0.0
  state.phase = ScoreInitializeIdentities
  Ok(())
}

///|
fn load_score_field(state : ScoreState) -> Result[Unit, ScoreIssue] {
  guard score_source_field(state.source, state.record, state.field)
    is Some((name, checked)) else {
    return Err(InvalidScoreRecord(state.record))
  }
  state.current_field = Some((name, checked))
  state.name_offset = 0
  state.identity_probe = 0
  state.phase = ScoreMatchComponent
  match_score_component(state)
}

///|
fn match_score_component(state : ScoreState) -> Result[Unit, ScoreIssue] {
  guard state.current_field is Some((name, checked)) else {
    return Err(InvalidScoreRecord(state.record))
  }
  let (order, offset, _) = @schema.compare_reference_fragment(
    name,
    state.component_name,
    state.name_offset,
    64,
  )
  state.name_offset = offset
  guard order is Some(comparison) else { return Ok(()) }
  if comparison == 0 {
    if state.source_vector is Some(_) {
      return Err(InvalidScoreRecord(state.record))
    }
    state.source_vector = Some(checked)
  }
  state.phase = ScoreMatchIdentity
  Ok(())
}

///|
fn match_score_identity(state : ScoreState) -> Result[Unit, ScoreIssue] {
  guard state.current_field is Some((name, checked)) &&
    @carrier.vector_identity_at(state.vectors, state.identity_probe)
    is Some(identity) else {
    return Err(InvalidScoreRecord(state.record))
  }
  let (order, offset, _) = @schema.compare_reference_fragment(
    name,
    identity.name,
    state.name_offset,
    64,
  )
  state.name_offset = offset
  guard order is Some(comparison) else { return Ok(()) }
  if comparison == 0 {
    if state.identity_values[state.identity_probe] is Some(_) {
      return Err(InvalidScoreIdentity(state.record))
    }
    state.identity_values[state.identity_probe] = Some(checked)
  }
  state.identity_probe += 1
  if state.identity_probe >= state.identity_count {
    state.current_field = None
    state.field += 1
    state.phase = ScoreReadField
  }
  Ok(())
}

///|
fn finish_score_fields(state : ScoreState) -> Result[Unit, ScoreIssue] {
  guard state.source_vector is Some(checked) &&
    checked.value is @value.Vector(values) &&
    @value.element_count(values) == state.dimensions else {
    return Err(InvalidScoreVector(state.record))
  }
  state.collected_identities = []
  state.identity_probe = 0
  state.phase = ScoreValidateIdentities
  Ok(())
}

///|
fn validate_score_identity(state : ScoreState) -> Result[Unit, ScoreIssue] {
  guard state.identity_values[state.identity_probe] is Some(value) else {
    return Err(InvalidScoreIdentity(state.record))
  }
  let result = match advance_score_key(state, value, value) {
    Ok(result) => result
    Err(issue) => return Err(issue)
  }
  guard result is Some(_) else { return Ok(()) }
  state.collected_identities.push(value)
  state.identity_probe += 1
  if state.identity_probe >= state.identity_count {
    state.fold = Some(@numeric.prepare_score(state.metric))
    state.component = 0
    state.phase = ScoreFoldComponents
  }
  Ok(())
}

///|
fn advance_score_key(
  state : ScoreState,
  left : @value.CheckedValue,
  right : @value.CheckedValue,
) -> Result[Int32?, ScoreIssue] {
  let cursor = match state.key_comparison {
    Some(cursor) => cursor
    None => {
      let cursor = match @value.start_bounded_key_comparison(left, right) {
        Ok(cursor) => cursor
        Err(issue) => return Err(ScoreKeyOrder(issue))
      }
      state.key_comparison = Some(cursor)
      cursor
    }
  }
  return match @value.advance_bounded_key_comparison(cursor, 1) {
    Err(issue) => Err(ScoreKeyOrder(issue))
    Ok(@value.KeyComparisonContinue(..)) => Ok(None)
    Ok(@value.KeyComparisonComplete(order~, ..)) => {
      state.key_comparison = None
      Ok(Some(order))
    }
  }
}

///|
fn fold_score_component(state : ScoreState) -> Result[Unit, ScoreIssue] {
  guard state.source_vector is Some(checked) &&
    checked.value is @value.Vector(values) &&
    @value.element_at(values, state.component) is Some(component) &&
    state.query.get(state.component) is Some(query) &&
    state.fold is Some(fold) else {
    return Err(InvalidScoreVector(state.record))
  }
  match @numeric.score_step(fold, component, query) {
    Ok(_) => {
      state.component += 1
      Ok(())
    }
    Err(issue) => Err(ScoreNumeric(issue))
  }
}

///|
fn finish_score_fold(state : ScoreState) -> Result[Unit, ScoreIssue] {
  guard state.fold is Some(fold) else { return Err(InvalidScoreKernel) }
  state.finished_score = match @numeric.finish_score(fold) {
    Ok(value) => value
    Err(issue) => return Err(ScoreNumeric(issue))
  }
  state.fold = None
  state.order.push({
    source_index: state.record,
    score: state.finished_score,
    identities: state.collected_identities,
  })
  state.identity_values = []
  state.collected_identities = []
  state.source_vector = None
  state.record += 1
  state.phase = ScoreBeginRecord
  Ok(())
}

///|
fn capped_run_end(start : Int32, width : Int32, count : Int32) -> Int32 {
  if width >= count - start {
    count
  } else {
    start + width
  }
}

///|
fn prepare_score_merge(state : ScoreState) -> Unit {
  state.middle = capped_run_end(
    state.run_start,
    state.width,
    state.order.length(),
  )
  state.run_end = capped_run_end(
    state.middle,
    state.width,
    state.order.length(),
  )
  state.left_index = state.run_start
  state.right_index = state.middle
  state.merge_index = state.run_start
  state.tie_index = 0
  state.phase = ScoreMerge
}

///|
fn emit_score_merge(state : ScoreState, take_left : Bool) -> Unit {
  let selected = if take_left {
    let value = state.order[state.left_index]
    state.left_index += 1
    value
  } else {
    let value = state.order[state.right_index]
    state.right_index += 1
    value
  }
  state.scratch[state.merge_index] = Some(selected)
  state.merge_index += 1
  // A decided tie returns to the merge owner, which checks exhausted sides
  // before reading the next pair. Never reuse a completed comparison.
  state.phase = ScoreMerge
  if state.merge_index >= state.run_end {
    state.run_start = state.run_end
    state.phase = ScorePrepareMerge
  }
}

///|
fn merge_score_record(state : ScoreState) -> Unit {
  if state.left_index >= state.middle {
    emit_score_merge(state, false)
    return
  }
  if state.right_index >= state.run_end {
    emit_score_merge(state, true)
    return
  }
  let left = state.order[state.left_index]
  let right = state.order[state.right_index]
  if left.score > right.score {
    emit_score_merge(state, true)
  } else if left.score < right.score {
    emit_score_merge(state, false)
  } else {
    state.tie_index = 0
    state.phase = ScoreCompareTie
  }
}

///|
fn compare_score_tie(state : ScoreState) -> Result[Unit, ScoreIssue] {
  let left = state.order[state.left_index]
  let right = state.order[state.right_index]
  if state.tie_index >= state.identity_count {
    emit_score_merge(state, true)
    return Ok(())
  }
  let result = match
    advance_score_key(
      state,
      left.identities[state.tie_index],
      right.identities[state.tie_index],
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard result is Some(comparison) else { return Ok(()) }
  if comparison < 0 {
    emit_score_merge(state, true)
  } else if comparison > 0 {
    emit_score_merge(state, false)
  } else {
    state.tie_index += 1
  }
  Ok(())
}

///|
fn begin_emit_record(state : ScoreState) -> Unit {
  state.emit_field = 0
  state.emit_fields = []
  state.phase = ScoreReadEmitFields
}

///|
fn read_emit_field(state : ScoreState) -> Result[Unit, ScoreIssue] {
  let source_index = state.order[state.emit_index].source_index
  guard score_source_field(state.source, source_index, state.emit_field)
    is Some(field) else {
    return Err(InvalidScoreRecord(source_index))
  }
  state.emit_fields.push(field)
  state.emit_field += 1
  Ok(())
}

///|
fn append_score_value(state : ScoreState) -> Result[Unit, ScoreIssue] {
  guard @value.checked_number_value(
      state.order[state.emit_index].score,
      state.score_contract,
    )
    is Some(score) else {
    return Err(InvalidScoreKernel)
  }
  state.emit_fields.push((@schema.Unqualified("score"), score))
  state.phase = ScoreCommitRecord
  Ok(())
}

///|
fn commit_score_record(state : ScoreState) -> Result[Unit, ScoreIssue] {
  guard state.output is Some(output) else { return Err(InvalidScoreKernel) }
  match
    @records.start_record_append(
      output,
      state.emit_fields,
      external_workspace_slots=state.caller_workspace,
    ) {
    Ok(cursor) => {
      state.output_append = Some(cursor)
      state.phase = ScoreAppendRecord
      Ok(())
    }
    Err(issue) => Err(ScoreOutput(issue))
  }
}

///|
fn score_step(
  state : ScoreState,
  quantum : Int32,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[@records.Completed, ScoreIssue] {
  let mut used = 0
  let mut progress = 0
  while used < quantum {
    if @bounded.stop_requested(reader) is Some(reason) {
      return @bounded.Stopped(reason, progress, used)
    }
    if !score_source_available(state.source) {
      return @bounded.Failed(ScoreInputUnavailable, progress, used)
    }
    if used >= state.control_work_remaining {
      return @bounded.Failed(ScoreWorkLimit, progress, used)
    }
    match state.phase {
      ScoreValidateQuery =>
        if state.component < state.dimensions {
          used += 1
          match validate_query_component(state) {
            Ok(_) => ()
            Err(issue) => return @bounded.Failed(issue, progress, used)
          }
        } else {
          state.phase = ScoreInitializeScratch
        }
      ScoreInitializeScratch =>
        if state.scratch.length() <
          score_source_record_count(state.source).unwrap_or(0) {
          state.scratch.push(None)
          used += 1
        } else {
          state.phase = ScoreBeginRecord
        }
      ScoreBeginRecord =>
        if state.record < score_source_record_count(state.source).unwrap_or(0) {
          used += 1
          match begin_score_record(state) {
            Ok(_) => ()
            Err(issue) => return @bounded.Failed(issue, progress, used)
          }
        } else {
          state.phase = ScorePreparePass
        }
      ScoreInitializeIdentities =>
        if state.identity_values.length() < state.identity_count {
          state.identity_values.push(None)
          used += 1
        } else {
          state.phase = ScoreReadField
        }
      ScoreReadField => {
        let count = score_source_field_count(state.source, state.record).unwrap_or(
          -1,
        )
        if state.field < count {
          used += 1
          match load_score_field(state) {
            Ok(_) => ()
            Err(issue) => return @bounded.Failed(issue, progress, used)
          }
        } else {
          used += 1
          match finish_score_fields(state) {
            Ok(_) => ()
            Err(issue) => return @bounded.Failed(issue, progress, used)
          }
        }
      }
      ScoreMatchIdentity => {
        used += 1
        match match_score_identity(state) {
          Ok(_) => ()
          Err(issue) => return @bounded.Failed(issue, progress, used)
        }
      }
      ScoreMatchComponent => {
        used += 1
        match match_score_component(state) {
          Ok(_) => ()
          Err(issue) => return @bounded.Failed(issue, progress, used)
        }
      }
      ScoreValidateIdentities => {
        used += 1
        match validate_score_identity(state) {
          Ok(_) => ()
          Err(issue) => return @bounded.Failed(issue, progress, used)
        }
      }
      ScoreFoldComponents =>
        if state.component < state.dimensions {
          used += 1
          match fold_score_component(state) {
            Ok(_) => ()
            Err(issue) => return @bounded.Failed(issue, progress, used)
          }
        } else {
          state.phase = ScoreFinishFold
        }
      ScoreFinishFold => {
        used += 1
        match finish_score_fold(state) {
          Ok(_) => progress += 1
          Err(issue) => return @bounded.Failed(issue, progress, used)
        }
      }
      ScorePreparePass =>
        if state.width >= state.order.length() {
          state.scratch.clear()
          state.emit_index = 0
          state.phase = ScoreBeginEmit
        } else {
          state.run_start = 0
          state.phase = ScorePrepareMerge
        }
      ScorePrepareMerge =>
        if state.run_start >= state.order.length() {
          state.copy_index = 0
          state.phase = ScoreCopyPass
        } else {
          prepare_score_merge(state)
        }
      ScoreMerge => {
        merge_score_record(state)
        used += 1
      }
      ScoreCompareTie => {
        used += 1
        match compare_score_tie(state) {
          Ok(_) => ()
          Err(issue) => return @bounded.Failed(issue, progress, used)
        }
      }
      ScoreCopyPass =>
        if state.copy_index < state.order.length() {
          guard state.scratch[state.copy_index] is Some(record) else {
            return @bounded.Failed(InvalidScoreKernel, progress, used)
          }
          state.order[state.copy_index] = record
          state.scratch[state.copy_index] = None
          state.copy_index += 1
          used += 1
        } else {
          state.width = if state.width > state.order.length() / 2 {
            state.order.length()
          } else {
            state.width * 2
          }
          state.phase = ScorePreparePass
        }
      ScoreBeginEmit =>
        if state.emit_index < state.order.length() {
          begin_emit_record(state)
        } else {
          state.phase = ScoreFinish
        }
      ScoreReadEmitFields => {
        let source_index = state.order[state.emit_index].source_index
        let count = score_source_field_count(state.source, source_index).unwrap_or(
          -1,
        )
        if state.emit_field < count {
          used += 1
          match read_emit_field(state) {
            Ok(_) => ()
            Err(issue) => return @bounded.Failed(issue, progress, used)
          }
        } else {
          state.phase = ScoreAppendValue
        }
      }
      ScoreAppendValue => {
        used += 1
        match append_score_value(state) {
          Ok(_) => ()
          Err(issue) => return @bounded.Failed(issue, progress, used)
        }
      }
      ScoreCommitRecord => {
        used += 1
        match commit_score_record(state) {
          Ok(_) => ()
          Err(issue) => return @bounded.Failed(issue, progress, used)
        }
      }
      ScoreAppendRecord => {
        used += 1
        guard state.output_append is Some(cursor) else {
          return @bounded.Failed(InvalidScoreKernel, progress, used)
        }
        match @records.advance_record_append(cursor) {
          Ok(false) => ()
          Ok(true) => {
            state.output_append = None
            state.emit_fields = []
            state.emit_index += 1
            state.phase = ScoreBeginEmit
            progress += 1
          }
          Err(issue) =>
            return @bounded.Failed(ScoreOutput(issue), progress, used)
        }
      }
      ScoreFinish => {
        used += 1
        guard state.output is Some(output) else {
          return @bounded.Failed(InvalidScoreKernel, progress, used)
        }
        state.output = None
        return match @records.finish_output(output) {
          Ok(value) => @bounded.Complete(value, progress, used)
          Err(issue) => @bounded.Failed(ScoreOutput(issue), progress, used)
        }
      }
    }
  }
  state.control_work_remaining -= used
  @bounded.Continue(progress, used)
}

///|
fn cleanup_score_state(state : ScoreState) -> Bool {
  if state.output_append is Some(cursor) {
    @records.cleanup_record_append(cursor) |> ignore
    state.output_append = None
  }
  state.current_field = None
  state.key_comparison = None
  state.name_offset = 0
  if state.output is Some(output) {
    @records.cancel_output(output) |> ignore
    state.output = None
  }
  state.query = []
  state.identity_values = []
  state.collected_identities = []
  state.order = []
  state.scratch = []
  state.emit_fields = []
  state.source_vector = None
  state.fold = None
  true
}

///|
fn start_score_source(
  control : @bounded.Control,
  sequence : @lower.PreparedSequence,
  step : Int32,
  source : ScoreSource,
  vectors : @carrier.Vectors,
  limits : @storage.Limits,
  storage_bytes : Int64,
  available : () -> Bool,
  control_work_limit : Int32,
) -> Result[ScoreExecution, ScoreIssue] {
  let owner = @lower.sequence_owner(sequence)
  guard @lower.sequence_step(sequence, step)
    is Some(@lower.VectorStep(prepared)) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) &&
    @lower.operation(node) == "VEC.score_sort" else {
    return Err(InvalidScoreKernel)
  }
  guard score_source_record_count(source) is Some(records) &&
    @lower.vector_output_carrier(prepared)
    is @carrier.VectorValue(output_vectors) &&
    @carrier.lookup(
      @carrier.vector_records(output_vectors),
      @schema.Unqualified("score"),
    )
    is @carrier.Present({ contract: Some(score_contract), .. }) &&
    score_contract.shape is @contract.Number &&
    !score_contract.nullable else {
    return Err(ScoreInputUnavailable)
  }
  let raw_dimensions = @carrier.vector_dimensions(vectors)
  guard raw_dimensions >= 1.0 && raw_dimensions <= 2147483647.0 else {
    return Err(InvalidScoreLimits)
  }
  let dimensions = raw_dimensions.to_int()
  guard dimensions.to_double() == raw_dimensions &&
    @lower.vector_score_query_count(prepared) == Some(dimensions) &&
    @lower.vector_score_metric(prepared) is Some(metric) else {
    return Err(InvalidScoreKernel)
  }
  let identity_count = @carrier.vector_identity_count(vectors)
  let output_fields = @carrier.field_count(
    @carrier.vector_records(output_vectors),
  )
  guard identity_count > 0 &&
    @storage.append_workspace_slots(
      output_fields,
      @carrier.vector_identity_count(output_vectors),
      limits.max_value_depth,
    )
    is Some(append_slots) &&
    score_workspace(
      records, dimensions, identity_count, output_fields, append_slots,
    )
    is Some((workspace, caller_workspace)) &&
    workspace <= limits.max_workspace_slots else {
    return Err(ScoreWorkspaceLimit)
  }
  if control_work_limit < 0 {
    return Err(InvalidScoreLimits)
  }
  if control_work_limit == 0 {
    return Err(ScoreWorkLimit)
  }
  let numeric_metric = match metric {
    @lower.CosineScore => @numeric.Cosine
    @lower.DotScore => @numeric.Dot
    @lower.L2Score => @numeric.L2
  }
  let output = match
    @records.prepare_output(
      owner,
      @pipeline.Step(step),
      limits,
      storage_bytes,
      available,
    ) {
    Ok(value) => value
    Err(issue) => return Err(ScoreOutput(issue))
  }
  let state : ScoreState = {
    source,
    vectors,
    prepared,
    output: Some(output),
    score_contract,
    metric: numeric_metric,
    dimensions,
    identity_count,
    caller_workspace,
    component_name: @carrier.vector_components(vectors).name,
    name_offset: 0,
    key_comparison: None,
    output_append: None,
    query: [],
    phase: ScoreValidateQuery,
    record: 0,
    field: 0,
    identity_probe: 0,
    current_field: None,
    source_vector: None,
    identity_values: [],
    collected_identities: [],
    component: 0,
    fold: None,
    finished_score: 0.0,
    order: [],
    scratch: [],
    width: 1,
    run_start: 0,
    left_index: 0,
    middle: 0,
    right_index: 0,
    run_end: 0,
    merge_index: 0,
    tie_index: 0,
    copy_index: 0,
    emit_index: 0,
    emit_field: 0,
    emit_fields: [],
    control_work_remaining: control_work_limit,
  }
  let (session, token) = @bounded.start(
    control, state, score_step, cleanup_score_state, @records.discard_completed,
  )
  Ok({
    state,
    session,
    token: Some(token),
    max_noninterruptible_value_nodes: limits.max_value_nodes,
    max_noninterruptible_value_bytes: limits.max_value_bytes,
  })
}

///|
fn start_score_with_control_work_limit(
  control : @bounded.Control,
  sequence : @lower.PreparedSequence,
  step : Int32,
  input : @records.ProducerRead,
  limits : @storage.Limits,
  storage_bytes : Int64,
  available : () -> Bool,
  control_work_limit : Int32,
) -> Result[ScoreExecution, ScoreIssue] {
  let owner = @lower.sequence_owner(sequence)
  guard @records.producer_read_matches_operation_input(input, owner, step, 0) else {
    return Err(InvalidScoreKernel)
  }
  guard @records.producer_read_storage(input) is Some(storage) &&
    @storage.carrier(storage) is @carrier.VectorValue(vectors) else {
    return Err(ScoreInputUnavailable)
  }
  start_score_source(
    control,
    sequence,
    step,
    Stored(input, storage),
    vectors,
    limits,
    storage_bytes,
    available,
    control_work_limit,
  )
}

///|
pub fn start_score_view(
  control : @bounded.Control,
  sequence : @lower.PreparedSequence,
  step : Int32,
  input : @carrier_runtime.ProducerView,
  limits : @storage.Limits,
  storage_bytes : Int64,
  available : () -> Bool,
  control_work_limit~ : Int32? = None,
) -> Result[ScoreExecution, ScoreIssue] {
  let owner = @lower.sequence_owner(sequence)
  guard @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) &&
    @lower.operation(node) == "VEC.score_sort" &&
    @lower.node_input_target(node, 0) is Some(target) &&
    @lower.preparation_carrier_at(@lower.bound_preparation(owner), target)
    is Some(@carrier.VectorValue(vectors)) &&
    @carrier_runtime.producer_view_kind(input) == @carrier.VectorsKind &&
    @carrier_runtime.producer_read_reference_matches_operation_input(
      @carrier_runtime.producer_view_read_reference(input),
      owner,
      step,
      0,
    ) &&
    @carrier_runtime.producer_view_record_count(input) is Some(_) else {
    return Err(InvalidScoreKernel)
  }
  start_score_source(
    control,
    sequence,
    step,
    Viewed(input),
    vectors,
    limits,
    storage_bytes,
    available,
    control_work_limit.unwrap_or(limits.max_work),
  )
}

///|
pub fn start_score(
  control : @bounded.Control,
  sequence : @lower.PreparedSequence,
  step : Int32,
  input : @records.ProducerRead,
  limits : @storage.Limits,
  storage_bytes : Int64,
  available : () -> Bool,
) -> Result[ScoreExecution, ScoreIssue] {
  start_score_with_control_work_limit(
    control,
    sequence,
    step,
    input,
    limits,
    storage_bytes,
    available,
    limits.max_work,
  )
}

///|
pub fn score_max_noninterruptible_value_nodes(value : ScoreExecution) -> Int32 {
  value.max_noninterruptible_value_nodes
}

///|
pub fn score_max_noninterruptible_value_bytes(value : ScoreExecution) -> Int32 {
  value.max_noninterruptible_value_bytes
}

///|
pub fn advance_score(
  value : ScoreExecution,
  quantum : Int32,
) -> Result[ScorePoll, ScoreIssue] {
  guard value.token is Some(token) else {
    return Err(ScoreExecutionIssue(@bounded.Terminal))
  }
  match @bounded.advance(value.session, token, quantum) {
    Err(issue) => Err(ScoreExecutionIssue(issue))
    Ok(@bounded.ContinueWith(next, progress~, work~)) => {
      value.token = Some(next)
      Ok(ScoreContinue(progress~, work~))
    }
    Ok(@bounded.Completed(output, progress~, work~)) => {
      value.token = None
      Ok(ScoreComplete(output, progress~, work~))
    }
    Ok(@bounded.FailedWith(issue, progress~, work~)) => {
      value.token = None
      Ok(ScoreFailed(issue, progress~, work~))
    }
    Ok(@bounded.StoppedWith(reason, progress~, work~)) => {
      value.token = None
      Ok(ScoreStopped(reason, progress~, work~))
    }
  }
}

///|
pub fn score_stopped(value : ScoreExecution) -> Bool {
  @bounded.session_stopped(value.session)
}

///|
pub fn score_cleanup_pending(value : ScoreExecution) -> Bool {
  @bounded.cleanup_pending(value.session)
}

///|
pub fn cleanup_score(value : ScoreExecution) -> Result[Bool, ScoreIssue] {
  @bounded.cleanup(value.session).map_err(issue => ScoreExecutionIssue(issue))
}
