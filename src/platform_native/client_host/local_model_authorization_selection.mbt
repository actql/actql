///|
/// Names of existing installation originals. The signing owner still
/// authenticates each selected key, its registration and its current Account.
pub(all) struct NativeLocalModelAuthorizationSelection {
  signing : Array[NativeLocalSigningInstallationSelection]
  issuer_file_name : String
  review_readers : Array[String]
  answering_authorities : Array[String]?
  limits : @host.ClientModelCheckpointLimits
}

///|
/// The admitted selection and its exact adopted configuration body.
pub struct NativeLocalModelAuthorizationOriginal {
  priv name : String
  priv body : Bytes
  priv selection : NativeLocalModelAuthorizationSelection
  priv separately_counted_files : Array[String]
}

///|
pub fn prepare_native_local_model_authorization_original(
  settings : LocalHostSettings,
  wire : String,
  funding : ((Int64, Int64) -> Bool)?,
) -> NativeLocalModelAuthorizationOriginal raise NativeLocalOperatorSettingsIssue {
  let (name, selection) = admit_native_local_model_authorization_original(
    settings, wire, funding,
  )
  {
    name,
    body: @utf8.encode(wire),
    selection,
    separately_counted_files: local_model_signing_configuration_files(
      settings, name, selection, funding,
    ),
  }
}

///|
// One explicit authorization and its four selected signing originals have
// separate slots. Shared installation roles still use their original slots.
fn local_model_signing_configuration_files(
  settings : LocalHostSettings,
  name : String,
  selection : NativeLocalModelAuthorizationSelection,
  funding : ((Int64, Int64) -> Bool)?,
) -> Array[String] raise NativeLocalOperatorSettingsIssue {
  guard selection.signing is [host, reviewer] &&
    host.reviewer_configuration_file is None &&
    reviewer.reviewer_configuration_file is Some(reviewer_file) else {
    return []
  }
  operator_settings_array_prepare(funding, 5)
  let files = [
    name,
    selection.issuer_file_name,
    host.key_configuration_file,
    reviewer_file,
    reviewer.key_configuration_file,
  ]
  for index, file in files {
    if file is ("host.json" | "runtime.json") ||
      file == settings.account_file ||
      Some(file) == settings.source_file ||
      Some(file) == settings.run_file ||
      Some(file) == settings.read_file ||
      Some(file) == settings.run_policy_profile_file ||
      Some(file) == settings.reviewer_file ||
      !settings.installation_files.contains(file) {
      return []
    }
    for prior in 0..<index {
      if files[prior] == file {
        return []
      }
    }
  }
  files
}

///|
pub fn NativeLocalModelAuthorizationOriginal::separately_counted_file_count(
  self : Self,
) -> Int32 {
  self.separately_counted_files.length()
}

///|
fn admit_native_local_model_authorization_original(
  settings : LocalHostSettings,
  wire : String,
  funding : ((Int64, Int64) -> Bool)?,
) -> (String, NativeLocalModelAuthorizationSelection) raise NativeLocalOperatorSettingsIssue {
  guard settings.model_authorization_file is Some(name) else {
    operator_settings_stop("LocalModelAuthorizationOriginalNotSelected")
  }
  let cursor = native_local_operator_settings_cursor(
    funding,
    wire,
    max_input_bytes=65536,
    max_nodes=8192,
  )
  let selection = admit_native_local_model_authorization_selection(
    cursor,
    settings.installation_files,
    funding~,
  )
  (name, selection)
}

///|
/// Borrow only the configured Model authorization original from this adopted
/// Operator's current Read. The answer still needs the original Reviewer,
/// Account and Checkpoint authorization.
pub fn NativeLocalJournalCapture::adopted_sdk_model_authorization_in_original_read(
  self : Self,
) -> Result[
  (LocalHostSettings, NativeLocalModelAuthorizationOriginal)?,
  NativeLocalAdoptionIssue,
] {
  guard self.retained_operator_settings() is Some((settings, _, _)) &&
    settings.model_authorization_file is Some(file) else {
    return Ok(None)
  }
  self
  .selected_configuration_in_original_read(file)
  .bind(body => {
    let text_bytes = body.length().to_int64() * 2L
    if !self.fund_saved_result_read_metadata(text_bytes, text_bytes) {
      return Err(ConfigurationLimit)
    }
    let wire = @utf8.decode(body) catch { _ => return Err(Encoding) }
    let funding = Some((retained, execution) => {
      self.fund_saved_result_read_metadata(retained, execution)
    })
    try {
      let (name, selection) = admit_native_local_model_authorization_original(
        settings, wire, funding,
      )
      Ok(
        Some(
          (
            settings,
            {
              name,
              body,
              selection,
              separately_counted_files: local_model_signing_configuration_files(
                settings, name, selection, funding,
              ),
            },
          ),
        ),
      )
    } catch {
      NativeLocalOperatorSettingsIssue(
        "LocalCommandPreparationLayoutUnavailable",
      ) => Err(ConfigurationLimit)
      NativeLocalOperatorSettingsIssue(_) => Err(CustodyLost)
    }
  })
}

