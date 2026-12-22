///|
/// Fund a target-only registered HTTP recipe with the same row, receive,
/// grant and saved-control constructors as the described HTTP recipe.
#export_name("clientProgramInstalledTargetOnlyRecipeCapacities")
pub fn client_program_installed_target_only_recipe_capacities(
  request : @execution.ExecutionCapacity,
  target : @execution.ExecutionCapacity,
  reply : @execution.ExecutionCapacity,
  cold : @execution.ExecutionCapacity,
  limits : FixedArray[Int32],
  identity_units : Int64,
  host_input_bytes : Int32,
) -> Result[
  FixedArray[@execution.ExecutionCapacity],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  guard limits.length() == 17 else { return Err(Unsupported) }
  let zero = @execution.execution_capacity(0L, 0L).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(cold)
  let work = @execution.execution_capacity_execution_bytes(cold) - retained
  let cold_fixed = @execution.execution_capacity(0L, work).unwrap()
  let cold_row = @execution.execution_capacity(retained, retained).unwrap()
  @client_local_host.installed_described_effect_recipe_capacities(
    Some([
      (request, None, None),
      (target, None, None),
      (reply, None, None),
      (zero, None, None),
    ]),
    Some(
      if host_input_bytes == 0 {
        [zero, zero, zero]
      } else {
        [cold_fixed, cold_row, zero]
      },
    ),
    limits[0],
    limits[1],
    limits[2],
    limits[3],
    limits[4],
    limits[5],
    limits[6],
    limits[7],
    true,
    limits[8],
    limits[9],
    // The existing zero-Describe composer still validates these bounds.
    limits[8],
    limits[9],
    limits[10],
    limits[11],
    limits[12],
    limits[13],
    limits[14],
    limits[15],
    identity_units,
    response_read_quantum=limits[16],
    host_input_bytes=if host_input_bytes < 0 {
      None
    } else {
      Some(host_input_bytes)
    },
    metadata_on_child=true,
    metadata_occurrences=0,
    target_on_child=true,
    cold_includes_request=true,
  ).map(capacities => FixedArray::from_array(capacities))
}
