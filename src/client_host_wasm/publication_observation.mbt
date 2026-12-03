///|
/// Physical Store observations, never SDK-supplied scope or commit decisions.
/// The trusted Host must perform the original key lookup under its current
/// publisher and six-fact/File fences before filling this original input.
priv enum PublicationCommitObservation {
  ObservedStored(
    @publication.PublicationContract,
    @publication.PublicationContract,
    @publication.PublicationContract,
  )
  ObservedNotFound
  ObservedQueryFailed
}

///|
fn read_publication_observation(
  value : Instance,
  borrow : @buffers.BufferBorrow,
) -> Result[PublicationCommitObservation, Unit] {
  guard input_cursor(value, borrow.slot) is Some(cursor) &&
    @decode.closed_object(cursor, ["kind", "request", "attempt", "index"])
    is Ok(object) &&
    required_text(object, "kind") is Some(kind) else {
    return Err(())
  }
  match kind {
    "not_found" | "query_failed" => {
      guard @decode.closed_object(cursor, ["kind"]) is Ok(_) else {
        return Err(())
      }
      if kind == "not_found" {
        Ok(ObservedNotFound)
      } else {
        Ok(ObservedQueryFailed)
      }
    }
    "stored" => {
      guard required_text(object, "request") is Some(request_wire) &&
        required_text(object, "attempt") is Some(attempt_wire) &&
        required_text(object, "index") is Some(index_wire) &&
        @publication.admit_publication_contract(
          "publication_request", request_wire, 1048576, 100000, 64,
        )
        is Ok(request) &&
        @publication.admit_publication_contract(
          "publication_attempt", attempt_wire, 1048576, 100000, 64,
        )
        is Ok(attempt) &&
        @publication.admit_publication_contract(
          "public_index_entry", index_wire, 1048576, 100000, 64,
        )
        is Ok(index) else {
        return Err(())
      }
      Ok(ObservedStored(request, attempt, index))
    }
    _ => Err(())
  }
}

///|
fn original_publication_observation_contracts(
  record : StoredPublication,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
) -> (
  @publication.PublicationContract,
  @publication.PublicationContract,
  @publication.PublicationContract,
)? {
  guard record.lookup_index is Some(index) &&
    owner.view_contract(view, 5) is Ok(request) &&
    owner.view_contract(view, 6) is Ok(attempt) &&
    owner.view_contract(view, 7) is Ok(candidate) &&
    @publication.publication_contract_identity(index) ==
    @publication.publication_contract_identity(candidate) &&
    @publication.publication_contract_json(index) ==
    @publication.publication_contract_json(candidate) else {
    return None
  }
  Some((request, attempt, index))
}

///|
fn publication_observation_text_matches(
  text : String,
  wire : Bytes,
  start : Int32,
  end : Int32,
) -> Bool {
  let position = Ref(start)
  let next = (value : Int32) => {
    if position.val >= end || wire[position.val] != value.to_byte() {
      false
    } else {
      position.val += 1
      true
    }
  }
  for point in text.iter() {
    let code = point.to_int()
    let agrees = if code < 0x80 {
      next(code)
    } else if code < 0x800 {
      next(0xc0 | (code >> 6)) && next(0x80 | (code & 63))
    } else if code < 0x10000 {
      next(0xe0 | (code >> 12)) &&
      next(0x80 | ((code >> 6) & 63)) &&
      next(0x80 | (code & 63))
    } else {
      next(0xf0 | (code >> 18)) &&
      next(0x80 | ((code >> 12) & 63)) &&
      next(0x80 | ((code >> 6) & 63)) &&
      next(0x80 | (code & 63))
    }
    if !agrees {
      return false
    }
  }
  position.val == end
}