///|
pub fn NativeLocalModelAuthorizationOriginal::selected_file(
  self : Self,
) -> (String, Bytes) {
  (self.name, self.body)
}

///|
pub fn NativeLocalModelAuthorizationOriginal::signing_installations(
  self : Self,
) -> Array[NativeLocalSigningInstallationSelection] {
  self.selection.signing
}

///|
pub(all) struct NativeLocalModelApproval {
  authorities : Array[@checkpoint.ReviewerAuthority]
  binding : @checkpoint.ResumeBinding
  limits : @host.ClientModelCheckpointLimits
}

///|
pub(all) enum NativeLocalModelApprovalIssue {
  ModelAuthorizationOriginalChanged
  ModelAuthorizationSourceBindingRequired
  ModelAuthorizationBindingUnavailable
  ModelAuthorizationAdoption(NativeLocalAdoptionIssue)
}

///|
/// Use the original Account, environment and registered answering authorities
/// of an installed source-free Run.
fn NativeLocalJournalCapture::source_free_model_approval_in_original_read(
  self : Self,
  settings : LocalHostSettings,
  original : NativeLocalModelAuthorizationOriginal,
  environment : @checked.CheckEnvironment,
) -> Result[NativeLocalModelApproval, NativeLocalModelApprovalIssue] {
  self.model_approval_on_selected_configuration(
    settings,
    original,
    environment,
    None,
  )
}

///|
/// Use the already checked SDK environment and the installed Model authority.
/// Bind the Source selected by this Read, including an adopted Project file
/// selection when an independent operator Source is also installed.
pub fn NativeLocalJournalCapture::adopted_sdk_model_submission_approval_in_original_read(
  self : Self,
  file : NativeLocalFileRun,
  source : NativeLocalModelSource?,
  environment : @checked.CheckEnvironment,
) -> Result[NativeLocalModelApproval, NativeLocalModelApprovalIssue] {
  file
  .model_approval_input(source, environment)
  .bind(pair => self.model_submission_approval_in_original_read(pair.0, pair.1))
  .bind(approval => {
    match approval {
      Some(value) => Ok(value)
      None => Err(ModelAuthorizationOriginalChanged)
    }
  })
}

///|
/// Use the compiler's retained provider, not the mere presence of Mock
/// declarations. Target-read recovery does not request a new Model approval.
pub fn NativeLocalJournalCapture::submitted_effect_model_approval_in_original_read(
  self : Self,
  environment : @checked.CheckEnvironment,
  first : NativeLocalEffectCompilation,
  selected : NativeRegisteredEffectInputs?,
  recovery : NativeLocalTargetReadRecovery?,
) -> Result[NativeLocalModelApproval?, NativeLocalModelApprovalIssue] {
  guard recovery is None &&
    selected is Some(inputs) &&
    !first._retained_models.is_empty() &&
    first._retained_models.all(selected => selected.provider is HttpModel(_)) else {
    return Ok(None)
  }
  guard physical_equal(inputs.prepared, first.materials.prepared) else {
    return Err(ModelAuthorizationOriginalChanged)
  }
  let sources = match self.opening {
    JournalAcquired(host) => host.session.source_originals
    _ => None
  }
  self
  .effect_input_positions(inputs, sources)
  .bind(selected => {
    let origin = selected.effect_origin(inputs.project_selection)
    self.model_submission_approval_in_original_read(
      origin.environment(environment, inputs.installed_environment),
      origin,
    )
  })
}

