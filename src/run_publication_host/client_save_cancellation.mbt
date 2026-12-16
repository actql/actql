///|
/// Work done between observations of the original Run's cancellation head.
/// Only the physical save owner records advances and successfully written
/// bytes. This counter performs no I/O and grants no authority.
struct ClientSaveCancellationCadence {
  advance_limit : Int32
  mut bytes : Int32
  mut advances : Int32
  mut incomplete_work : Int32
}

///|
pub fn client_save_cancellation_cadence(
  advance_limit~ : Int32 = 32,
) -> ClientSaveCancellationCadence {
  {
    advance_limit: Int32::max(1, advance_limit),
    bytes: 0,
    advances: 0,
    incomplete_work: 0,
  }
}

///|
/// Limit the next file write to the bytes left before an observation.
pub fn ClientSaveCancellationCadence::remaining_write_bytes(
  self : ClientSaveCancellationCadence,
) -> Int32 {
  65536 - self.bytes
}

///|
/// Remaining row or transition advances before observing the original Run.
pub fn ClientSaveCancellationCadence::remaining_advances(
  self : ClientSaveCancellationCadence,
) -> Int32 {
  self.advance_limit - self.advances
}

///|
/// Saturate the counters at the observation boundary.
pub fn ClientSaveCancellationCadence::record(
  self : ClientSaveCancellationCadence,
  bytes : Int32,
  advances : Int32,
  incomplete_work~ : Int32 = 0,
) -> Bool {
  self.bytes += Int32::min(Int32::max(0, bytes), self.remaining_write_bytes())
  self.advances += Int32::min(
    Int32::max(0, advances),
    self.remaining_advances(),
  )
  // A single complex row can spend many bounded steps measuring before
  // either row count or emitted bytes grow. Observe within that work too.
  if advances > 0 {
    self.incomplete_work = 0
  } else {
    self.incomplete_work += Int32::min(
      Int32::max(0, incomplete_work),
      self.advance_limit - self.incomplete_work,
    )
  }
  self.bytes == 65536 ||
  self.advances == self.advance_limit ||
  self.incomplete_work == self.advance_limit
}

///|
/// Start a new interval after a successful observation.
pub fn ClientSaveCancellationCadence::observed(
  self : ClientSaveCancellationCadence,
) -> Unit {
  self.bytes = 0
  self.advances = 0
  self.incomplete_work = 0
}

///|
/// Sample the original Run's revision during a save. An unchanged revision
/// needs only the header. Retain a new observation once its snapshot has
/// returned and confirmed that cancellation has not been accepted.
pub fn[Issue] poll_client_save_cancellation_revision(
  observed : Ref[Int64?],
  read_revision : () -> Result[Int64, Issue],
  read_snapshot : (Int64) -> Result[(Int64, Bool), Issue],
  regression : Issue,
) -> Result[Bool, Issue] {
  read_revision().bind(revision => {
    if observed.val is Some(prior) {
      if revision == prior {
        return Ok(false)
      }
      if revision < prior {
        return Err(regression)
      }
    }
    read_snapshot(revision).map(value => {
      let (confirmed, cancelled) = value
      if !cancelled {
        observed.val = Some(confirmed)
      }
      cancelled
    })
  })
}

///|
/// Encode the existing cancelled Run outcome after the original owners confirm
/// quiescence, cleanup, effect settlement, and absence of a public commit.
pub fn prepare_client_cancelled_save_state(
  facts : ClientRunCancellationFacts,
  definition : @publication.PublicationContract,
  updated_at : String,
  declared_results : Array[String],
) -> Result[String?, @publication.RunStateIssue] {
  if !confirm_client_run_cancellation(facts) {
    return Ok(None)
  }
  match @publication.run_definition_run_id(definition) {
    Ok(run_id) =>
      @publication.issue_confirmed_cancelled_unpublished_run_state_wire(
        run_id, updated_at, declared_results, 65536, 8192, 64,
      ).map(wire => Some(wire))
    Err(_) => Err(@publication.InvalidRunId)
  }
}

///|
/// When the output has stopped but its original ledger still has unsettled
/// effects, publish the existing reconciliation state. Cancellation does
/// not turn the absence of an outcome into proof that nothing was sent.
pub fn prepare_client_save_cancellation_observation(
  facts : ClientRunCancellationFacts,
  definition : @publication.PublicationContract,
  updated_at : String,
  declared_results : Array[String],
) -> Result[String?, @publication.RunStateIssue] {
  if !facts.unresolved_effects {
    return prepare_client_cancelled_save_state(
      facts, definition, updated_at, declared_results,
    )
  }
  if !confirm_client_run_cancellation({
      ..facts,
      unresolved_effects: false,
      reconciliation_required: false,
    }) {
    return Ok(None)
  }
  match @publication.run_definition_run_id(definition) {
    Ok(run_id) =>
      @publication.issue_effect_free_unpublished_run_state_wire(
        run_id,
        updated_at,
        declared_results,
        true,
        false,
        65536,
        8192,
        64,
        execution_unknown=true,
      ).map(wire => Some(wire))
    Err(_) => Err(@publication.InvalidRunId)
  }
}
