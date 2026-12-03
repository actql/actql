///|
/// Typed provider payload retained outside the common comparison interface.
/// Only this exact preparation can resolve a proposed choice to its payload.
/// The requirement type preserves its original checked acquisition profile;
/// a keyed request must not be reconstructed as a Direct query to enter here.
struct PreparedAcquisition[Q, T] {
  candidate : AcquisitionCandidate[Q]
  payload : T
}

///|
struct AcquisitionCandidate[Q] {
  requirement : Q
  registration : @connector.CapabilityRegistration
  duration : @cost.DurationEstimate
  quantities : @connector.QueryQuantities
}

///|
struct AcquisitionChoice[Q] {
  candidate : AcquisitionCandidate[Q]
  reason : @cost.CostChoice
}

///|
pub enum AcquisitionSelection[Q] {
  Proposed(AcquisitionChoice[Q])
  Deferred
  NoCandidates
}

///|
pub fn[Q, T] bind_acquisition_candidate(
  registration : @connector.CapabilityRegistration,
  requirement : Q,
  payload : T,
  duration : @cost.DurationEstimate,
  quantities : @connector.QueryQuantities,
) -> Result[PreparedAcquisition[Q, T], QueryPlanningIssue] {
  if duration is @cost.Complete(value) && value < 0L {
    return Err(NegativeQuantity)
  }
  if !@connector.valid_quantity(quantities.transfer_bytes) ||
    !@connector.valid_quantity(quantities.retained_bytes) ||
    !@connector.valid_quantity(quantities.money_units) {
    return Err(NegativeQuantity)
  }
  if !@connector.capability_registration_available(registration) {
    return Err(CapabilityClosed)
  }
  if !@connector.capability_description(registration).acquisition {
    return Err(AcquisitionUnsupported)
  }
  Ok({
    candidate: { requirement, registration, duration, quantities, },
    payload,
  })
}

///|
pub fn[Q, T] prepared_acquisition_candidate(
  prepared : PreparedAcquisition[Q, T],
) -> AcquisitionCandidate[Q] {
  prepared.candidate
}

///|
/// Typed dispatch recovery, not I/O authority. Equal payloads or registrations
/// cannot substitute for the exact candidate selected by the common planner.
pub fn[Q, T] acquisition_choice_payload(
  choice : AcquisitionChoice[Q],
  prepared : PreparedAcquisition[Q, T],
) -> T? {
  if @connector.capability_registration_available(
      prepared.candidate.registration,
    ) &&
    physical_equal(choice.candidate, prepared.candidate) {
    Some(prepared.payload)
  } else {
    None
  }
}

///|
/// Cost proposal only: source authorization, execution, retention and capture
/// remain pending. No I/O or fallback is performed. All candidates belong to
/// the exact same requirement, not just an equal canonical CID.
pub fn[Q] choose_acquisition_candidate(
  registry : @connector.CapabilityRegistry,
  requirement : Q,
  candidates : Array[AcquisitionCandidate[Q]],
  host_priority : Array[Int32]?,
  max_entries : Int32,
) -> Result[AcquisitionSelection[Q], QueryPlanningIssue] {
  if max_entries < 0 {
    return Err(InvalidLimits)
  }
  if candidates.length() > max_entries {
    return Err(PlanningLimit)
  }
  let durations = []
  for i in 0..<candidates.length() {
    if !physical_equal(candidates[i].requirement, requirement) {
      return Err(ForeignQuery(i))
    }
    if !@connector.capability_registration_matches(
        candidates[i].registration,
        registry,
      ) {
      return Err(ForeignCapability(i))
    }
    durations.push(candidates[i].duration)
  }
  @cost.choose_serial(
    durations,
    host_priority,
    max_entries - candidates.length(),
  )
  .map_err(issue => QueryPlanningIssue::Cost(issue))
  .map(reason => {
    match reason {
      NoCandidates => NoCandidates
      Deferred => Deferred
      EstimatedFastest(index, _) | HostPreferred(index) =>
        Proposed({ candidate: candidates[index], reason, })
    }
  })
}

///|
pub fn[Q] acquisition_choice_candidate(
  choice : AcquisitionChoice[Q],
) -> AcquisitionCandidate[Q] {
  choice.candidate
}

///|
pub fn[Q] acquisition_choice_reason(
  choice : AcquisitionChoice[Q],
) -> @cost.CostChoice {
  choice.reason
}

///|
pub fn[Q] acquisition_candidate_registration(
  candidate : AcquisitionCandidate[Q],
) -> @connector.CapabilityRegistration {
  candidate.registration
}

///|
pub fn[Q] acquisition_candidate_duration(
  candidate : AcquisitionCandidate[Q],
) -> @cost.DurationEstimate {
  candidate.duration
}

///|
pub fn[Q] acquisition_candidate_quantities(
  candidate : AcquisitionCandidate[Q],
) -> @connector.QueryQuantities {
  candidate.quantities
}
