///|
// The original Project's bounded documents, not an installed Host or grant.
// The existing command Read owns their physical lifetime. The profile's
// nominal self-reference must retire before that Read can acknowledge close.
priv struct LocalProjectMockDeclarations {
  _retained_project : LocalProjectConfiguration
  profile : @run_host.ClientProjectProfileSelection
  mut model_profile : @compiler_environment.ModelMockProfile?
  models : Array[LocalProjectMockModelOriginal]
  sources : Array[LocalProjectMockSourceDeclaration]
  mut sources_started : Bool
  mut writes_started : Bool
  mut write_runtime : @local_host.NativeLocalPackagedRuntime?
  mut write_capture : @local_host.NativeLocalJournalCapture?
  mut write_principal : String?
  mut _retained_write_manifest : @run_host.ClientNativeLocalRuntime?
  mut write_installations : Array[LocalProjectMockWriteInstallation]?
  mut file_sources : Array[LocalProjectMockFileSource]?
  mut source_environment : (
    @checked.CheckEnvironment,
    @checked.CheckEnvironment,
  )?
  mut publication : (
    @checked.CheckEnvironment,
    String,
    @source_publication.PreparedPublishedQueryEnvironment,
  )?
  mut model_started : Bool
  mut model_environment : (@checked.CheckEnvironment, @checked.CheckEnvironment)?
  mut model_failure : LocalProjectMockModelIssue?
  mut model_retire_index : Int
  mut closing : Bool
  mut retired : Bool
  _retained_connections : @run_host.ClientProjectConnections
  _retained_catalog : @run_host.ClientProjectCatalog
  _retained_registry : @run_host.ClientProjectModelRegistry?
  _retained_data_file : String
  _retained_tasks : Array[
    (
      @compiler_environment.PublicModelTaskDeclaration,
      @run_host.ClientProjectModelTaskSelection,
      String,
      String,
    ),
  ]
}

///|
fn LocalProjectMockDeclarations::retire(self : Self) -> Unit raise ClientStop {
  match self.retire_originals() {
    Ok(true) => ()
    Ok(false) => stop("LocalProjectMockCleanupPending")
    Err(_) => stop("LocalProjectMockCleanupPending")
  }
}

///|
fn local_project_required_declaration(
  project : LocalProjectConfiguration,
  path : String?,
) -> Result[String, @files.NativeBoundedTextFailure] raise ClientStop {
  match local_project_read_declaration(project, path) {
    Err(original) => Err(original)
    Ok(Some(wire)) => Ok(wire)
    Ok(None) => stop("InvalidProjectBindings")
  }
}

