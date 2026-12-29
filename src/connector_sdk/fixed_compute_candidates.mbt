///|
struct FixedComputeCandidate {
  request : FixedComputeRequest
  registration : CapabilityRegistration
  duration : @cost.DurationEstimate
  quantities : QueryQuantities
  numeric_reductions : Array[NumericReductionSupport]
}

///|
struct PreparedCompute[T] {
  candidate : FixedComputeCandidate
  payload : T
}

///|
struct FixedComputeChoice {
  candidate : FixedComputeCandidate
  reason : @cost.CostChoice
}

///|
pub enum FixedComputeSelection {
  Proposed(FixedComputeChoice)
  Deferred
  NoCandidates
}

///|
// Only the concrete proposal constructor depends on the request type.
// Registration, reduction metadata and the serial estimate share one budget.
fn[R, B] bind_fixed_proposal(
  registration : CapabilityRegistration,
  request : R,
  work_slots : Int32,
  estimates : Array[@cost.SerialEstimateLine],
  quantities : QueryQuantities,
  max_entries : Int32,
  numeric_reductions : Array[NumericReductionSupport],
  prepare : (R, @cost.DurationEstimate, Array[NumericReductionSupport]) -> B,
) -> Result[B, FixedComputeIssue] {
  if max_entries < 0 {
    return Err(InvalidLimits)
  }
  if !registration.owner.live {
    return Err(CapabilityClosed)
  }
  if !registration.description.fixed_compute {
    return Err(ComputeUnsupported)
  }
  if !valid_quantity(quantities.transfer_bytes) ||
    !valid_quantity(quantities.retained_bytes) ||
    !valid_quantity(quantities.money_units) {
    return Err(NegativeQuantity)
  }
  let reductions = match
    checked_numeric_reduction_supports(numeric_reductions, max_entries) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    @cost.assess_serial(
      work_slots,
      estimates,
      max_entries - reductions.length(),
    ) {
    Err(issue) => Err(Cost(issue))
    Ok(duration) => Ok(prepare(request, duration, reductions))
  }
}

///|
// Use the existing accessors for each opaque candidate. No second candidate
// array is materialized and the chosen value retains its original identity.
fn[R, C, S] choose_fixed_proposal(
  registry : CapabilityRegistry,
  request : R,
  candidates : Array[C],
  host_priority : Array[Int32]?,
  max_entries : Int32,
  request_of : (C) -> R,
  registration_of : (C) -> CapabilityRegistration,
  duration_of : (C) -> @cost.DurationEstimate,
  empty : S,
  deferred : S,
  propose : (C, @cost.CostChoice) -> S,
) -> Result[S, FixedComputeIssue] {
  if max_entries < 0 {
    return Err(InvalidLimits)
  }
  if candidates.length() > max_entries {
    return Err(PlanningLimit)
  }
  let durations = []
  for i, candidate in candidates {
    if !physical_equal(request_of(candidate), request) {
      return Err(ForeignRequest(i))
    }
    if !capability_registration_matches(registration_of(candidate), registry) {
      return Err(ForeignCapability(i))
    }
    durations.push(duration_of(candidate))
  }
  @cost.choose_serial(
    durations,
    host_priority,
    max_entries - candidates.length(),
  )
  .map_err(issue => FixedComputeIssue::Cost(issue))
  .map(reason => {
    match reason {
      NoCandidates => empty
      Deferred => deferred
      EstimatedFastest(index, _) | HostPreferred(index) =>
        propose(candidates[index], reason)
    }
  })
}

///|
/// Connector-author SDK: binds a typed private payload after common registration
/// and cost checks. This creates a proposal only, not start permission or output
/// evidence. The realization must still validate its payload against the request.
pub fn[T] bind_compute_candidate(
  registration : CapabilityRegistration,
  request : FixedComputeRequest,
  payload : T,
  work_slots : Int32,
  estimates : Array[@cost.SerialEstimateLine],
  quantities : QueryQuantities,
  max_entries : Int32,
  numeric_reductions~ : Array[NumericReductionSupport] = [],
) -> Result[PreparedCompute[T], FixedComputeIssue] {
  bind_fixed_proposal(
    registration,
    request,
    work_slots,
    estimates,
    quantities,
    max_entries,
    numeric_reductions,
    (request, duration, numeric_reductions) => {
      candidate: {
        request,
        registration,
        duration,
        quantities,
        numeric_reductions,
      },
      payload,
    },
  )
}

///|
pub fn fixed_compute_candidate_numeric_reduction_count(
  candidate : FixedComputeCandidate,
) -> Int32 {
  candidate.numeric_reductions.length()
}

///|
pub fn fixed_compute_candidate_numeric_reduction_at(
  candidate : FixedComputeCandidate,
  index : Int32,
) -> NumericReductionSupport? {
  candidate.numeric_reductions.get(index)
}

///|
pub fn[T] prepared_compute_candidate(
  value : PreparedCompute[T],
) -> FixedComputeCandidate {
  value.candidate
}

///|
pub fn[T] fixed_compute_choice_payload(
  choice : FixedComputeChoice,
  prepared : PreparedCompute[T],
) -> T? {
  if prepared.candidate.registration.owner.live &&
    physical_equal(choice.candidate, prepared.candidate) {
    Some(prepared.payload)
  } else {
    None
  }
}

///|
/// Pure candidate comparison. No input consumption, source access, reservation
/// or completion evidence. Unknown work stays unknown, including input transfer.
pub fn choose_fixed_compute_candidate(
  registry : CapabilityRegistry,
  request : FixedComputeRequest,
  candidates : Array[FixedComputeCandidate],
  host_priority : Array[Int32]?,
  max_entries : Int32,
) -> Result[FixedComputeSelection, FixedComputeIssue] {
  choose_fixed_proposal(
    registry,
    request,
    candidates,
    host_priority,
    max_entries,
    fixed_compute_candidate_request,
    fixed_compute_candidate_registration,
    fixed_compute_candidate_duration,
    FixedComputeSelection::NoCandidates,
    FixedComputeSelection::Deferred,
    (candidate, reason) => {
      FixedComputeSelection::Proposed({ candidate, reason, })
    },
  )
}

///|
pub fn fixed_compute_choice_reason(
  choice : FixedComputeChoice,
) -> @cost.CostChoice {
  choice.reason
}

///|
pub fn fixed_compute_candidate_duration(
  candidate : FixedComputeCandidate,
) -> @cost.DurationEstimate {
  candidate.duration
}

///|
/// Returns the exact owned request; never reconstructs it from equal content.
pub fn fixed_compute_candidate_request(
  candidate : FixedComputeCandidate,
) -> FixedComputeRequest {
  candidate.request
}

///|
pub fn fixed_compute_candidate_registration(
  candidate : FixedComputeCandidate,
) -> CapabilityRegistration {
  candidate.registration
}

///|
pub fn fixed_compute_candidate_quantities(
  candidate : FixedComputeCandidate,
) -> QueryQuantities {
  candidate.quantities
}