///|
fn read_exact_publication_observation(
  value : Instance,
  record : StoredPublication,
  borrow : @buffers.BufferBorrow,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
) -> Result[PublicationCommitObservation, Unit] {
  guard original_publication_observation_contracts(record, owner, view)
    is Some((request, attempt, index)) &&
    @buffers.filled_payload_input_bytes(value.pool, borrow) is Some(wire) &&
    wire.length() > 5 &&
    wire.length() <= 65540 else {
    return Err(())
  }
  let request_bytes = wire[0].to_int() |
    (wire[1].to_int() << 8) |
    (wire[2].to_int() << 16) |
    (wire[3].to_int() << 24)
  guard request_bytes > 0 && request_bytes < wire.length() - 4 else {
    return Err(())
  }
  let boundary = 4 + request_bytes
  if !publication_observation_text_matches(
      @publication.publication_contract_json(request),
      wire,
      4,
      boundary,
    ) ||
    !publication_observation_text_matches(
      @publication.publication_contract_json(attempt),
      wire,
      boundary,
      wire.length(),
    ) {
    return Err(())
  }
  Ok(ObservedStored(request, attempt, index))
}

///|
/// Use the original nominal publisher port, with the actual validated index
/// for ReturnCommitted. No candidate substitution or cached permission occurs.
fn publication_observation_publisher(
  value : Instance,
  record : StoredPublication,
  publisher : Int32,
  current_configuration : Int32,
  index : @publication.PublicationContract?,
  file_state~ : (Int32, @host.ClientSavedRunStateUpdate)? = None,
  fresh_sdk_transfer~ : Bool = false,
  physical_commit~ : @publication.PublicationPublisherPhysicalCommit[Unit, Unit]? = None,
) -> Int32 {
  guard value.publishers.get(publisher) is Some(child) &&
    child.port is Some(port) &&
    child.parent == record.preflight &&
    value.publication_preflights.get(child.parent) is Some(parent) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  if value.closing ||
    value.runtime_closing ||
    record.closing ||
    child.closing ||
    parent.closing {
    return -5
  }
  let observation = match index {
    None => None
    Some(index) => {
      let retained = record.observation
      guard retained is Some(ObservedStored(_, _, admitted) as original) &&
        physical_equal(index, admitted) &&
        publication_observation_still_retained(record, publisher, original) else {
        return -32
      }
      retained
    }
  }
  if physical_commit is Some(_) &&
    (index is Some(_) || !(parent.origin is ComputePublicationPreflight(_))) {
    return -35
  }
  if parent.origin is FilePublicationPreflight(file) {
    if file.request_publisher != Some(publisher) {
      return -35
    }
    let code = match index {
      None =>
        authorize_file_preflight_request(
          value, publisher, child, parent, file, port, current_configuration, current,
        )
      Some(stored) =>
        authorize_sdk_file_observed_index(
          value,
          record,
          publisher,
          child,
          parent,
          file,
          port,
          current_configuration,
          stored,
          file_state~,
        )
    }
    return publication_observation_check_result(
      record, publisher, observation, code,
    )
  }
  if parent.origin is SavedEffectPublicationPreflight(effect) {
    guard record.saved_effect is Some(origin) &&
      physical_equal(origin, effect) &&
      effect.publisher == Some(publisher) &&
      effect.prepared is Some(prepared) &&
      effect.request_allowed else {
      return -35
    }
    let checked = saved_effect_publication_preflight_current(
      value,
      effect,
      current.account,
    )
    if checked != 0 {
      return checked
    }
    if index is Some(observed) &&
      !(record.commit_index is Some(expected) &&
      same_sdk_file_binding(expected, observed)) {
      return -35
    }
    let (request, attempt, store) = prepared.contracts()
    child.configuration = current_configuration
    child.unknown = false
    let checked = publisher_check_status(
      child,
      check_publication_observation_stage(
        port, request, attempt, store, observation,
      ),
    )
    if checked != 0 {
      return checked
    }
    let checked = saved_effect_publication_preflight_current(
      value,
      effect,
      current.account,
    )
    return publication_observation_check_result(
      record, publisher, observation, checked,
    )
  }
  guard parent.origin
    is ComputePublicationPreflight({ prepared: Some(preflight), compute, .. }) else {
    return -2
  }
  if !publication_current(value, record, current.account) {
    return -32
  }
  if fresh_sdk_transfer && record.publications.length() == 1 {
    let code = validate_compute_publisher_start(value, compute, live_only=true)
    if code != 0 {
      return code
    }
  }
  child.configuration = current_configuration
  child.unknown = false
  let (request, attempt) = @local_run.local_publication_preflight_contracts(
    preflight,
  )
  let result = match physical_commit {
    None =>
      check_publication_observation_stage(
        port,
        request,
        attempt,
        child.store,
        observation,
      )
    Some(DefiniteIndexConflict(_) as outcome) =>
      port
      .admit_physical_commit_result(request, attempt, child.store, outcome)
      .map(_ => ())
    Some(_) => Err(@publication.ReferenceMismatch)
  }
  if child.unknown {
    return -36
  }
  if !publication_current(value, record, current.account) {
    return -32
  }
  publication_observation_check_result(
    record,
    publisher,
    observation,
    publisher_check_status(child, result),
  )
}

