///|
/// The cost choice was made for an exact prepared candidate. Its estimates
/// describe the attempt without supplying authority or reserved capacity.
pub(all) struct ManagedStrategyEstimate {
  position : Int32
  estimated_fastest : Bool
  resource_peaks : @cost.TaskResourcePeaks?
  exclusions : Array[ManagedStrategyExclusion]
}

///|
pub(all) enum ManagedStrategyExclusionReason {
  Unsupported
  FixedRegistration
}

///|
pub(all) struct ManagedStrategyExclusion {
  registration : String
  reason : ManagedStrategyExclusionReason
}

///|
fn[T] capture_started_managed_strategy(
  run : CapturedDAG,
  task : Int32,
  candidate : @connector.ManagedFixedComputeCandidate[T],
  capacity : PhysicalEnvelope,
  before : @resources.LedgerUsage,
  estimate : ManagedStrategyEstimate,
) -> StrategyRevision {
  let duration = @connector.managed_fixed_compute_candidate_duration(candidate)
  {
    number: run.revisions,
    generation: run.generation,
    choices: [],
    managed_exclusions: estimate.exclusions,
    managed_offer: Some({
      owner: run.offer_owner,
      task,
      registration: @connector.managed_fixed_compute_candidate_registration(
        candidate,
      ),
      duration,
      capacity,
      resource_peaks: estimate.resource_peaks,
      work_slots: 0,
      lines: [],
      resident: None,
      resident_output_bytes: 0L,
    }),
    assessment: {
      position: estimate.position,
      duration,
      rejection: None,
      transfer_bytes: capacity.transfer_bytes,
      retained_bytes: capacity.retained_bytes,
      execution_bytes: capacity.execution_bytes,
    },
    before,
    search_complete: true,
    estimated_fastest: estimate.estimated_fastest,
    selection_source: if estimate.estimated_fastest {
      OfflineLatency
    } else {
      HostProposal
    },
  }
}

///|
pub fn strategy_managed_exclusions(
  revision : StrategyRevision,
) -> Array[ManagedStrategyExclusion] {
  revision.managed_exclusions.copy()
}

///|
/// Observes the original started attempt even after its execution closes.
pub fn captured_managed_task_strategy(
  run : CapturedDAG,
  task : Int32,
) -> StrategyRevision? {
  run.managed_strategy_revisions.get(task).bind(value => value)
}
