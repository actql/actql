///|
/// Pure canonical DATA projection. The original Host owner separately proves
/// complete cancellation, unpublished Results and its current retirement duty.
pub fn client_program_confirmed_cancelled_unpublished_run_state(
  run_id : String,
  updated_at : String,
  declared_results : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @publication.RunStateIssue] {
  @publication.issue_confirmed_cancelled_unpublished_run_state_wire(
    run_id, updated_at, declared_results, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramConfirmedCancelledUnpublishedRunState")
pub fn client_program_confirmed_cancelled_unpublished_run_state__js(
  js_arg_0 : String,
  js_arg_1 : String,
  js_arg_2 : FixedArray[String],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
) -> Result[String, @publication.RunStateIssue] {
  let js_boundary_export_result = client_program_confirmed_cancelled_unpublished_run_state(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
  )
  js_boundary_export_result
}
