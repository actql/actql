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
) -> Result[
  (@checked.CheckEnvironment, @authorization.BootstrapProfile),
  NativeLocalAdoptionIssue,
] {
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
    let task = match
      self.current_original_mock_task(principal, borrow_installation(index)) {
      Ok(value) => value
      Err(issue) => return Err(issue)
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
  @environment.project_public_model_task_environment(base_wire, tasks, {
    ..limits,
    contracts: bounds.contracts,
    max_work: Int32::min(limits.max_work, bounds.max_work),
  })
  .map_err(_ => NativeLocalAdoptionIssue::CustodyLost)
  .bind(pair => self.admit_adopted_wire_text_in_original_read(pair.0, pair.1))
  .bind(wire => {
    before_admit()
    self.extend_adopted_checker_in_original_read(
      base,
      wire,
      admit_model_tasks=true,
    )
  })
  .map(environment => (environment, profile))
}

///|
fn NativeLocalJournalCapture::current_original_mock_task(
  self : Self,
  principal : String,
  original : @model.ModelMockInstallation?,
) -> Result[@environment.NormalizedPublicModelTask, NativeLocalAdoptionIssue] {
  guard original is Some(installation) &&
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
  Ok(task)
}

///|
/// Reuse only the checked base from this Project's installation and the same
/// Account profile. Each Model Task still requires its current infer grant.
pub fn NativeLocalJournalCapture::require_original_mock_environment_in_original_read(
  self : Self,
  retained_base : @checked.CheckEnvironment,
  candidate : @checked.CheckEnvironment,
  account_profile : @authorization.BootstrapProfile,
  principal : String,
  count : Int32,
  borrow_installation : (Int32) -> @model.ModelMockInstallation?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard original_mock_account_matches(
    self.configuration_in_original_read(),
    account_profile,
  ) else {
    return Err(ForeignAccount)
  }
  guard @checked.checking_environment_matches_retained_base(
    retained_base, candidate,
  ) else {
    return Err(CustodyLost)
  }
  for index in 0..<count {
    if self.current_original_mock_task(principal, borrow_installation(index))
      is Err(issue) {
      return Err(issue)
    }
  }
  Ok(())
}

///|
fn original_mock_account_matches(
  account : Result[
    @authorization.AdmittedAccountConfiguration,
    NativeLocalAdoptionIssue,
  ],
  expected : @authorization.BootstrapProfile,
) -> Bool {
  account is Ok(current) &&
  current.bootstrap_profile() == Some(expected) &&
  @authorization.is_known_local_mock_profile(expected)
}

///|
/// Select the checked Task, execution and provider already bound by the same
/// Project owner. Selection never constructs a replacement execution.
pub fn[Entry] select_original_mock_model_task(
  task : @environment.ModelTaskContract,
  profile : @environment.ModelMockProfile,
  originals : Array[Entry],
  declaration : (Entry) -> (
    @environment.PublicModelTaskDeclaration,
    @environment.NormalizedPublicModelTask?,
  ),
  material : (Entry) -> (
    @model.ModelMockInstallation,
    @environment.ModelExecutionContract,
    @model.AdmittedModelProvider,
  )?,
  account : Result[
    @authorization.AdmittedAccountConfiguration,
    NativeLocalAdoptionIssue,
  ],
  account_profile : @authorization.BootstrapProfile,
) -> Result[
  (@environment.ModelExecutionContract, NativeLocalEffectModelProvider),
  NativeClientMockModelIssue,
] {
  guard original_mock_account_matches(account, account_profile) &&
    @environment.select_public_mock_model_task(
      task, profile, originals, declaration,
    )
    is Some(original) &&
    material(original) is Some((installation, execution, admitted)) &&
    @model.original_model_mock_declaration(installation) is Ok(normalized) &&
    declaration(original).1 is Some(selected) &&
    physical_equal(normalized, selected) &&
    physical_equal(task, @environment.model_execution_task(execution)) &&
    @environment.model_mock_execution_matches(profile, normalized, execution) &&
    @model.admitted_model_provider_for(admitted, execution) is Some(provider) &&
    @model.original_model_mock_provider(installation) is Ok(owner) &&
    physical_equal(owner, provider) else {
    return Err(ForeignOriginal)
  }
  Ok((execution, MockModel(profile, provider)))
}

///|
pub enum NativeLocalMockExecutionPreparationIssue {
  Contract
  ForeignOriginal
  Task(@environment.ModelTaskIssue)
  Dependencies(@environment.ModelDependencyIssue)
  Provider(@model.ModelProviderAdmissionIssue)
}

///|
pub fn prepare_original_mock_model_execution(
  tasks : @environment.ModelTasks,
  declaration : @environment.PublicModelTaskDeclaration,
  profile : @environment.ModelMockProfile,
  normalized : @environment.NormalizedPublicModelTask,
  installation : @model.ModelMockInstallation,
  limits : @environment.ModelTaskLimits,
) -> Result[
  (@environment.ModelExecutionContract, @model.AdmittedModelProvider),
  NativeLocalMockExecutionPreparationIssue,
] {
  let task = match
    @environment.resolve_model_task(
      tasks,
      @environment.public_model_task_declaration_identity(declaration).0,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Task(issue))
  }
  let (wire, cid, retry, _, backoff, _) = match
    @environment.model_mock_execution_materials(profile, normalized, limits) {
    Ok(value) => value
    Err(issue) => return Err(Task(issue))
  }
  guard @environment.read_model_execution_contract(
      task,
      @utf8.encode(wire),
      cid,
      limits.bodies,
      limits.max_work,
    )
    is Ok(execution) else {
    return Err(Contract)
  }
  guard @environment.model_mock_execution_matches(
    profile, normalized, execution,
  ) else {
    return Err(ForeignOriginal)
  }
  let (_, _, prompt, _) = @environment.normalized_public_model_task_materials(
    normalized,
  )
  @model.read_original_model_mock_dependencies(
    installation,
    execution,
    Some(@utf8.encode(prompt)),
    Some(@utf8.encode(retry)),
    Some(@utf8.encode(backoff)),
    limits.bodies,
    limits.max_work,
  )
  .map_err(issue => {
    NativeLocalMockExecutionPreparationIssue::Dependencies(issue)
  })
  .bind(dependencies => {
    @model.admit_original_model_mock_provider(
      installation, execution, dependencies,
    )
    .map(admitted => (execution, admitted))
    .map_err(issue => Provider(issue))
  })
}