///|
fn NativeLocalJournalCapture::effect_input_positions(
  self : Self,
  inputs : NativeRegisteredEffectInputs,
  installed : NativeLocalInstalledSources?,
) -> Result[ModelApprovalSelection, NativeLocalModelApprovalIssue] {
  ordered_effect_approval_sources(inputs.ordered.length(), slot => {
    let (row, selected) = inputs.ordered[slot]
    guard inputs.direct is Some(direct) &&
      native_effect_input_occurrence(direct, slot) is Some(occurrence) else {
      return Err(ModelAuthorizationSourceBindingRequired)
    }
    let facts = occurrence.facts
    guard (match row {
      DeclaredFile(file) => file._retained_slot == slot
      ResidentQuery(query) =>
        query.slot == slot && query.source_ref == facts.source_ref
      SiteRows(row) => row.slot == slot && row.source_ref == facts.source_ref
    }) else {
      return Err(ModelAuthorizationSourceBindingRequired)
    }
    // A resolved row may have no operator document. Its slot and checked
    // reference still have to match before it can participate.
    if selected is NoInput {
      return Ok(selected)
    }
    guard installed is Some(sources) &&
      selected is Selected(index, source) &&
      sources.originals.get(index) is Some(current) &&
      current.original_configuration() == source.original_configuration() else {
      return Err(ModelAuthorizationSourceBindingRequired)
    }
    let (name, wire) = source.original_configuration()
    match self.selected_configuration_in_original_read(name) {
      Err(issue) => return Err(ModelAuthorizationAdoption(issue))
      Ok(current) if current != wire =>
        return Err(ModelAuthorizationOriginalChanged)
      Ok(_) => ()
    }
    Ok(selected)
  })
}

///|
fn NativeLocalJournalCapture::model_submission_approval_in_original_read(
  self : Self,
  environment : @checked.CheckEnvironment,
  origin : ModelApprovalOrigin,
) -> Result[NativeLocalModelApproval?, NativeLocalModelApprovalIssue] {
  self
  .adopted_sdk_model_authorization_in_original_read()
  .map_err(issue => ModelAuthorizationAdoption(issue))
  .bind(original => {
    guard original is Some((settings, authorization)) else { return Ok(None) }
    self
    .model_approval_for_input_in_original_read(
      settings, authorization, environment, origin,
    )
    .map(value => Some(value))
  })
}

///|
/// A Project row does not select an installed operator document. Only an
/// original Project policy can supply the independent Project selection.
fn ModelApprovalSelection::effect_origin(
  self : Self,
  project : String?,
) -> ModelApprovalOrigin {
  if project is Some(cid) {
    return ProjectModelSelection(cid)
  }
  match self {
    NoInput => WithoutInstallation
    Selected(_, _) | MissingOriginal => InstalledSelection(self)
  }
}

///|
priv enum ModelApprovalOrigin {
  ProjectModelSelection(String)
  InstalledSelection(ModelApprovalSelection)
  WithoutInstallation
}

///|
fn ModelApprovalOrigin::environment(
  self : Self,
  checked : @checked.CheckEnvironment,
  installed : @checked.CheckEnvironment?,
) -> @checked.CheckEnvironment {
  match self {
    InstalledSelection(_) => installed.unwrap_or(checked)
    ProjectModelSelection(_) | WithoutInstallation => checked
  }
}

///|
fn ModelApprovalOrigin::checked(
  self : Self,
  settings : LocalHostSettings,
) -> Result[Self, NativeLocalModelApprovalIssue] {
  if self is WithoutInstallation && settings.source_file is Some(_) {
    return Err(ModelAuthorizationSourceBindingRequired)
  }
  Ok(self)
}

///|
fn NativeLocalJournalCapture::model_approval_for_input_in_original_read(
  self : Self,
  settings : LocalHostSettings,
  authorization : NativeLocalModelAuthorizationOriginal,
  environment : @checked.CheckEnvironment,
  input : ModelApprovalOrigin,
) -> Result[NativeLocalModelApproval, NativeLocalModelApprovalIssue] {
  input
  .checked(settings)
  .bind(origin => {
    match origin {
      ProjectModelSelection(cid) =>
        self.project_file_model_approval_in_original_read(
          settings, authorization, environment, cid,
        )
      WithoutInstallation =>
        self.source_free_model_approval_in_original_read(
          settings, authorization, environment,
        )
      InstalledSelection(input) =>
        self.selected_source_model_approval_in_original_read(
          settings, authorization, environment, input,
        )
    }
  })
}

