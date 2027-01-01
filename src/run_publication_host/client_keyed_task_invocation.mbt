///|
/// Count physical Source selections, not their separate authorization/egress/
/// resource obligations. Repeated keyed JOIN occurrences remain separate;
/// equal Source CIDs cannot hide an omitted or independently owned selection.
fn client_keyed_observation_covers_sources(
  owner : PreparedClientProgram,
  keyed : ClientKeyedAcquisition,
  requirement : @planning.QueryRequirement,
) -> Bool {
  if prepared_client_captured_prefix_count(owner) != 1 {
    return false
  }
  let query = @query.query_sequence_requirement(
    @planning.query_material_owner(
      @planning.query_requirement_material(requirement),
    ),
  )
  let direct_input = @acquisition.query_acquisition_source_index(query)
  let checked = @strategy.graph_program(owner.graph)
  let mut selections = 0
  let mut direct = 0
  let mut requests = 0
  for index in 0..<@checked.source_execution_count(checked) {
    let check = @checked.source_execution_at(checked, index).unwrap()
    let subject = @checked.source_execution_subject(check)
    match @checked.source_execution_kind(check) {
      @checked.HostCombination => selections += 1
      @checked.CarrierResponse =>
        if subject.request is @acquisition.Direct(_, _) {
          if subject.stage != keyed.binding.stage ||
            subject.input != direct_input {
            return false
          }
          direct += 1
        }
      @checked.KeyedRequest(_) => {
        if !physical_equal(check, keyed.check) {
          return false
        }
        requests += 1
      }
      _ => ()
    }
  }
  selections == 2 && direct == 1 && requests == 1
}

///|
/// The legacy single-observation issuer is complete only for one Direct
/// selection. A later keyed request cannot be discharged by its left prefix.
fn client_single_direct_observation_covers_sources(
  owner : PreparedClientProgram,
) -> Bool {
  client_direct_observations_cover_sources(owner, 1)
}

///|
fn client_direct_observations_cover_sources(
  owner : PreparedClientProgram,
  count : Int32,
) -> Bool {
  let checked = @strategy.graph_program(owner.graph)
  let mut selections = 0
  for index in 0..<@checked.source_execution_count(checked) {
    let check = @checked.source_execution_at(checked, index).unwrap()
    match @checked.source_execution_kind(check) {
      @checked.HostCombination => {
        if !(@checked.source_execution_subject(check).request
          is @acquisition.Direct(_, _)) {
          return false
        }
        selections += 1
      }
      @checked.KeyedRequest(_) => return false
      _ => ()
    }
  }
  selections == count
}
