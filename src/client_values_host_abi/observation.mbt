///|
/// Optional observation custody, separate from Run admission and completion.
#export_name("clientValuesHostObservationScope")
pub fn client_values_host_observation_scope(
  workspace : String,
  authority : String,
  destination_revision : String,
  disclosure_revision : String,
  customer : Bool,
) -> @observation.ObservationScope? {
  @observation.admit_observation_scope(
    workspace,
    authority,
    destination_revision,
    disclosure_revision,
    if customer {
      @observation.CustomerTelemetry
    } else {
      @observation.ServiceOperations
    },
  )
}

///|
#export_name("clientValuesHostObservationScopeKey")
pub fn client_values_host_observation_scope_key(
  scope : @observation.ObservationScope,
) -> String {
  @observation.observation_scope_key(scope)
}

///|
pub fn client_values_host_observation_budget(
  scope : @observation.ObservationScope,
  request_key : String,
  max_records : Int32,
  max_bytes : Int32,
  fresh_request : Bool,
  saved_scope_key : String?,
  saved_request_key : String,
  saved_max_records : Int32,
  saved_max_bytes : Int32,
  saved_records : Int32,
  saved_bytes : Int32,
  saved_fact_hashes : Array[String],
) -> Result[@observation.ObservationBudget, @observation.ObservationIssue] {
  let saved = saved_scope_key.map(scope_key => @observation.ObservationBudgetSnapshot::{
    scope_key,
    request_key: saved_request_key,
    max_records: saved_max_records,
    max_bytes: saved_max_bytes,
    records: saved_records,
    bytes: saved_bytes,
    fact_hashes: saved_fact_hashes,
  })
  @observation.open_observation_budget(
    scope, request_key, max_records, max_bytes, fresh_request, saved,
  )
}

///|
#export_name("clientValuesHostChargeObservation")
pub fn client_values_host_charge_observation(
  budget : @observation.ObservationBudget,
  scope : @observation.ObservationScope,
  request_key : String,
  fact : String?,
  record_bytes : Int32,
) -> Result[Bool, @observation.ObservationIssue] {
  @observation.charge_observation(
    budget, scope, request_key, fact, record_bytes,
  ).map(charge => charge == @observation.ObservationCharged)
}

///|
pub fn client_values_host_observation_budget_snapshot(
  budget : @observation.ObservationBudget,
) -> (String, String, Int32, Int32, Int32, Int32, Array[String]) {
  let saved = @observation.observation_budget_snapshot(budget)
  (
    saved.scope_key,
    saved.request_key,
    saved.max_records,
    saved.max_bytes,
    saved.records,
    saved.bytes,
    saved.fact_hashes,
  )
}

///|
#export_name("clientValuesHostObservationBudget")
pub fn client_values_host_observation_budget__js(
  js_arg_0 : @observation.ObservationScope,
  js_arg_1 : String,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Bool,
  js_arg_5 : String?,
  js_arg_6 : String,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : FixedArray[String],
) -> Result[@observation.ObservationBudget, @observation.ObservationIssue] {
  let js_boundary_export_result = client_values_host_observation_budget(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    Array::from_fixed_array(js_arg_11),
  )
  js_boundary_export_result
}

///|
#export_name("clientValuesHostObservationBudgetSnapshot")
pub fn client_values_host_observation_budget_snapshot__js(
  js_arg_0 : @observation.ObservationBudget,
) -> (String, String, Int32, Int32, Int32, Int32, FixedArray[String]) {
  let js_boundary_export_result = client_values_host_observation_budget_snapshot(
    js_arg_0,
  )
  let (
    js_boundary_field_0,
    js_boundary_field_1,
    js_boundary_field_2,
    js_boundary_field_3,
    js_boundary_field_4,
    js_boundary_field_5,
    js_boundary_field_6,
  ) = js_boundary_export_result
  (
    js_boundary_field_0,
    js_boundary_field_1,
    js_boundary_field_2,
    js_boundary_field_3,
    js_boundary_field_4,
    js_boundary_field_5,
    FixedArray::from_array(js_boundary_field_6[:]),
  )
}
