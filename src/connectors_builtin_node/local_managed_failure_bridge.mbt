///|
/// Bounded Common-owned presentation only. A known code supplies no original
/// failure, authorization or proof; the existing failed-result projection is
/// still required before this text enters the terminal message.
#export_name("strategyModule_local_ManagedFailureExplanation")
pub fn local_managed_failure_explanation(cause : String) -> String? {
  @execution.row_failure_diagnostic_explanation(cause)
}

///|
#export_name("strategyModule_local_ManagedAdvanceCause")
pub fn local_managed_advance_cause(
  result : Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
) -> String? {
  match result {
    Err(issue) => @local_driver.local_managed_failure_cause(issue)
    _ => None
  }
}

///|
#export_name("strategyModule_local_ManagedAdvanceRowStep")
pub fn local_managed_advance_row_step(
  result : Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
) -> Int32 {
  match result {
    Err(issue) => @local_driver.local_managed_failure_row_step(issue)
    _ => -1
  }
}

///|
/// Diagnostic DATA from the original managed advance result only. Physical
/// memory, row/byte/workspace bounds and unclassified failures remain distinct.
#export_name("strategyModule_local_ManagedAdvanceControlWorkLimit")
pub fn local_managed_advance_control_work_limit(
  result : Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
) -> Int32? {
  match result {
    Err(issue) => @local_driver.local_managed_advance_control_work_limit(issue)
    _ => None
  }
}

///|
/// Project only this SAME original failed advance's typed Capture work cause.
pub fn local_managed_advance_capture_work(
  result : Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
) -> Array[Int32]? {
  match result {
    Err(issue) =>
      @local_driver.local_managed_advance_capture_work(issue).map(location => {
        [location.step, location.limit]
      })
    _ => None
  }
}

///|
#export_name("strategyModule_local_ManagedAdvanceResourceDimension")
pub fn local_managed_advance_resource_dimension(
  result : Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
) -> String? {
  match result {
    Err(issue) => @local_driver.local_managed_failure_resource_dimension(issue)
    _ => None
  }
}

///|
/// Same failed result only; amounts are diagnostic DATA, never capacity.
#export_name("strategyModule_local_ManagedAdvanceBudget")
pub fn local_managed_advance_budget(
  result : Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
) -> (String, Bool, Int64, Int64, Int64)? {
  match result {
    Err(issue) =>
      @local_driver.local_managed_failure_budget(issue).map(budget => {
        match budget {
          Memory(dimension, requested~, remaining~, limit~) =>
            (dimension.diagnostic_name(), true, requested, remaining, limit)
          CaptureWork(_, remaining~, limit~, ..) =>
            (
              "value_capture_work",
              false,
              remaining.to_int64() + 1L,
              remaining.to_int64(),
              limit.to_int64(),
            )
        }
      })
    _ => None
  }
}

///|
/// Only this original failed advance supplies its selected logical work DATA.
#export_name("strategyModule_local_ManagedAdvanceLogicalWorkPolicy")
pub fn local_managed_advance_logical_work_policy(
  result : Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
) -> (Int32, Int64, String)? {
  match result {
    Err(issue) => @local_driver.local_managed_advance_logical_work_policy(issue)
    _ => None
  }
}

///|
#export_name("strategyModule_local_ManagedAdvanceCaptureWork")
pub fn local_managed_advance_capture_work__js(
  js_arg_0 : Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
) -> FixedArray[Int32]? {
  let js_boundary_export_result = local_managed_advance_capture_work(js_arg_0)
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}
