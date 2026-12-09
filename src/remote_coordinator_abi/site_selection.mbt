///|
/// Pure common placement planning. Trusted Host owners provide current Site,
/// capacity and Transfer facts; this projection grants no execution or I/O.
#export_name("coordinatorPlanSiteCandidate")
pub fn coordinator_plan_site_candidate(
  duration : Int64?,
  startup : Int64?,
  capacity_supported : Bool,
  accepts_transfer : Bool,
  transfer_provider_available : Bool,
  transfer_duration : Int64?,
  transfer_required : FixedArray[Bool],
  shared_transfer : FixedArray[Bool],
  source_revoked : FixedArray[Bool],
  estimate_available : FixedArray[Bool],
  transfer_bytes : FixedArray[Int64],
  retained_bytes : FixedArray[Int64],
  execution_bytes : FixedArray[Int64],
) -> (Int32, Int64) {
  @strategy.site_candidate_plan_projection(
    @strategy.plan_site_candidate_view(
      duration,
      startup,
      capacity_supported,
      accepts_transfer,
      transfer_provider_available,
      transfer_duration,
      transfer_required.exact_view(),
      shared_transfer.exact_view(),
      source_revoked.exact_view(),
      estimate_available.exact_view(),
      transfer_bytes.exact_view(),
      retained_bytes.exact_view(),
      execution_bytes.exact_view(),
    ),
  )
}

///|
#export_name("coordinatorSelectSiteCandidate")
pub fn coordinator_select_site_candidate(
  durations : FixedArray[Int64],
  keys : FixedArray[String],
) -> Int32 {
  @strategy.plan_placement_index(durations.exact_view(), keys.exact_view())
}
