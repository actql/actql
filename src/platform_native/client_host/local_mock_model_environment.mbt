///|
/// Project the exact Mock Task declarations lent by the current Project
/// installation into the existing Source environment. The original Journal
/// Read pays for construction and admits the result before query lowering.
pub fn NativeLocalJournalCapture::admit_mock_model_task_environment_in_original_read(
  self : Self,
  base : @checked.CheckEnvironment,
  principal : String,
  count : Int32,
  borrow_installation : (Int32) -> @model.ModelMockInstallation?,
  before_admit~ : () -> Unit = () => (),
) -> Result[@checked.CheckEnvironment, NativeLocalAdoptionIssue] {
  guard self.configuration_in_original_read() is Ok(account) &&
    account.bootstrap_profile() is Some(profile) &&
    @authorization.is_known_local_mock_profile(profile) else {
    return Err(ForeignAccount)
  }
  guard count >= 0 else { return Err(ConfigurationLimit) }
  let base_wire = @checked.checking_environment_wire(base)
  let (base_bytes, _, _) = @environment.emission_geometry(base_wire)
  let bounds = @host.client_local_model_task_limits()
  guard base_bytes <= bounds.bodies.max_bytes &&
    count <=
    bounds.bodies.max_members -
    @environment.member_count(base_wire, ModelTaskContracts) &&
    @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: count.to_int64(),
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(inventory) &&
    self.fund_saved_result_read_metadata(inventory, inventory) else {
    return Err(ConfigurationLimit)
  }
  let tasks = Array(capacity=count)
  for index in 0..<count {
    guard borrow_installation(index) is Some(installation) &&
      @model.original_model_mock_declaration(installation) is Ok(task) else {
      return Err(CustodyLost)
    }
    let (_, resource, _, _) = @environment.normalized_public_model_task_materials(
      task,
    )
    guard self.authorize_in_original_read({
        principal,
        connection: "mock",
        resource,
        operation: "infer",
      })
      is Ok(@authorization.Allow(_)) else {
      return Err(ForeignAccount)
    }
    tasks.push(task)
  }
  guard @host.client_project_model_environment_projection_inventory(
      base_wire, tasks,
    )
    is Some((limits, projection)) &&
    limits.bodies.max_bytes <= bounds.bodies.max_bytes &&
    limits.bodies.max_nodes <= bounds.bodies.max_nodes &&
    limits.bodies.max_depth <= bounds.bodies.max_depth &&
    @execution.preparation_representation_cost(projection) is Some(bytes) &&
    self.fund_saved_result_read_metadata(bytes, bytes) else {
    return Err(ConfigurationLimit)
  }
  let selected = @checked.checking_environment_profile_selection(base)
  @environment.project_public_model_task_environment(base_wire, tasks, {
    ..limits,
    contracts: bounds.contracts,
    max_work: Int32::min(limits.max_work, bounds.max_work),
  })
  .map_err(_ => NativeLocalAdoptionIssue::CustodyLost)
  .bind(pair => self.admit_adopted_wire_text_in_original_read(pair.0, pair.1))
  .bind(wire => {
    before_admit()
    self.admit_adopted_check_wire_in_original_read(
      wire,
      graph=selected.graph,
      calendar=selected.calendar_profile_cid is Some(_),
    )
  })
}