///|
// Read and select original DATA through the existing Common owners. Limits
// belong to the selected caller; parsing this input installs no Source, Model,
// reviewer, Account or capacity. The caller retains a successful result before
// fallible assembly and retires it before its original command Read closes.
fn local_project_read_mock_declarations(
  project : LocalProjectConfiguration,
  task_limits : @compiler_environment.ModelTaskLimits,
  include_models? : Bool = true,
) -> Result[LocalProjectMockDeclarations, @files.NativeBoundedTextFailure] raise ClientStop {
  if project.metadata.lock_file() is Some(_) {
    stop("LocalProjectBindingsUnavailable")
  }
  let profile = @run_host.select_client_project_profile(
    Some(project.metadata),
    project.profile,
    task_limits.max_work,
  ).unwrap_or_else(() => stop("InvalidProjectBindings"))
  let mut transferred = false
  defer (if !transferred {
    ignore(@run_host.retire_client_project_profile(profile))
  })
  guard profile.selected_profile() == Ok(Some("mock")) else {
    stop("LocalProjectBindingsUnavailable")
  }
  let connectors_wire = match
    local_project_required_declaration(
      project,
      project.metadata.connectors_file(),
    ) {
    Ok(value) => value
    Err(original) => return Err(original)
  }
  let connections = @run_host.admit_client_project_connections(connectors_wire).unwrap_or_else(() => {
      stop("InvalidProjectBindings")
    },
  )
  // Cold approved writes retain only the actual implementation declarations.
  // A missing Model original is explicit, never an invented empty registry or
  // a reconstructed Task/answer. Computation intake keeps its complete path.
  let registry_original = if include_models {
    let registry_path = project.metadata
      .model_tasks_file()
      .unwrap_or_else(() => stop("InvalidProjectBindings"))
    let registry_wire = match
      local_project_required_declaration(project, Some(registry_path)) {
      Ok(value) => value
      Err(original) => return Err(original)
    }
    let registry = @run_host.admit_client_project_model_registry(registry_wire).unwrap_or_else(() => {
        stop("InvalidProjectBindings")
      },
    )
    Some((registry_path, registry))
  } else {
    None
  }
  let catalog_path = profile
    .mock_catalog_file()
    .unwrap_or_else(() => stop("InvalidProjectBindings"))
  let catalog_wire = match
    local_project_required_declaration(project, catalog_path) {
    Ok(value) => value
    Err(original) => return Err(original)
  }
  let catalog = @run_host.admit_client_project_catalog(catalog_wire).unwrap_or_else(() => {
      stop("InvalidProjectBindings")
    },
  )
  let data_path = profile
    .mock_data_file()
    .unwrap_or_else(() => stop("InvalidProjectBindings"))
  let data_path = data_path.unwrap_or_else(() => stop("InvalidProjectBindings"))
  if data_path.has_suffix("/") {
    stop("InvalidProjectConfigurationPath")
  }
  // The Source payload is not Project declaration metadata. Retain only its
  // original locator; the same Request's admitted Source must open/read it
  // under its own checked payload bounds, currentness and physical custody.
  let data_file = local_project_absolute_path(project.directory, data_path)
  let tasks : Array[
    (
      @compiler_environment.PublicModelTaskDeclaration,
      @run_host.ClientProjectModelTaskSelection,
      String,
      String,
    ),
  ] = []
  if registry_original is Some((registry_path, registry)) {
    for index in 0..<registry.task_count() {
      let (name, task, selection) = match
        local_project_read_selected_model_task(
          project, registry_path, registry, index, task_limits,
        ) {
        Ok(value) => value
        Err(original) => return Err(original)
      }
      let mut answer_path = None
      for
        answer_index in 0..<profile
        .mock_answer_count()
        .unwrap_or_else(() => stop("InvalidProjectBindings")) {
        let (answer_task, path) = profile
          .mock_answer_at(answer_index)
          .unwrap_or_else(() => stop("InvalidProjectBindings"))
          .unwrap_or_else(() => stop("InvalidProjectBindings"))
        if answer_task == name {
          answer_path = Some(path)
        }
      }
      let original_answer_path = answer_path.unwrap_or_else(() => {
        stop("InvalidProjectBindings")
      })
      let answers = match
        local_project_required_declaration(project, Some(original_answer_path)) {
        Ok(value) => value
        Err(original) => return Err(original)
      }
      tasks.push((task, selection, answers, original_answer_path))
    }
    // Answer declarations without an original registered Task are not ignored.
    for
      index in 0..<profile
      .mock_answer_count()
      .unwrap_or_else(() => stop("InvalidProjectBindings")) {
      let (name, _) = profile
        .mock_answer_at(index)
        .unwrap_or_else(() => stop("InvalidProjectBindings"))
        .unwrap_or_else(() => stop("InvalidProjectBindings"))
      if !tasks.any(entry => {
          @compiler_environment.public_model_task_declaration_identity(entry.0).0 ==
          name
        }) {
        stop("InvalidProjectBindings")
      }
    }
  }
  let result = {
    _retained_project: project,
    profile,
    model_profile: None,
    models: [],
    sources: [],
    sources_started: false,
    writes_started: false,
    write_runtime: None,
    write_capture: None,
    write_principal: None,
    _retained_write_manifest: None,
    write_installations: None,
    file_sources: None,
    source_environment: None,
    publication: None,
    model_started: false,
    model_environment: None,
    model_failure: None,
    model_retire_index: 0,
    closing: false,
    retired: false,
    _retained_connections: connections,
    _retained_catalog: catalog,
    _retained_registry: registry_original.map(value => value.1),
    _retained_data_file: data_file,
    _retained_tasks: tasks,
  }
  transferred = true
  Ok(result)
}

///|
// Native Project document intake policy. This retains the existing 64 KiB
// Reader bound and Common Project parser geometry; it is not a Run capacity
// quote, Model execution limit or authority to install these declarations.
fn local_project_mock_task_limits() -> @compiler_environment.ModelTaskLimits {
  {
    bodies: {
      max_bytes: 65536,
      max_nodes: 4096,
      max_depth: 16,
      max_members: 4096,
    },
    contracts: { max_nodes: 4096, max_depth: 16, max_text_bytes: 65536, },
    max_work: 1000000,
  }
}

