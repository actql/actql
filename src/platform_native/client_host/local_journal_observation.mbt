///|
pub(all) enum NativeInstalledRunFact {
  ObservedDefinitionAdmission
  ObservedPhysicalStartReservation
  ObservedDispatchCleanup
  ObservedTaskStart(Int32)
  ObservedTaskCompletion(Int32, Double)
  ObservedResultCommit
  ObservedCancellationAccepted(Int64)
  ObservedCheckpointResolved(Double)
  ObservedEffectFileWrite
  ObservedEffectTargetVersionMismatch
  ObservedEffectApplication(@publication.RunOutcomeStatus)
  ObservedSourceAttemptStarted
  ObservedModelAttemptStarted(String)
  ObservedModelResponse(String)
  ObservedOwner(@publication.RunOwnerObservation, Int32?)
}

///|
/// The fields of a diagnostic record from the original Run's typed facts.
pub(all) struct NativeInstalledRunFactProjection {
  operation : String
  event : String
  task : Int32?
  outcome : String?
  revision : Int64?
  physical_stop : String?
  attempt_cid : String?
  duration_ms : Double?
  owner_fact_key : String?
  primary_diagnostic : (String, String, String)?
}

///|
pub fn NativeInstalledRunFact::emit_projection(
  self : Self,
  emit : (NativeInstalledRunFactProjection) -> Bool,
  emit_selected_rows : (Int32) -> Unit,
) -> Unit {
  let record = (operation, event) => NativeInstalledRunFactProjection::{
    operation,
    event,
    task: None,
    outcome: None,
    revision: None,
    physical_stop: None,
    attempt_cid: None,
    duration_ms: None,
    owner_fact_key: None,
    primary_diagnostic: None,
  }
  match self {
    ObservedDefinitionAdmission =>
      emit(record("run", "definition_admitted")) |> ignore
    ObservedPhysicalStartReservation =>
      emit(record("run", "physical_start_reserved")) |> ignore
    ObservedDispatchCleanup =>
      emit(record("cleanup", "cleanup_completed")) |> ignore
    ObservedTaskStart(task) =>
      emit({ ..record("compute", "task_started"), task: Some(task), }) |> ignore
    ObservedTaskCompletion(task, duration) =>
      emit({
        ..record("compute", "task_completed"),
        task: Some(task),
        duration_ms: Some(duration),
        outcome: Some("succeeded"),
      })
      |> ignore
    ObservedResultCommit =>
      emit({
        ..record("publication", "result_committed"),
        outcome: Some("succeeded"),
      })
      |> ignore
    ObservedCancellationAccepted(revision) =>
      emit({
        ..record("run", "cancellation_requested"),
        outcome: Some("accepted"),
        revision: Some(revision),
      })
      |> ignore
    ObservedCheckpointResolved(elapsed) =>
      emit({
        ..record("approval", "checkpoint_resolved"),
        duration_ms: Some(elapsed),
        outcome: Some("committed"),
      })
      |> ignore
    ObservedEffectFileWrite =>
      emit(record("effect", "write_observed")) |> ignore
    ObservedEffectTargetVersionMismatch =>
      emit({
        ..record("effect", "dispatch_failed"),
        primary_diagnostic: Some(
          (
            "EffectTargetVersionMismatch", "effect_apply_preflight", "target_version_mismatch",
          ),
        ),
      })
      |> ignore
    ObservedEffectApplication(status) => {
      let outcome = match status {
        Succeeded => "committed"
        NeedsReconciliation => "needs_reconciliation"
        _ => return
      }
      emit({
        ..record("effect", "application_observed"),
        outcome: Some(outcome),
      })
      |> ignore
    }
    ObservedSourceAttemptStarted =>
      emit(record("source", "attempt_started")) |> ignore
    ObservedModelAttemptStarted(attempt_cid) =>
      emit({
        ..record("infer", "attempt_started"),
        attempt_cid: Some(attempt_cid),
      })
      |> ignore
    ObservedModelResponse(attempt_cid) =>
      emit({
        ..record("infer", "transport_completed"),
        outcome: Some("confirmed"),
        attempt_cid: Some(attempt_cid),
      })
      |> ignore
    ObservedOwner(fact, selected_rows) => {
      guard fact.key() is Some(fact_key) else { return }
      let emitted = emit({
        ..record("run", "owner_observed"),
        outcome: Some(fact.outcome()),
        revision: Some(fact.revision),
        physical_stop: if fact.physical_stop_confirmed {
          Some("confirmed")
        } else {
          None
        },
        owner_fact_key: Some(fact_key),
      })
      if emitted && selected_rows is Some(rows) {
        emit_selected_rows(rows)
      }
    }
  }
}