///|
/// An already selected Project read binds the current document, not the
/// settings of an independent declared File.
fn NativeLocalJournalCapture::project_file_model_approval_in_original_read(
  self : Self,
  settings : LocalHostSettings,
  original : NativeLocalModelAuthorizationOriginal,
  environment : @checked.CheckEnvironment,
  expected : String,
) -> Result[NativeLocalModelApproval, NativeLocalModelApprovalIssue] {
  self
  .current_model_project_selection(expected)
  .bind(selection => {
    self.model_approval_on_selected_configuration(
      settings,
      original,
      environment,
      None,
      project=Some(selection),
    )
  })
}

///|
fn NativeLocalJournalCapture::current_model_project_selection(
  self : Self,
  expected : String,
) -> Result[NativeLocalProjectSourceSelection, NativeLocalModelApprovalIssue] {
  self
  .project_source_selection_in_original_read()
  .map_err(issue => ModelAuthorizationAdoption(issue))
  .bind(value => {
    guard value is Some(selection) && selection.selection_cid == expected else {
      return Err(ModelAuthorizationAdoption(CustodyLost))
    }
    Ok(selection)
  })
}

///|
/// Rebind a saved Project Model to its current Project. Declared File metadata
/// can reproduce the Check Environment, but supplies no acquired Model rows.
fn NativeLocalJournalCapture::project_file_model_recovery_approval_in_original_read(
  self : Self,
  settings : LocalHostSettings,
  original : NativeLocalModelAuthorizationOriginal,
  expected : String,
  checker : () -> Result[
    (@checked.CheckEnvironment, NativeLocalInstalledSources?),
    NativeLocalModelApprovalIssue,
  ],
  prepare_environment : (
    NativeLocalProjectSourceSelection?,
    @checked.CheckEnvironment,
  ) -> Result[@checked.CheckEnvironment?, NativeLocalModelApprovalIssue],
) -> Result[NativeLocalModelApproval, NativeLocalModelApprovalIssue] {
  self
  .current_model_project_selection(expected)
  .bind(selection => checker().map(check => (selection, check)))
  .bind(original_check => {
    let (selection, (base, declared)) = original_check
    if native_project_directory_access(declared, Some(selection.connections))
      is DirectoryExcluded {
      return Err(ModelAuthorizationSourceBindingRequired)
    }
    let environment = match (settings.source_file, declared) {
      (None, None) => Ok(base)
      (Some(name), Some(sources)) if sources.model_positions_match(
          Some(settings),
        ) &&
        settings.source_configurations.get(0) == Some(name) =>
        self.with_model_declarations(sources, settings.principal, base, (
          environment,
          _,
        ) => Ok(environment))
      _ => Err(ModelAuthorizationSourceBindingRequired)
    }
    // A selected Project extends the registered submission Environment.
    // The adopted SDK checker already supplies the registered original.
    environment.bind(environment => {
      self
      .prepare_selected_project_file_check(
        selection,
        environment,
        settings.principal,
      )
      .map_err(_ => ModelAuthorizationBindingUnavailable)
      .bind(project => {
        let file = project.map(value => value.0)
        prepare_environment(Some(selection), file.unwrap_or(environment)).bind(http => {
          let checked = match (http, file) {
            (Some(checked), _) | (None, Some(checked)) => checked
            (None, None) => return Err(ModelAuthorizationSourceBindingRequired)
          }
          self.model_approval_on_selected_configuration(
            settings,
            original,
            checked,
            None,
            project=Some(selection),
          )
        })
      })
    })
  })
}

///|
/// Rebuild all adopted File declarations in their original order. The
/// temporary readers are returned even when the approval comparison fails.
fn[T] NativeLocalJournalCapture::with_model_declarations(
  self : Self,
  sources : NativeLocalInstalledSources,
  principal : String,
  base : @checked.CheckEnvironment,
  consume : (@checked.CheckEnvironment, NativeLocalDeclaredFileSources?) -> Result[
    T,
    NativeLocalModelApprovalIssue,
  ],
) -> Result[T, NativeLocalModelApprovalIssue] {
  NativeLocalFileRun::new()
  .prepare_installed_declarations(self, sources, principal, (retained, working) => {
    self.fund_saved_result_read_metadata(retained, working)
  })
  .map_err(issue => {
    match issue {
      Authority(cause) => ModelAuthorizationAdoption(cause)
      _ => ModelAuthorizationSourceBindingRequired
    }
  })
  .bind(selected => {
    guard selected is Some(file) else { return consume(base, None) }
    defer file.retire()
    file
    .prepare_check_environment(base)
    .map_err(_ => ModelAuthorizationSourceBindingRequired)
    .bind(environment => consume(environment, Some(file)))
  })
}

