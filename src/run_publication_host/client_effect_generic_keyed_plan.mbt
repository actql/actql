///|
fn prepare_client_generic_keyed_plan_barrier_input(
  fragments : ClientKeyedPlanFragmentInputs,
  max_work : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientKeyedPlanBarrierData, ClientInferPlanGraphIssue] {
  let acquisition = fragments.acquisition
  let selected = @acquisition.keyed_request_input(
    @acquisition.parameterized_keyed_request(
      @acquisition.keyed_join_request(acquisition.binding.join),
    ),
  )
  guard @environment.source_request_file_content(
      @acquisition.selected_contract(selected),
    )
    is Some(_) else {
    return Err(ForeignExecution)
  }
  prepare_client_keyed_plan_barrier_data(
    fragments, max_work, max_wire_bytes, max_nodes, max_depth,
  )
}