///|
fn check_publication_observation_stage(
  port : @publication.PublicationPublisherPort,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  store : String,
  observation : PublicationCommitObservation?,
) -> Result[Unit, @publication.PublicationPublisherIssue] {
  match observation {
    None => port.check(request, attempt, store, @publication.Request, None)
    Some(ObservedStored(_, stored_attempt, index)) =>
      port.check_observed_commit(request, attempt, store, stored_attempt, index)
    _ => Err(@publication.ReferenceMismatch)
  }
}

///|
fn publication_observation_check_result(
  record : StoredPublication,
  publisher : Int32,
  observation : PublicationCommitObservation?,
  code : Int32,
) -> Int32 {
  if code == 0 &&
    observation is Some(original) &&
    !publication_observation_still_retained(record, publisher, original) {
    -32
  } else {
    code
  }
}

///|
fn publication_observation_still_retained(
  record : StoredPublication,
  publisher : Int32,
  original : PublicationCommitObservation,
) -> Bool {
  !record.observation_closing &&
  !record.lookup_closing &&
  !record.observation_failed &&
  record.observation_publisher == Some(publisher) &&
  record.observation is Some(active) &&
  physical_equal(active, original)
}

///|
/// Retain the same physical response loan, even after parse/validation failure.
/// Completion here is not Store ACK, durable Unknown recording or Run admission.
pub fn prepare_publication_observation(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  publisher : Int32,
  current_configuration : Int32,
) -> Int32 {
  prepare_original_publication_observation(
    nonce,
    handle,
    input,
    publisher,
    current_configuration,
    exact=false,
  )
}

///|
pub fn prepare_exact_publication_observation(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  publisher : Int32,
  current_configuration : Int32,
) -> Int32 {
  prepare_original_publication_observation(
    nonce,
    handle,
    input,
    publisher,
    current_configuration,
    exact=true,
  )
}