///|
priv enum ModelApprovalSelection {
  NoInput
  MissingOriginal
  Selected(Int32, NativeLocalSourceInstallation)
}

///|
/// A View is a loan from one adopted document. Check its exact contract and
/// original bytes, not the ordering of physical readers or the profile kind.
fn NativeLocalInstalledSources::input_position(
  self : Self,
  reference : String,
  cid : String,
  profile : NativeLocalSiteProfile?,
) -> (ModelApprovalSelection, NativeLocalResidentSourceBinding?) {
  let owner = match profile {
    Some(row) => {
      guard @rows.row_declaration_view(row.declaration, reference) is Some(view) &&
        view.view_cid == cid &&
        row.installation is Some(source) else {
        return (MissingOriginal, None)
      }
      Some(source.original_configuration())
    }
    None => None
  }
  let mut binding = None
  let position = self.unique_input_position(source => {
    match owner {
      Some(original) => source.original_configuration() == original
      None => {
        guard source.registered_engine() is Some(engine) &&
          installed_engine_binding(engine.settings.sources, reference, cid)
          is Some(selected) else {
          return false
        }
        binding = Some(selected)
        true
      }
    }
  })
  // An ambiguous document or sibling must never lend a partial match.
  (position, if position is Selected(_, _) { binding } else { None })
}

///|
/// Selection is unique across the whole inventory, including multiple
/// documents exposing the same kind of reader.
fn NativeLocalInstalledSources::unique_input_position(
  self : Self,
  matches : (NativeLocalSourceInstallation) -> Bool raise AmbiguousEngineBinding,
) -> ModelApprovalSelection {
  let mut selected = ModelApprovalSelection::NoInput
  for position, source in self.originals {
    let matched = matches(source) catch {
      DuplicateCheckedView => return MissingOriginal
    }
    if matched {
      guard selected is NoInput else { return MissingOriginal }
      selected = Selected(position, source)
    }
  }
  match selected {
    NoInput => MissingOriginal
    _ => selected
  }
}

///|
/// Keep the first participating document in adoption order. A missing
/// occurrence must never fall back to the primary or a sibling document.
fn ModelApprovalSelection::participating(self : Self, next : Self) -> Self {
  match (self, next) {
    (MissingOriginal, _) | (_, MissingOriginal) => MissingOriginal
    (NoInput, value) | (value, NoInput) => value
    (Selected(i, _), Selected(j, _)) => if i <= j { self } else { next }
  }
}

///|
fn ordered_effect_approval_sources(
  count : Int32,
  at : (Int32) -> Result[ModelApprovalSelection, NativeLocalModelApprovalIssue],
) -> Result[ModelApprovalSelection, NativeLocalModelApprovalIssue] {
  let mut selected = NoInput
  for slot in 0..<count {
    let input = match at(slot) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if input is MissingOriginal {
      return Err(ModelAuthorizationSourceBindingRequired)
    }
    selected = selected.participating(input)
  }
  Ok(selected)
}

///|
// Before the claim there is no physical Work. Use the same ordered direct
// occurrences as Effect preparation and check their adopted views in this Read.
fn checked_effect_approval_sources(
  prepared : @host.PreparedClientProgram,
  catalog : NativeLocalInputCatalog,
) -> Result[ModelApprovalSelection, NativeLocalModelApprovalIssue] {
  guard @host.select_client_direct_acquisition_occurrences(
      prepared,
      @host.client_standard_effect_computation_limits().effects.max_work,
    )
    is Ok(direct) else {
    return Err(ModelAuthorizationSourceBindingRequired)
  }
  ordered_effect_approval_sources(
    @host.client_direct_acquisition_occurrence_count(direct),
    slot => {
      guard native_effect_input_occurrence(direct, slot) is Some(input) else {
        return Err(ModelAuthorizationSourceBindingRequired)
      }
      let reference = input.facts.source_ref
      let cid = input.facts.source_contract_cid
      guard catalog.resolve(reference, cid) is Some({ position, .. }) else {
        return Err(ModelAuthorizationSourceBindingRequired)
      }
      Ok(position)
    },
  )
}

