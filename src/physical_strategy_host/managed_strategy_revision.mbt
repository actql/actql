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
pub fn strategy_managed_registration_key(
  revision : StrategyRevision,
  task : Int32,
) -> String? {
  strategy_registration(revision, task).map(
    @connector.capability_registration_selection_key,
  )
}

///|
/// Observes the original started attempt even after its execution closes.
pub fn captured_managed_task_strategy(
  run : CapturedDAG,
  task : Int32,
) -> StrategyRevision? {
  run.managed_strategy_revisions.get(task).bind(value => value)
}

///|
/// Internal evidence retains the exact acquisition for each residual.
pub struct CapturedSourceResidual {
  acquisition : Int32
  steps : ArrayView[@environment.SourcePushdownStepDecision]
}

///|
/// Attempt evidence identifies whether Compute starts or a verified Source
/// result already satisfies the checked task.
pub(all) enum CapturedExecutionDecision {
  ManagedCompute(StrategyRevision)
  ManagedComputeSourceResidual(
    StrategyRevision,
    ArrayView[CapturedSourceResidual],
  )
  OrderedSource(@query.CapturedSourcePushdown)
  QuerySource(String, QueryReceiptOperations)
  RestoredQuerySource(QueryReceiptOperations)
}

///|
pub(all) struct QueryReceiptOperations {
  filter : Int32
  select : Int32
}

///|
fn captured_query_receipt_decision(
  run : CapturedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
) -> Result[CapturedExecutionDecision, RunIssue] {
  guard run.graph.bound_source_decisions() is Ok(decisions) &&
    run.graph.task_source_decisions(task) is Ok(acquisitions) &&
    @graph.graph_task_original_index(run.graph, task) is Some(original) else {
    return Err(ForeignCapture)
  }
  let mut receipt = None
  for acquisition in acquisitions {
    guard decisions.at(acquisition) is Some(decision) else {
      return Err(ForeignCapture)
    }
    if decision.delivery is @graph.Completed(port, _) &&
      port.task == original &&
      decision.query_acquisition() is Some(query) {
      guard receipt is None &&
        @query.captured_query_receipt_operations(source, query)
        is Some((filter, select, registration)) &&
        port.target == @pipeline.Step(select) else {
        return Err(ForeignCapture)
      }
      let operations = { filter, select, }
      receipt = Some(
        match registration {
          Some(name) => QuerySource(name, operations)
          None => RestoredQuerySource(operations)
        },
      )
    }
  }
  match receipt {
    Some(decision) => Ok(decision)
    None => Err(ForeignCapture)
  }
}

///|
/// Restored Query inputs already occupy their original tasks. Check the
/// durable decisions before installing a recorder for any new work.
pub fn recheck_restored_query_decisions(
  run : CapturedDAG,
  record : (CapturedDAG, Int32, CapturedExecutionDecision) -> Result[
    Unit,
    RunIssue,
  ],
) -> Result[Unit, RunIssue] {
  for task, original in run.original_sources {
    if original is Some(source) &&
      @query.captured_query_source_step(
        source,
        @checked.source_identity(run.graph.program_value()),
        run.graph.owners_at(task).unwrap(),
      )
      is Some(_) {
      guard !run.stopped &&
        captured_query_receipt_decision(run, task, source)
        is Ok(RestoredQuerySource(operations)) else {
        return Err(ForeignCapture)
      }
      match record(run, task, RestoredQuerySource(operations)) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      guard !run.stopped &&
        captured_source_matches_checked_slot(run.graph, task, source) else {
        return Err(ForeignCapture)
      }
    }
  }
  Ok(())
}

///|
/// An existing Run owner installs its Journal write before issuing work.
/// Installation grants no task activation or resource backing.
pub fn install_managed_strategy_recorder(
  run : CapturedDAG,
  record : (CapturedDAG, Int32, CapturedExecutionDecision) -> Result[
    Unit,
    RunIssue,
  ],
) -> Result[Unit, RunIssue] {
  if run.stopped ||
    run.running is Some(_) ||
    run.record_managed_strategy is Some(_) ||
    run.managed_strategy_revisions.any(revision => revision is Some(_)) {
    return Err(NotReady)
  }
  for task, lifetime in run.lifetimes {
    if lifetime.source_order is Some(OrderedReceipt(_, source)) &&
      @query.captured_ordered_source_pushdown(source) is Some(decision) {
      match record(run, task, OrderedSource(decision)) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
  }
  run.record_managed_strategy = Some(record)
  Ok(())
}

///|
/// Use the original Run recorder for an already prepared physical choice.
pub fn record_captured_strategy_selection(
  run : CapturedDAG,
  task : Int32,
  revision : StrategyRevision,
) -> Result[Unit, RunIssue] {
  match run.record_managed_strategy {
    Some(record) =>
      record(run, task, managed_compute_decision(run, task, revision))
    None => Ok(())
  }
}

///|
fn managed_compute_decision(
  run : CapturedDAG,
  task : Int32,
  revision : StrategyRevision,
) -> CapturedExecutionDecision {
  guard run.lifetimes.get(task) is Some(lifetime) &&
    lifetime.source_order is Some(SourceResidual(decisions)) else {
    return ManagedCompute(revision)
  }
  ManagedComputeSourceResidual(revision, decisions[:])
}

///|
pub fn managed_strategy_recording_refused() -> RunIssue {
  Implementation(ManagedStrategyRecordingRefused)
}

///|
priv suberror ManagedStrategyRecordingIssue {
  ManagedStrategyRecordingRefused
}