///|
fn prepare_original_publication_observation(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  publisher : Int32,
  current_configuration : Int32,
  exact~ : Bool,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(handle) is Some(record) &&
    value.copies.get(input) is Some((slot, physical)) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  let (owner, view) = match
    publication_commit_export_view(value, record, current.account) {
    Err(code) => return code
    Ok(pair) => pair
  }
  if record.observation_closing || record.lookup_closing {
    return -5
  }
  if record.lookup_failed {
    return -33
  }
  if record.lookup_publisher is Some(original) && original != publisher {
    return -2
  }
  if record.pending || record.observation_failed {
    return -33
  }
  if record.observation_input is Some(original) {
    if original != input || record.observation_publisher != Some(publisher) {
      return -2
    }
    let auth = publication_observation_publisher(
      value,
      record,
      publisher,
      current_configuration,
      None,
    )
    if auth != 0 {
      return auth
    }
    return if record.observation is Some(_) { 0 } else { -33 }
  }
  let auth = publication_observation_publisher(
    value,
    record,
    publisher,
    current_configuration,
    None,
    fresh_sdk_transfer=exact,
  )
  if auth != 0 {
    return auth
  }
  record.observation_input = Some(input)
  record.observation_publisher = Some(publisher)
  let stop = () => physical_reader_stop(physical, handle) == 0
  let borrowed = if exact {
    @buffers.borrow_filled_payload_input(value.pool, slot, stop)
  } else {
    @buffers.borrow_buffer(value.pool, slot, stop)
  }
  let borrow = match borrowed {
    Ok(borrow) => borrow
    Err(issue) => {
      record.observation_failed = true
      return issue_code(issue)
    }
  }
  record.observation_borrow = Some(borrow)
  record.pending = true
  let decoded = if exact {
    read_exact_publication_observation(value, record, borrow, owner, view)
  } else {
    read_publication_observation(value, borrow)
  }
  let result = match decoded {
    Ok(ObservedStored(request, attempt, index) as observation) => {
      guard record.commit is Some(commit) && record.commit_view is Some(view) else {
        record.pending = false
        record.observation_failed = true
        return -32
      }
      // The index remains the exact one admitted by the earlier lookup of
      // this Store snapshot. Both real dependent rows must resolve from it.
      guard record.lookup_input is Some(_) &&
        record.lookup_borrow is Some(_) &&
        record.lookup_index is Some(admitted_index) &&
        record.lookup_identity is Some(identity) &&
        record.lookup_publisher == Some(publisher) &&
        @publication.publication_contract_identity(index) == identity &&
        commit.view_inspected_index_dependencies(view, identity, admitted_index)
        is Ok((request_identity, attempt_identity)) &&
        @publication.publication_contract_identity(request) == request_identity &&
        @publication.publication_contract_identity(attempt) == attempt_identity else {
        record.pending = false
        record.observation_failed = true
        return -32
      }
      match commit.begin_observed_commit(view, request, attempt, index) {
        Ok(_) => {
          record.observation = Some(observation)
          record.observation_exact = exact
          record.observation_progress = Some((false, 0))
          0
        }
        Err(_) => -32
      }
    }
    Ok(observation) => {
      // Missing a dependent contract after finding an index does not prove an
      // uncommitted publication. Query failure stays Unknown with both loans.
      if record.lookup_input is Some(_) && !(observation is ObservedQueryFailed) {
        record.pending = false
        record.observation_failed = true
        return -32
      }
      record.observation = Some(observation)
      record.observation_progress = Some((true, 0))
      0
    }
    Err(_) => -32
  }
  record.pending = false
  if result != 0 {
    record.observation_failed = true
  }
  result
}

///|
/// Observe the original Store outcome in one bounded Wait turn. Charge the
/// retained work first; finish with the existing Publisher and original index
/// under the same Read when ready. Low three bits carry the existing action.
pub fn advance_wait_publication_observation(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
  quantum : Int32,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(handle) is Some(record) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2L
  }
  let (commit, view) = match
    publication_commit_export_view(value, record, current.account) {
    Ok(original) => original
    Err(code) => return code.to_int64()
  }
  if record.observation_closing || record.lookup_closing {
    return -5L
  }
  if quantum <= 0 || quantum > 1024 {
    return -3L
  }
  if record.pending || record.observation_failed || record.observation_checked {
    return -33L
  }
  guard record.observation is Some(observation) &&
    record.observation_publisher is Some(publisher) else {
    return -7L
  }
  let mut work = 0
  if observation is ObservedStored(_, _, _) &&
    !(record.observation_progress is Some((true, _))) {
    let remaining = record.max_work - record.work
    if remaining <= 0L {
      record.observation_failed = true
      return -32L
    }
    let requested = if record.file is Some(_) {
      Int32::min(quantum, 256)
    } else {
      quantum
    }
    let selected_quantum = if remaining < requested.to_int64() {
      remaining.to_int()
    } else {
      requested
    }
    record.pending = true
    let progress = commit.advance_observed_commit(view, selected_quantum)
    record.pending = false
    let (done, used) = match progress {
      Ok(progress) => progress
      Err(_) => {
        record.observation_failed = true
        return -32L
      }
    }
    if used < 0 || used > selected_quantum {
      record.observation_failed = true
      return -33L
    }
    work = used
    record.work += work.to_int64()
    record.observation_progress = Some((done, work))
    if !publication_current(value, record, current.account) {
      record.observation_failed = true
      return -32L
    }
    if !done {
      return work.to_int64() * 8L
    }
  }
  guard record.observation_progress is Some((true, _)) else { return -7L }
  let action = finish_wait_publication_observation(
    value, record, commit, view, observation, publisher, current_configuration,
  )
  if action < 0 {
    action.to_int64()
  } else {
    work.to_int64() * 8L + action.to_int64()
  }
}