///|
/// The adopted configuration list has unique document names. An explicit
/// operator Read may precede loading that list; in that case a repeated
/// name cannot establish an original position from identical bytes alone.
fn NativeLocalInstalledSources::model_positions_match(
  self : Self,
  settings : LocalHostSettings?,
) -> Bool {
  if settings is Some(original) {
    guard original.source_configurations.length() == self.originals.length() else {
      return false
    }
    for index, source in self.originals {
      guard source.original_configuration().0 ==
        original.source_configurations[index] else {
        return false
      }
    }
  } else {
    for index, source in self.originals {
      let name = source.original_configuration().0
      for earlier in 0..<index {
        if self.originals[earlier].original_configuration().0 == name {
          return false
        }
      }
    }
  }
  true
}

///|
/// Keep installation order among participating originals. Effects without
/// a direct Model input keep their original installation binding.
fn NativeLocalInstalledSources::model_approval_configuration(
  self : Self,
  settings : LocalHostSettings,
  selected : ModelApprovalSelection,
) -> (String, Bytes)? {
  guard settings.source_file is Some(primary) &&
    self.model_positions_match(Some(settings)) &&
    settings.source_configurations.get(0) == Some(primary) else {
    return None
  }
  match selected {
    NoInput =>
      self.originals.get(0).map(source => source.original_configuration())
    MissingOriginal => None
    Selected(position, source) => {
      let original = source.original_configuration()
      guard self.originals.get(position) is Some(current) &&
        current.original_configuration() == original else {
        return None
      }
      Some(original)
    }
  }
}

///|
fn NativeLocalJournalCapture::selected_source_model_approval_in_original_read(
  self : Self,
  settings : LocalHostSettings,
  authorization : NativeLocalModelAuthorizationOriginal,
  environment : @checked.CheckEnvironment,
  selected : ModelApprovalSelection,
) -> Result[NativeLocalModelApproval, NativeLocalModelApprovalIssue] {
  guard self.opening is JournalAcquired(host) &&
    host.session.source_originals is Some(sources) &&
    sources.model_approval_configuration(settings, selected)
    is Some((name, body)) else {
    return Err(ModelAuthorizationSourceBindingRequired)
  }
  self
  .selected_configuration_in_original_read(name)
  .map_err(issue => ModelAuthorizationAdoption(issue))
  .bind(current => {
    guard current == body else { return Err(ModelAuthorizationOriginalChanged) }
    self.model_approval_on_selected_configuration(
      settings,
      authorization,
      environment,
      Some(body),
    )
  })
}

///|
fn NativeLocalJournalCapture::model_approval_on_selected_configuration(
  self : Self,
  settings : LocalHostSettings,
  original : NativeLocalModelAuthorizationOriginal,
  environment : @checked.CheckEnvironment,
  source_body : Bytes?,
  project~ : NativeLocalProjectSourceSelection? = None,
) -> Result[NativeLocalModelApproval, NativeLocalModelApprovalIssue] {
  guard settings.model_authorization_file == Some(original.name) else {
    return Err(ModelAuthorizationOriginalChanged)
  }
  match self.selected_configuration_in_original_read(original.name) {
    Ok(body) if body == original.body => ()
    Ok(_) => return Err(ModelAuthorizationOriginalChanged)
    Err(issue) => return Err(ModelAuthorizationAdoption(issue))
  }
  let selected = if project is Some(_) {
    source_body is None
  } else {
    (settings.source_file is None) == (source_body is None)
  }
  guard selected else { return Err(ModelAuthorizationSourceBindingRequired) }
  let account = match self.configuration_in_original_read() {
    Ok(account) => account
    Err(issue) => return Err(ModelAuthorizationAdoption(issue))
  }
  let scope = match
    self.authority_scope_cid_in_original_read(
      settings.principal,
      settings.connection,
    ) {
    Ok(scope) => scope
    Err(issue) => return Err(ModelAuthorizationAdoption(issue))
  }
  let (source_configuration_cid, realization_key) = match
    (project, source_body) {
    (Some(selection), _) =>
      (Some(selection.selection_cid), "project-file-values")
    (_, Some(body)) =>
      (Some("sha256:" + @sha.hex(body)), "declared-file-values")
    _ => (None, "source-free-values")
  }
  guard @host.client_checkpoint_installation_resume_binding({
      owner_principal: settings.principal,
      account_id: Some(account.account_id()),
      configuration_cid: Some(account.configuration_cid()),
      source_configuration_cid,
      effect_target: None,
      effect_targets: None,
      sources: None,
      site_key: "actql-remote-host",
      realization_key,
      environment_cid: @checked.checking_environment_cid(environment),
      authority_scope_cid: scope,
    })
    is Some(binding) else {
    return Err(ModelAuthorizationBindingUnavailable)
  }
  self
  .model_checkpoint_registrations_in_original_read()
  .map_err(issue => ModelAuthorizationAdoption(issue))
  .map(reviewers => {
    authorities: original.selection.answering_reviewers(reviewers),
    binding,
    limits: original.selection.limits,
  })
}