///|
// Retention records in the existing command Project, not another resource or
// Provider owner. Installations, typed answers and the profile retain their
// original Common retirement protocols and cannot be reconstructed by CID.
priv struct LocalProjectMockModelOriginal {
  declaration : @compiler_environment.PublicModelTaskDeclaration
  mut normalized : @compiler_environment.NormalizedPublicModelTask?
  mut answers : @model.ModelMockAnswers?
  mut installation : @model.ModelMockInstallation?
  mut execution : @compiler_environment.ModelExecutionContract?
  mut admitted : @model.AdmittedModelProvider?
}

///|
priv enum LocalProjectMockModelIssue {
  ForeignOriginal
  AlreadyPreparing
  OverlappingWritableCollections
  Environment
  Publication(@source_publication.PublicationIssue)
  Source(@row_host.RowHostIssue)
  Mapping(@row_host.RowMappingIssue)
  Runtime(@local_host.NativeLocalPackagedRuntimeIssue)
  WriteHost(@local_host.NativeLocalAdoptionIssue)
  WriteInstallation(@run_host.ClientEffectUpdateTargetIssue)
  Task(@compiler_environment.ModelTaskIssue)
  Answers(@model.ModelMockAnswerIssue)
  Installation(@model.ModelMockInstallationIssue)
  Dependencies(@compiler_environment.ModelDependencyIssue)
  Provider(@model.ModelProviderAdmissionIssue)
}

///|
fn LocalProjectMockDeclarations::prepare_models(
  self : Self,
  task_limits : @compiler_environment.ModelTaskLimits,
  answer_limits : @model.ModelMockAnswerLimits,
  now : () -> String,
) -> Result[Unit, LocalProjectMockModelIssue] {
  if self.closing ||
    self.retired ||
    !@run_host.client_project_profile_matches(
      self.profile,
      Some(self._retained_project.metadata),
      self._retained_project.profile,
    ) {
    return Err(ForeignOriginal)
  }
  if self.model_failure is Some(original) {
    return Err(original)
  }
  guard self._retained_registry is Some(registry) else {
    return Err(ForeignOriginal)
  }
  if self.model_started {
    return Err(AlreadyPreparing)
  }
  self.model_started = true
  let profile = match
    @compiler_environment.install_model_mock_profile(task_limits) {
    Ok(value) => value
    Err(issue) => {
      self.model_failure = Some(Task(issue))
      return Err(Task(issue))
    }
  }
  // Retain every nominal cycle BEFORE the next fallible construction.
  self.model_profile = Some(profile)
  for (task, selection, wire, answer_path) in self._retained_tasks {
    if @run_host.client_project_model_task_selection_for(
        selection, registry, task,
      )
      is None {
      self.model_failure = Some(ForeignOriginal)
      return Err(ForeignOriginal)
    }
    let entry : LocalProjectMockModelOriginal = {
      declaration: task,
      normalized: None,
      answers: None,
      installation: None,
      execution: None,
      admitted: None,
    }
    self.models.push(entry)
    let format = if answer_path.has_suffix(".json") { "json" } else { "yaml" }
    let answers = match
      @model.read_model_mock_answer_document(task, wire, format, answer_limits) {
      Ok(value) => value
      Err(issue) => {
        self.model_failure = Some(Answers(issue))
        return Err(Answers(issue))
      }
    }
    entry.answers = Some(answers)
    let normalized = match
      @compiler_environment.normalize_public_mock_model_task(
        task, profile, task_limits,
      ) {
      Ok(value) => value
      Err(issue) => {
        self.model_failure = Some(Task(issue))
        return Err(Task(issue))
      }
    }
    entry.normalized = Some(normalized)
    let installation = match
      @model.install_original_model_mock(
        profile,
        entry.declaration,
        entry.normalized.unwrap(),
        entry.answers.unwrap(),
        now,
      ) {
      Ok(value) => value
      Err(issue) => {
        self.model_failure = Some(Installation(issue))
        return Err(Installation(issue))
      }
    }
    entry.installation = Some(installation)
  }
  Ok(())
}

