///|
/// Project known, eligible placement estimates into the same serial chooser
/// as full graph assignments and acquisition offers. Stable placement keys
/// belong to the candidate inventory, never to the dispatch authority.
pub fn plan_placement_index(
  durations : ArrayView[Int64],
  keys : ArrayView[String],
) -> Int32 {
  if durations.length() != keys.length() {
    return -2
  }
  let seen : Map[String, Unit] = Map([])
  let estimates = []
  for index, value in durations {
    let key = keys[index]
    if value < 0L || key.is_empty() {
      return -2
    }
    if seen.contains(key) {
      return -3
    }
    seen[key] = ()
    estimates.push(@cost.Complete(value))
  }
  match
    @cost.choose_serial(estimates, None, estimates.length(), before=(
      left,
      right,
    ) => keys[left].lexical_compare(keys[right]) < 0) {
    Ok(EstimatedFastest(index, _)) => index
    Ok(NoCandidates) => -1
    _ => -2
  }
}

///|
/// Existing fixed rate for Native Resident compute.
pub const RESIDENT_NATIVE_COMPUTE_FIXED_MS : Int64 = 10L

///|
/// Provenance is supplied by the owner of the estimate. Unclassified
/// durations from existing callers keep their original representation.
#derive(Eq, Debug)
pub(all) enum SiteComputeEstimateOrigin {
  DefaultSiteComputeEstimate
  MeasuredSiteComputeEstimate
}

///|
/// Adapter-facing result codes for pure Site candidate planning. The codes are
/// not persistent protocol state; they keep environment wrappers from
/// reimplementing applicability and duration rules.
#derive(Eq, Debug)
pub(all) enum SiteCandidatePlanResult {
  SiteCandidateAccepted(Int64)
  SiteCandidateEstimated(Int64, SiteComputeEstimateOrigin)
  SiteCandidateMissingDuration
  SiteCandidateCapacityExceeded
  SiteCandidateTransferUnsupported
  SiteCandidateTransferProviderMissing
  SiteCandidateSourceRevoked
  SiteCandidateTransferEstimateMissing
  SiteCandidateInvalid
}

///|
/// Assess a placement from borrowed Host facts. Each distinct Transfer adds to
/// estimated duration and retained bytes. Sequential copies use only the
/// largest Transfer scratch reservation at a time.
pub fn plan_site_candidate_view(
  duration_milliseconds : Int64?,
  startup_milliseconds : Int64?,
  capacity_supported : Bool,
  accepts_site_transfer : Bool,
  transfer_provider_available : Bool,
  transfer_milliseconds : Int64?,
  transfer_required : ArrayView[Bool],
  shared_transfer : ArrayView[Bool],
  source_revoked : ArrayView[Bool],
  estimate_available : ArrayView[Bool],
  transfer_bytes : ArrayView[Int64],
  retained_bytes : ArrayView[Int64],
  execution_bytes : ArrayView[Int64],
  placement_capacity~ : (Int64, Int64, (Int64, Int64) -> Bool)? = None,
  compute_origin~ : SiteComputeEstimateOrigin? = None,
) -> SiteCandidatePlanResult {
  let length = transfer_required.length()
  if shared_transfer.length() != length ||
    source_revoked.length() != length ||
    estimate_available.length() != length ||
    transfer_bytes.length() != length ||
    retained_bytes.length() != length ||
    execution_bytes.length() != length {
    return SiteCandidateInvalid
  }
  let duration_milliseconds = if compute_origin
    is Some(DefaultSiteComputeEstimate) {
    Some(RESIDENT_NATIVE_COMPUTE_FIXED_MS)
  } else {
    duration_milliseconds
  }
  // Keep the first failure exposed by the existing adapter projection.
  let mut total = match
    add_site_candidate_duration(duration_milliseconds, startup_milliseconds) {
    Ok(duration) => duration
    Err(issue) => return issue
  }
  if !capacity_supported {
    return SiteCandidateCapacityExceeded
  }
  let (task_retained, task_execution) = match placement_capacity {
    Some((retained, execution, _)) => (retained, execution)
    None => (0L, 0L)
  }
  let mut retained = task_retained
  let mut transfer_execution_peak = 0L
  for index = 0; index < length; index = index + 1 {
    match
      check_site_candidate_transfer(
        transfer_required[index],
        shared_transfer[index],
        accepts_site_transfer,
        transfer_provider_available,
        source_revoked[index],
        estimate_available[index],
        transfer_bytes[index],
        retained_bytes[index],
        execution_bytes[index],
      ) {
      Ok(false) => ()
      Ok(true) => {
        if placement_capacity is Some(_) {
          if retained > 9223372036854775807L - retained_bytes[index] ||
            task_execution > 9223372036854775807L - execution_bytes[index] {
            return SiteCandidateCapacityExceeded
          }
          retained += retained_bytes[index]
          transfer_execution_peak = Int64::max(
            transfer_execution_peak,
            execution_bytes[index],
          )
        }
        match add_site_candidate_duration(Some(total), transfer_milliseconds) {
          Ok(duration) => total = duration
          Err(issue) => return issue
        }
      }
      Err(issue) => return issue
    }
  }
  if (retained != task_retained || transfer_execution_peak != 0L) &&
    placement_capacity is Some((_, _, supports)) &&
    !supports(retained, task_execution + transfer_execution_peak) {
    return SiteCandidateCapacityExceeded
  }
  match compute_origin {
    Some(origin) => SiteCandidateEstimated(total, origin)
    None => SiteCandidateAccepted(total)
  }
}