///|
/// The absent answer list uses the existing default of registered reviewer
/// IDs. An explicit list is independent of the review readers and restricts
/// which registered keys may be retained in the waiting authorization.
pub fn NativeLocalModelAuthorizationSelection::answering_reviewers(
  self : Self,
  reviewers : Array[@host.ClientCheckpointReviewerRegistration],
) -> Array[@checkpoint.ReviewerAuthority] {
  match self.answering_authorities {
    None => reviewers.map(reviewer => reviewer.authority)
    Some(answerers) =>
      reviewers.filter_map(reviewer => {
        if answerers.contains(reviewer.authority.reviewer_id) {
          Some(reviewer.authority)
        } else {
          None
        }
      })
  }
}

///|
fn local_model_authorization_configuration_file(
  fields : @decode.ObjectView,
  field : String,
  files : Array[String],
) -> String raise NativeLocalOperatorSettingsIssue {
  let file = local_settings_text(fields, field)
  if !files.contains(file) {
    operator_settings_stop("LocalModelAuthorizationOriginalNotSelected")
  }
  file
}

///|
fn local_model_authorization_labels(
  cursor : @decode.Cursor,
  funding : ((Int64, Int64) -> Bool)?,
) -> Array[String] raise NativeLocalOperatorSettingsIssue {
  let invalid = "InvalidLocalModelAuthorization"
  let count = @decode.array_length(cursor).unwrap_or_else(() => {
    operator_settings_stop(invalid)
  })
  operator_settings_array_prepare(funding, count)
  let entries = @decode.elements(cursor).unwrap_or_else(() => {
    operator_settings_stop(invalid)
  })
  let labels : Array[String] = []
  for entry in entries {
    guard @decode.text(entry) is Ok(label) &&
      !label.is_empty() &&
      !label.contains("\u{0}") else {
      operator_settings_stop(invalid)
    }
    labels.push(label)
  }
  labels
}