///|
fn LocalProjectMockDeclarations::retire_originals(
  self : Self,
) -> Result[Bool, LocalProjectMockModelIssue] {
  if self.retired {
    return Ok(true)
  }
  self.closing = true
  if self.file_sources is Some(sources) {
    for source in sources {
      source.retire()
    }
    self.file_sources = None
  }
  self.write_installations = None
  self._retained_write_manifest = None
  self.write_runtime = None
  self.write_capture = None
  self.write_principal = None
  self.publication = None
  self.model_environment = None
  self.source_environment = None
  while self.model_retire_index < self.models.length() {
    let entry = self.models[self.model_retire_index]
    // The admitted provider is immutable installation metadata, not a Run or
    // an Allow cache. Stop exposing it before the original child retirement;
    // a busy execution keeps the installation and its actual cleanup duties.
    entry.admitted = None
    if entry.installation is Some(original) {
      match @model.retire_original_model_mock(original) {
        Ok(true) => entry.installation = None
        Ok(false) => return Ok(false)
        Err(issue) => return Err(Installation(issue))
      }
    }
    if entry.answers is Some(original) {
      match @model.retire_model_mock_answers(original, entry.declaration) {
        Ok(_) => entry.answers = None
        Err(issue) => return Err(Answers(issue))
      }
    }
    entry.execution = None
    entry.normalized = None
    self.model_retire_index += 1
  }
  if self.model_profile is Some(original) {
    if !@compiler_environment.retire_model_mock_profile(original) {
      return Err(ForeignOriginal)
    }
    self.model_profile = None
  }
  if @run_host.retire_client_project_profile(self.profile) is Err(_) {
    return Err(ForeignOriginal)
  }
  self.retired = true
  Ok(true)
}

///|
fn local_project_mock_answer_limits() -> @model.ModelMockAnswerLimits {
  let limits = local_project_mock_task_limits()
  {
    document: limits.bodies,
    values: {
      max_nodes: limits.contracts.max_nodes,
      max_depth: limits.contracts.max_depth,
      max_text_bytes: limits.contracts.max_text_bytes,
    },
    max_entries: limits.bodies.max_members,
    max_work: limits.max_work,
  }
}

///|
// Reuse the existing Task projector and ordinary Native checker, retaining
// both exact original environments. This is immutable semantic DATA only;
// no Source, Model Scope, installed Host or permission is constructed here.
fn LocalProjectMockDeclarations::prepare_model_environment(
  self : Self,
  base : @checked.CheckEnvironment,
) -> Result[@checked.CheckEnvironment, LocalProjectMockModelIssue] {
  if self.closing || self.retired || !self.model_started {
    return Err(ForeignOriginal)
  }
  if self.model_failure is Some(issue) {
    return Err(issue)
  }
  if self.model_environment is Some((original, prepared)) {
    return if physical_equal(original, base) {
      Ok(prepared)
    } else {
      Err(ForeignOriginal)
    }
  }
  let tasks = []
  for entry in self.models {
    guard entry.normalized is Some(normalized) && entry.installation is Some(_) else {
      return Err(ForeignOriginal)
    }
    tasks.push(normalized)
  }
  let (wire, cid, _) = match
    @compiler_environment.project_public_model_task_environment(
      @checked.checking_environment_wire(base),
      tasks,
      local_project_mock_task_limits(),
    ) {
    Ok(value) => value
    Err(issue) => {
      self.model_failure = Some(Task(issue))
      return Err(Task(issue))
    }
  }
  let prepared = match local_admitted_check_environment(wire, cid) {
    Some(value) => value
    None => {
      self.model_failure = Some(Environment)
      return Err(Environment)
    }
  }
  // Retain the Environment before admitting any execution contract whose
  // original Task it owns. A later failure still retires this same Project.
  self.model_environment = Some((base, prepared))
  let selected = match @checked.checking_environment_model_tasks(prepared) {
    Some(value) => value
    None => {
      self.model_failure = Some(Environment)
      return Err(Environment)
    }
  }
  let limits = local_project_mock_task_limits()
  for entry in self.models {
    guard entry.normalized is Some(normalized) &&
      self.model_profile is Some(profile) else {
      self.model_failure = Some(ForeignOriginal)
      return Err(ForeignOriginal)
    }
    let task = match
      @compiler_environment.resolve_model_task(
        selected,
        @compiler_environment.public_model_task_declaration_identity(
          entry.declaration,
        ).0,
      ) {
      Ok(value) => value
      Err(issue) => {
        self.model_failure = Some(Task(issue))
        return Err(Task(issue))
      }
    }
    let (wire, cid, retry, _, backoff, _) = match
      @compiler_environment.model_mock_execution_materials(
        profile, normalized, limits,
      ) {
      Ok(value) => value
      Err(issue) => {
        self.model_failure = Some(Task(issue))
        return Err(Task(issue))
      }
    }
    let execution = match
      @compiler_environment.read_model_execution_contract(
        task,
        @utf8.encode(wire),
        cid,
        limits.bodies,
        limits.max_work,
      ) {
      Ok(value) => value
      Err(_) => {
        self.model_failure = Some(Environment)
        return Err(Environment)
      }
    }
    entry.execution = Some(execution)
    if !@compiler_environment.model_mock_execution_matches(
        profile, normalized, execution,
      ) {
      self.model_failure = Some(ForeignOriginal)
      return Err(ForeignOriginal)
    }
    // Consume the SAME prompt and policies already selected above. Retain the
    // admitted implementation once; a later Model caller must not regenerate
    // execution material, reparse dependencies or replace this installation.
    let prompt = @compiler_environment.normalized_public_model_task_materials(
      normalized,
    )
    let dependencies = match
      @model.read_original_model_mock_dependencies(
        entry.installation.unwrap(),
        execution,
        Some(@utf8.encode(prompt.2)),
        Some(@utf8.encode(retry)),
        Some(@utf8.encode(backoff)),
        limits.bodies,
        limits.max_work,
      ) {
      Ok(value) => value
      Err(issue) => {
        self.model_failure = Some(Dependencies(issue))
        return Err(Dependencies(issue))
      }
    }
    match
      @model.admit_original_model_mock_provider(
        entry.installation.unwrap(),
        execution,
        dependencies,
      ) {
      Ok(value) => entry.admitted = Some(value)
      Err(issue) => {
        self.model_failure = Some(Provider(issue))
        return Err(Provider(issue))
      }
    }
  }
  Ok(prepared)
}