///|
pub(all) struct NativeInstalledRunObservation {
  now : () -> Double
  emit : (@sqlite.NativeJournalObservationKey, NativeInstalledRunFact) -> Unit
}

///|
priv struct NativeInstalledJournalObservation {
  run : NativeInstalledRunObservation?
  pending : Array[() -> Unit]
  mut projecting_park : Bool
  mut write_unconfirmed : Bool
}

///|
pub fn NativeLocalJournalCapture::enable_journal_observation(
  self : Self,
  run~ : NativeInstalledRunObservation? = None,
) -> Bool {
  guard !self.closing &&
    self.original_resources is Some(resources) &&
    self.opening is JournalAcquired(host) &&
    host.combined_adoption is Some(_) &&
    host.database.uses_pinned_local_journal() &&
    resources.observation is None else {
    return false
  }
  guard observation_original_current(resources, host) is Ok(_) else {
    return false
  }
  resources.observation = Some({
    run,
    pending: [],
    projecting_park: false,
    write_unconfirmed: false,
  })
  true
}

///|
pub fn NativeLocalJournalCapture::installed_run_observation(
  self : Self,
) -> NativeInstalledRunObservation? {
  guard !self.closing &&
    self.original_resources is Some(original) &&
    original.observation is Some(observation) else {
    return None
  }
  observation.run
}

///|
/// Retain optional callbacks from the original owners until their operation
/// returns. Application delivery still belongs to the existing JS projection.
pub fn NativeLocalJournalCapture::defer_journal_observation(
  self : Self,
  observe : () -> Unit,
) -> Bool {
  guard !self.closing &&
    self.original_resources is Some(original) &&
    original.observation is Some(observation) &&
    observation.pending.length() < 256 else {
    return false
  }
  observation.pending.push(observe)
  true
}

///|
pub fn NativeLocalJournalCapture::flush_observation_callbacks(
  self : Self,
) -> Unit {
  guard !self.closing &&
    !self.read_operation.is_entered() &&
    self.original_resources is Some(original) &&
    original.active_phase is None &&
    original.store_operation is None &&
    !original.interrupted &&
    original.observation is Some(observation) &&
    !observation.pending.is_empty() else {
    return
  }
  observation.project_pending()
}

///|
fn NativeInstalledJournalObservation::project_pending(
  observation : Self,
) -> Unit {
  let pending = observation.pending.copy()
  observation.pending.clear()
  for observe in pending {
    observe()
  }
}

///|
// A committed Step can stay parked until its deadline. Project the facts
// already issued by the scheduler before the pause becomes visible. The
// original control loan suspends the Read for the same budget transactions.
// Only the trusted queue projection is synchronous, delivery stays deferred.
fn NativeLocalStoreOperation::project_parked_task_facts(self : Self) -> Unit {
  guard self.receiver.original is Some(original) &&
    original.observation is Some(observation) &&
    !observation.pending.is_empty() else {
    return
  }
  // A refused loan leaves the facts queued for the ordinary Read return.
  // Physical phase failures remain with the original Store receiver.
  self.with_original_source_control_read(capture => {
    capture.outside_original_read(() => {
      observation.projecting_park = true
      defer {
        observation.projecting_park = false
      }
      observation.project_pending()
    })
  })
  |> ignore
}

///|
fn observation_original_current(
  original : NativeLocalJournalOriginalResources,
  host : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  original.stage(@arena.HostRead, () => {
    host
    .check_binding_read_prefix(retained_runtime=true)
    .bind(_ => host.check_database_file_original())
  })
}

///|
fn[T] NativeLocalJournalCapture::with_observation_original(
  self : Self,
  perform : (
    @sqlite.Database,
    @sqlite.NativeJournalObservationPorts,
    NativeInstalledJournalObservation,
  ) -> Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  guard !self.closing &&
    self.read_operation_issue is None &&
    self.opening is JournalAcquired(host) &&
    self.original_resources is Some(original) &&
    original.store_operation is None &&
    original.observation is Some(observation) &&
    (
      !self.read_operation.is_entered() ||
      (
        observation.projecting_park &&
        self.read_operation.may_reuse() &&
        original.active_phase is None
      )
    ) &&
    host.database.original_observation_ports() is Some(ports) else {
    return Err(OriginalResourceScopePending)
  }
  observation_original_current(original, host).bind(_ => {
    original.stage(@arena.HostSqlite, () => {
      guard !host.database.transaction_fenced() &&
        host.database.transaction_state()
        is Ok(@sqlite.NoActiveSqliteTransaction) &&
        (ports.format_current)() else {
        return Err(CustodyLost)
      }
      perform(host.database, ports, observation)
    })
  })
}