///|
fn finish_wait_publication_observation(
  value : Instance,
  record : StoredPublication,
  commit : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  observation : PublicationCommitObservation,
  publisher : Int32,
  current_configuration : Int32,
) -> Int32 {
  let index = match observation {
    ObservedStored(_, _, admitted) =>
      match commit.finish_observed_commit(view) {
        Ok(index) if physical_equal(index, admitted) => Some(index)
        _ => {
          record.observation_failed = true
          return -32
        }
      }
    _ => None
  }
  let auth = publication_observation_publisher(
    value, record, publisher, current_configuration, index,
  )
  if auth != 0 {
    return auth
  }
  guard publication_observation_still_retained(record, publisher, observation) else {
    return -33
  }
  record.observation_index = index
  record.observation_checked = true
  let action = match observation {
    ObservedStored(_, _, _) =>
      @publication.prepare_publication_commit_failure_step(
        true, false, true, false,
      )
    ObservedNotFound =>
      @publication.prepare_publication_commit_failure_step(
        true, false, false, false,
      )
    ObservedQueryFailed =>
      @publication.prepare_publication_commit_failure_step(
        true, true, false, false,
      )
  }
  @publication.publication_commit_failure_action_code(action)
}

///|
/// The exact transport lends only bytes for equality. The checked child owns
/// the original typed contracts and actual Index independently of those bytes.
/// Keep its observation and publisher while returning the physical byte loan.
pub fn retire_publication_exact_observation_transport(
  nonce : Int64,
  handle : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(handle) is Some(record) &&
    record.observation_exact &&
    record.observation_checked &&
    record.observation_index is Some(_) &&
    !record.pending &&
    !record.observation_failed &&
    !record.observation_closing else {
    return -33
  }
  if record.observation_borrow is Some(borrow) {
    let code = status(@buffers.return_buffer_borrow(value.pool, borrow))
    if code != 0 {
      return code
    }
    record.observation_borrow = None
  }
  0
}

///|
/// Return only the same physical response borrow after all observed outputs
/// stopped. Failed cleanup retains the exact input and blocks replacement.
pub fn retire_publication_observation(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(handle) is Some(record) else {
    return -2
  }
  if record.pending {
    return -33
  }
  record.observation_closing = true
  if value.commit_exports
    .values()
    .any(child => {
      child.publication == handle &&
      (
        child.projection is Some(ObservedIndex(_)) ||
        child.projection is Some(ObservedRunState(_)) ||
        child.projection is Some(SDKMeasuredRunState(_, _, _, _))
      )
    }) {
    return -9
  }
  if record.observation_borrow is Some(borrow) {
    let result = status(@buffers.return_buffer_borrow(value.pool, borrow))
    if result != 0 {
      return result
    }
    record.observation_borrow = None
  }
  if record.observation is Some(ObservedStored(_, _, _)) {
    guard record.commit is Some(commit) && record.commit_view is Some(view) else {
      return -32
    }
    match commit.release_observed_commit(view) {
      Err(_) => return -32
      Ok(_) => ()
    }
  }
  record.observation_input = None
  record.observation_publisher = None
  record.observation_exact = false
  record.observation = None
  record.observation_progress = None
  record.observation_index = None
  record.observation_failed = false
  record.observation_checked = false
  record.observation_closing = false
  0
}