///|
// The existing caller has already selected its captured configuration/Read.
// Keep those original bytes/current fences and supplement only the immutable
// Project Task inventory before the SAME Request's first semantic check.
fn local_command_project_environment(
  base : @checked.CheckEnvironment,
  capture : @local_host.NativeLocalJournalCapture?,
  settings : LocalHostSettings,
  lookup_runtime? : @local_host.NativeLocalPackagedRuntime? = None,
) -> @checked.CheckEnvironment raise ClientStop {
  guard command_preparation_invocation.val is Some(original) else {
    return base
  }
  if original.closing || original.closed {
    stop("LocalBusinessOriginalUnavailable")
  }
  let base = match original.declared_file_sources {
    None => base
    Some((sources, listings)) =>
      match
        local_project_file_check_environment(
          base,
          sources,
          local_file_source_lookup_policy(listings),
        ) {
        Ok(environment) => environment
        Err(issue) => {
          original.retain_primary(CommandProjectMock(issue))
          stop("InvalidLocalDeclaredFileSourceInstallation")
        }
      }
  }
  let base = if original.file_inputs is Some(files) {
    guard capture is Some(capture) else {
      stop("LocalProjectBindingsUnavailable")
    }
    original.prepare_project_file_check_environment(
      files,
      base,
      capture,
      settings.principal,
      lookup_runtime~,
    )
  } else {
    base
  }
  let environment = original.finish_project_environment(base, capture, settings)
  if original.file_inputs is Some(files) {
    guard capture is Some(capture) &&
      local_project_file_environment_owner_current(original, files) &&
      files.holds_journal(capture) &&
      original.runtime is Some(runtime) &&
      files.publication is None else {
      stop("LocalBusinessOriginalUnavailable")
    }
    let stores = original.bind_project_file_store_installations(
      files,
      capture,
      runtime,
      settings.principal,
    )
    let extent = local_host_metadata_price(
      local_host_metadata_units(2L, 5L, 0L, 0L),
    )
    local_host_metadata_prepare(extent, extent)
    if capture.check_current_in_original_read() is Err(issue) {
      original.retain_primary(CommandAdoption(issue))
      stop("LocalProjectBindingsUnavailable")
    }
    files.publication = Some({
      environment,
      runtime,
      principal: settings.principal,
      stores,
    })
  }
  environment
}

///|
fn LocalCommandPreparationOriginal::finish_project_environment(
  self : Self,
  base : @checked.CheckEnvironment,
  capture : @local_host.NativeLocalJournalCapture?,
  settings : LocalHostSettings,
) -> @checked.CheckEnvironment raise ClientStop {
  guard self.project is Some(project) else { return base }
  if project.portable_model is Some(model) {
    guard capture is Some(capture) else {
      stop("LocalProjectBindingsUnavailable")
    }
    return model.checked_environment(self, base, capture, settings)
  }
  guard project.mock_declarations is Some(mock) else { return base }
  let source = match mock.prepare_source_environment(base) {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandProjectMock(issue))
      stop("InvalidProjectBindings")
    }
  }
  match mock.prepare_model_environment(source) {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandProjectMock(issue))
      stop("InvalidProjectBindings")
    }
  }
}