///|
/// Use the same Journal's Write, outside the work's operation loan. A lost
/// optional COMMIT disables further charges. The semantic Journal stays usable
/// only when its physical transaction is positively stopped.
fn[T] observation_write(
  database : @sqlite.Database,
  observation : NativeInstalledJournalObservation,
  perform : () -> Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  guard !observation.write_unconfirmed else { return Err(TransactionUnknown) }
  guard database.begin_journal_write() is Ok(_) else {
    return Err(TransactionUnknown)
  }
  let value = match perform() {
    Ok(value) => value
    Err(issue) => {
      database.rollback_journal_write() |> ignore
      return Err(issue)
    }
  }
  let returned = database.observe_transaction_step(@sqlite.Commit)
  if original_journal_transaction_disposition(@sqlite.Commit, returned)
    is @host.TransactionAcknowledged {
    return Ok(value)
  }
  let stopped = database.rollback_journal_write() is Ok(_)
  let refused = match returned.result {
    Err({ reply: @sqlite.SqlNotIssued, .. }) => true
    Err({ reply: @sqlite.SqlRejected(code), .. }) =>
      code.primary == 5 || code.primary == 6
    _ => false
  }
  if !stopped || !refused {
    observation.write_unconfirmed = true
  }
  Err(TransactionUnknown)
}

///|
fn observation_hex(value : StringView) -> Bool {
  value.iter().all(c => ('0' <= c && c <= '9') || ('a' <= c && c <= 'f'))
}

///|
fn valid_observation_key(key : @sqlite.NativeJournalObservationKey) -> Bool {
  key.namespace_id.length() <= 256 &&
  [key.authority_scope_cid, key.definition_cid]
  .iter()
  .all(value => {
    value.length() == 71 &&
    value.has_prefix("sha256:") &&
    observation_hex(value[7:])
  })
}

///|
fn valid_observation_label(value : String) -> Bool {
  value.length() >= 1 &&
  value.length() <= 64 &&
  value[:]
  .iter()
  .all(c => {
    ('a' <= c && c <= 'z') ||
    ('A' <= c && c <= 'Z') ||
    ('0' <= c && c <= '9') ||
    c is ('.' | '_' | '/' | '-')
  })
}

///|
fn valid_observation_fact(value : String?) -> Bool {
  guard value is Some(fact) else { return true }
  guard fact.length() <= 64 &&
    fact.split(";").collect() is [kind, revision, pending, stop] else {
    return false
  }
  kind.length() >= 1 &&
  kind.length() <= 24 &&
  kind.iter().all(c => ('a' <= c && c <= 'z') || c == '_') &&
  revision.length() >= 1 &&
  revision.length() <= 16 &&
  (revision.length() == 1 || revision[0] != '0') &&
  revision.iter().all(c => '0' <= c && c <= '9') &&
  [pending, stop].iter().all(v => v == "0" || v == "1" || v == "?")
}

///|
fn valid_observation_context(wire : String?) -> Bool {
  guard wire is Some(text) else { return true }
  guard text.length() <= 256 else { return false }
  let parsed = @json.parse(text) catch { _ => return false }
  guard parsed
    is {
      "traceId": String(trace_id),
      "spanId": String(span_id),
      "traceFlags": Number(flags, ..),
      ..
    } &&
    trace_id.length() == 32 &&
    observation_hex(trace_id[:]) &&
    trace_id != "0".repeat(32) &&
    span_id.length() == 16 &&
    observation_hex(span_id[:]) &&
    span_id != "0".repeat(16) &&
    (flags == 0.0 || flags == 1.0) else {
    return false
  }
  let flag = if flags == 0.0 { "0" } else { "1" }
  text ==
  "{\"traceId\":\"" +
  trace_id +
  "\",\"spanId\":\"" +
  span_id +
  "\",\"traceFlags\":" +
  flag +
  "}"
}