///|
/// Validate Transfer facts in projection order and identify a distinct charge.
fn check_site_candidate_transfer(
  required : Bool,
  shared : Bool,
  accepts_site_transfer : Bool,
  transfer_provider_available : Bool,
  source_revoked : Bool,
  estimate_available : Bool,
  transfer_bytes : Int64,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> Result[Bool, SiteCandidatePlanResult] {
  if !required {
    if shared ||
      source_revoked ||
      estimate_available ||
      transfer_bytes != 0L ||
      retained_bytes != 0L ||
      execution_bytes != 0L {
      return Err(SiteCandidateInvalid)
    }
  } else if !accepts_site_transfer {
    return Err(SiteCandidateTransferUnsupported)
  } else if !transfer_provider_available {
    return Err(SiteCandidateTransferProviderMissing)
  } else if source_revoked {
    return Err(SiteCandidateSourceRevoked)
  } else if !estimate_available {
    return Err(SiteCandidateTransferEstimateMissing)
  } else if transfer_bytes < 0L || retained_bytes < 0L || execution_bytes < 0L {
    return Err(SiteCandidateInvalid)
  }
  Ok(required && !shared)
}

///|
fn add_site_candidate_duration(
  current : Int64?,
  additional : Int64?,
) -> Result[Int64, SiteCandidatePlanResult] {
  guard current is Some(current) && additional is Some(additional) else {
    return Err(SiteCandidateMissingDuration)
  }
  if current < 0L ||
    additional < 0L ||
    current > 9223372036854775807L - additional {
    return Err(SiteCandidateInvalid)
  }
  Ok(current + additional)
}

///|
pub fn site_candidate_accepted_duration(
  result : SiteCandidatePlanResult,
) -> Int64? {
  match result {
    SiteCandidateAccepted(duration) | SiteCandidateEstimated(duration, _) =>
      Some(duration)
    _ => None
  }
}

///|
/// Stable projection consumed by environment adapters.
pub fn site_candidate_plan_projection(
  result : SiteCandidatePlanResult,
) -> (Int32, Int64) {
  match result {
    SiteCandidateAccepted(duration) | SiteCandidateEstimated(duration, _) =>
      (0, duration)
    SiteCandidateMissingDuration => (1, 0L)
    SiteCandidateCapacityExceeded => (2, 0L)
    SiteCandidateTransferUnsupported => (3, 0L)
    SiteCandidateTransferProviderMissing => (4, 0L)
    SiteCandidateSourceRevoked => (5, 0L)
    SiteCandidateTransferEstimateMissing => (6, 0L)
    SiteCandidateInvalid => (7, 0L)
  }
}