///|
/// Decode an explicitly selected authorization file. This reads neither
/// private key bytes nor an Account decision. The signing descriptors use the
/// existing bootstrap selection, with ModelInvocation fixed by this reader.
pub fn admit_native_local_model_authorization_selection(
  cursor : @decode.Cursor,
  installation_files : Array[String],
  funding~ : ((Int64, Int64) -> Bool)? = None,
) -> NativeLocalModelAuthorizationSelection raise NativeLocalOperatorSettingsIssue {
  let invalid = "InvalidLocalModelAuthorization"
  operator_settings_fields_prepare(funding)
  let root = native_local_operator_settings_object(
    funding,
    cursor,
    ["version", "native"],
    0,
    invalid,
  )
  guard local_settings_text(root, "version") == "actql-config/0.1" &&
    @decode.lookup(root, "native") is Some(native) else {
    operator_settings_stop(invalid)
  }
  let native = native_local_operator_settings_object(
    funding,
    native,
    ["model_authorization"],
    1,
    invalid,
  )
  guard @decode.lookup(native, "model_authorization") is Some(configured) else {
    operator_settings_stop(invalid)
  }
  let fields = native_local_operator_settings_object(
    funding,
    configured,
    [
      "reviewers", "host_key_file", "issuer_file", "review_readers", "answering_authorities",
      "checkpoint_ttl_ms", "max_review_bytes",
    ],
    2,
    invalid,
  )
  let host_key_file = local_model_authorization_configuration_file(
    fields, "host_key_file", installation_files,
  )
  let issuer_file_name = local_model_authorization_configuration_file(
    fields, "issuer_file", installation_files,
  )
  guard @decode.lookup(fields, "reviewers") is Some(reviewers) &&
    @decode.array_length(reviewers) is Some(count) &&
    count > 0 &&
    count < installation_files.length() else {
    operator_settings_stop(invalid)
  }
  operator_settings_array_prepare(funding, count + 1)
  let reviewers = @decode.elements(reviewers).unwrap_or_else(() => {
    operator_settings_stop(invalid)
  })
  let names_extent = @shape.key_admission_construction_extent(1, 2 * count + 2).unwrap_or_else(() => {
      operator_settings_stop(invalid)
    },
  )
  let names_work = operator_metadata_price(
    operator_metadata_units(
      names_extent.record_headers,
      names_extent.reference_slots,
      names_extent.scalar_words,
      0L,
    ),
  )
  fund_operator_settings(funding, 0L, names_work)
  let names = @shape.key_admission()
  guard @shape.admit_key(names, host_key_file) &&
    @shape.admit_key(names, issuer_file_name) else {
    operator_settings_stop(invalid)
  }
  let signing : Array[NativeLocalSigningInstallationSelection] = [
    {
      key_configuration_file: host_key_file,
      reviewer_configuration_file: None,
      checkpoint_kind: @checkpoint.ModelInvocation,
    },
  ]
  for reviewer in reviewers {
    let controls = operator_metadata_price(
      operator_metadata_units(9L, 21L, 7L, 0L),
    )
    fund_operator_settings(funding, controls, controls)
    let reviewer = native_local_operator_settings_object(
      funding,
      reviewer,
      ["reviewer_file", "signing_key_file"],
      4,
      invalid,
    )
    let reviewer_file = local_model_authorization_configuration_file(
      reviewer, "reviewer_file", installation_files,
    )
    let key_configuration_file = local_model_authorization_configuration_file(
      reviewer, "signing_key_file", installation_files,
    )
    guard @shape.admit_key(names, reviewer_file) &&
      @shape.admit_key(names, key_configuration_file) else {
      operator_settings_stop(invalid)
    }
    signing.push({
      key_configuration_file,
      reviewer_configuration_file: Some(reviewer_file),
      checkpoint_kind: @checkpoint.ModelInvocation,
    })
  }
  let read_limit = fn(
    field : String,
  ) -> Int64? raise NativeLocalOperatorSettingsIssue {
    match @decode.lookup(fields, field) {
      None => None
      Some(value) =>
        match @decode.safe_integer(value) {
          Ok(value) => Some(value)
          Err(_) => operator_settings_stop(invalid)
        }
    }
  }
  let ttl = read_limit("checkpoint_ttl_ms")
  let review_bytes = read_limit("max_review_bytes")
  let review_bytes = match review_bytes {
    None => None
    Some(bytes) if bytes >= 1L && bytes <= 2147483647L => Some(bytes.to_int())
    Some(_) => operator_settings_stop(invalid)
  }
  let limits = @host.client_model_checkpoint_limits(
    checkpoint_ttl_ms?=ttl,
    max_review_bytes?=review_bytes,
  ).unwrap_or_else(() => operator_settings_stop(invalid))
  let review_readers = match @decode.lookup(fields, "review_readers") {
    None => []
    Some(value) => local_model_authorization_labels(value, funding)
  }
  let answering_authorities = match
    @decode.lookup(fields, "answering_authorities") {
    None => None
    Some(value) => Some(local_model_authorization_labels(value, funding))
  }
  { signing, issuer_file_name, review_readers, answering_authorities, limits, }
}

///|
/// Project the registrations already selected by this Journal's scoped
/// bootstrap. These are public Checkpoint facts, never signing permission.
/// The answer path still restores its original key and evaluates the Account.
pub fn NativeLocalJournalCapture::model_checkpoint_registrations_in_original_read(
  self : Self,
) -> Result[
  Array[@host.ClientCheckpointReviewerRegistration],
  NativeLocalAdoptionIssue,
] {
  self.with_current_adoption_material_in_original_read((host, _, _) => {
    let registrations : Array[@host.ClientCheckpointReviewerRegistration] = []
    for signing in self.signing_installations {
      guard signing.checkpoint_kind is @checkpoint.ModelInvocation &&
        signing.reviewer_configuration_file is Some(name) else {
        continue
      }
      let bytes = match host.session.selected_configuration(name) {
        Ok(body) => body
        Err(issue) => return Err(issue)
      }
      let wire = @utf8.decode(bytes) catch { _ => return Err(Encoding) }
      guard admit_native_local_model_reviewer_selection(wire) is Ok(reviewer) &&
        reviewer.enabled else {
        return Err(CustodyLost)
      }
      registrations.push({
        authority: {
          key_id: reviewer.key_id,
          reviewer_id: reviewer.reviewer_id,
        },
        principal_id: reviewer.principal,
      })
    }
    if registrations.is_empty() {
      return Err(CustodyLost)
    }
    Ok(registrations)
  })
}