///|
fn retained_observation_request(
  ports : @sqlite.NativeJournalObservationPorts,
  key : @sqlite.NativeJournalObservationKey,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard (ports.request_wire)(key) is Ok(Some(wire)) &&
    @host.admit_client_request_identity_record_wire(wire) is Ok(request) &&
    @host.client_request_authority_scope_cid(request) == key.authority_scope_cid else {
    return Err(CustodyLost)
  }
  Ok(@host.client_request_caller_id(request))
}

///|
pub fn NativeLocalJournalCapture::initialize_observation_budget(
  self : Self,
  key : @sqlite.NativeJournalObservationKey,
  request_id : String,
  scope : String,
  revision : String,
  context : String?,
  max_runs : Int32,
) -> Bool {
  guard valid_observation_key(key) &&
    request_id.length() <= 256 &&
    valid_observation_label(scope) &&
    valid_observation_label(revision) &&
    valid_observation_context(context) &&
    max_runs >= 1 &&
    max_runs <= 1024 else {
    return false
  }
  self.with_observation_original((database, ports, observation) => {
    observation_write(database, observation, () => {
      guard retained_observation_request(ports, key) is Ok(original) &&
        original == request_id else {
        return Err(CustodyLost)
      }
      (ports.insert)(
        key,
        {
          request_id,
          scope,
          revision,
          context,
          records: 0L,
          bytes: 0L,
          owner_fact: None,
        },
        max_runs,
      ).map_err(issue => Journal(Physical(issue)))
    })
  })
  is Ok(true)
}

///|
pub(all) enum NativeObservationCharge {
  ObservationCharged(String?)
  ObservationLimited
  ObservationRepeated
}

///|
pub fn NativeLocalJournalCapture::consume_observation_budget(
  self : Self,
  key : @sqlite.NativeJournalObservationKey,
  scope : String,
  revision : String,
  bytes : Int64,
  max_records : Int64,
  max_bytes : Int64,
  owner_fact : String?,
) -> NativeObservationCharge? {
  guard valid_observation_key(key) &&
    valid_observation_label(scope) &&
    valid_observation_label(revision) &&
    bytes >= 0L &&
    max_records >= 0L &&
    max_bytes >= 0L &&
    valid_observation_fact(owner_fact) else {
    return None
  }
  let observed = self.with_observation_original((database, ports, observation) => {
    observation_write(database, observation, () => {
      guard retained_observation_request(ports, key) is Ok(original) &&
        (ports.read)(key) is Ok(Some(saved)) &&
        saved.request_id == original &&
        saved.scope == scope &&
        saved.revision == revision &&
        saved.records >= 0L &&
        saved.records <= 9007199254740991L &&
        saved.bytes >= 0L &&
        saved.bytes <= 9007199254740991L &&
        valid_observation_fact(saved.owner_fact) &&
        valid_observation_context(saved.context) else {
        return Err(CustodyLost)
      }
      match
        @observation.decide_journal_observation_charge(
          saved.records,
          saved.bytes,
          max_records,
          max_bytes,
          bytes,
          saved.owner_fact,
          owner_fact,
        ) {
        Ok(@observation.ObservationRepeated) => Ok(ObservationRepeated)
        Err(_) => Ok(ObservationLimited)
        Ok(@observation.ObservationCharged) =>
          match (ports.charge)(key, bytes, owner_fact) {
            Ok(true) => Ok(ObservationCharged(saved.context))
            Ok(false) => Err(CustodyLost)
            Err(issue) => Err(Journal(Physical(issue)))
          }
      }
    })
  })
  match observed {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
pub fn NativeLocalJournalCapture::observe_run_id(
  self : Self,
  key : @sqlite.NativeJournalObservationKey,
) -> String? {
  guard valid_observation_key(key) else { return None }
  let observed = self.with_observation_original((_, ports, _) => {
    guard (ports.definition_wire)(key) is Ok(Some(wire)) &&
      @publication.admit_publication_contract(
        "run_definition", wire, 65536, 8192, 64,
      )
      is Ok(definition) &&
      @publication.publication_contract_identity(definition) ==
      key.definition_cid &&
      @publication.publication_contract_run_definition_scope(definition) ==
      Some(key.namespace_id) &&
      @publication.run_definition_run_id(definition) is Ok(run_id) else {
      return Err(CustodyLost)
    }
    Ok(run_id)
  })
  match observed {
    Ok(run_id) => Some(run_id)
    Err(_) => None
  }
}