///|
// Immutable implementation lookup only. Current Account/dispatch, original
// Model Scope, constructor funding and per-Run execution stay with their
// existing owners. Equal separately admitted execution DATA cannot select it.
fn LocalProjectMockDeclarations::model_provider(
  self : Self,
  execution : @compiler_environment.ModelExecutionContract,
) -> Result[@model.ModelProvider, LocalProjectMockModelIssue] {
  guard !self.closing &&
    !self.retired &&
    self.model_failure is None &&
    self.model_environment is Some(_) else {
    return Err(ForeignOriginal)
  }
  for entry in self.models {
    if entry.execution is Some(original) && physical_equal(original, execution) {
      guard entry.admitted is Some(admitted) &&
        @model.admitted_model_provider_for(admitted, execution)
        is Some(provider) else {
        return Err(ForeignOriginal)
      }
      return Ok(provider)
    }
  }
  Err(ForeignOriginal)
}

///|
// First-install subjects from the SAME admitted Project declarations. These
// bytes select no live backend, approval or grant. Only the existing excluded
// fresh Product initializer may persist the Common finite Account original.
fn LocalProjectMockDeclarations::account_subjects(
  self : Self,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Result[
  (@authorization.LocalMockAccountSubjects, Array[(String, String)]),
  LocalProjectMockModelIssue,
]? {
  guard !self.closing &&
    !self.retired &&
    self.model_failure is None &&
    self.sources_started &&
    self.model_started &&
    @run_host.client_project_profile_matches(
      self.profile,
      Some(self._retained_project.metadata),
      self._retained_project.profile,
    ) else {
    return Some(Err(ForeignOriginal))
  }
  let mut source_slots = 0L
  let mut target_slots = 0L
  for source in self.sources {
    source_slots += source._retained_declaration.views.length().to_int64()
    target_slots += source._retained_writes.length().to_int64()
  }
  let task_slots = self.models.length()
  let total_slots = source_slots + target_slots + task_slots.to_int64()
  guard total_slots <= 2147483647L &&
    @shape.reference_array_retained_extent(3L, total_slots) is Some(arrays) else {
    return None
  }
  // Exact backing slots are reserved before the three non-growing Arrays.
  // The Source/target tuples borrow declaration text. The returned subjects,
  // pair and tagged options occupy fixed carriers. Model material projection
  // may also have one transient three-field tuple.
  let retained : @authorization.AccountConfigurationConstructionUnits = {
    record_headers: arrays.record_headers + source_slots + target_slots + 5L,
    reference_slots: arrays.reference_slots +
    2L * (source_slots + target_slots) +
    13L,
    scalar_words: arrays.scalar_words + 3L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  guard prepare({
    retained,
    execution: {
      ..retained,
      record_headers: retained.record_headers + 1L,
      reference_slots: retained.reference_slots + 3L,
    },
  }) else {
    return None
  }
  let sources : Array[(String, String)] = Array(capacity=source_slots.to_int())
  let tasks : Array[String] = Array(capacity=task_slots)
  let targets : Array[(String, String)] = Array(capacity=target_slots.to_int())
  for source in self.sources {
    for view in source._retained_declaration.views {
      let subject = (source._retained_connection, view.resource)
      if !sources.contains(subject) {
        sources.push(subject)
      }
    }
    let previous_sources = targets.length()
    for write in source._retained_writes {
      let subject = (source._retained_connection, write.mapping.resource)
      let mut duplicate = false
      for index, existing in targets {
        if existing == subject {
          if index < previous_sources {
            return Some(Err(ForeignOriginal))
          }
          duplicate = true
          break
        }
      }
      if !duplicate {
        targets.push(subject)
      }
    }
  }
  for model in self.models {
    guard model.normalized is Some(normalized) && model.installation is Some(_) else {
      return Some(Err(ForeignOriginal))
    }
    let task = @compiler_environment.normalized_public_model_task_materials(
        normalized,
      ).1
    if !tasks.contains(task) {
      tasks.push(task)
    }
  }
  let subjects : @authorization.LocalMockAccountSubjects = {
    account_id: "local-cli",
    principal: "local-cli",
    control_connection: "local",
    sources,
    model_tasks: tasks,
    request_target: None,
    update_target: if targets.length() == 1 {
      Some(targets[0])
    } else {
      None
    },
    signing_key_resource: None,
  }
  Some(Ok((subjects, targets)))
}
