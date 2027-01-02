///|
type LocalHostSettings = @local_host.LocalHostSettings

///|
type LocalModelHttpInstallationSettings = @local_host.LocalModelHttpInstallationSettings

///|
fn local_host_settings(
  text : String,
  configuration_name~ : String = "config.json",
) -> LocalHostSettings raise ClientStop {
  native_timing_count(27)
  let cursor = local_host_settings_cursor(text)
  local_host_settings_from_original(cursor, configuration_name)
}

///|
fn local_host_settings_from_original(
  cursor : @decode.Cursor,
  configuration_name : String,
) -> LocalHostSettings raise ClientStop {
  let failure = Ref(None)
  @local_host.admit_native_local_operator_settings(
    cursor,
    configuration_name~,
    funding=local_operator_settings_funding(failure),
  ) catch {
    @local_host.NativeLocalOperatorSettingsIssue(issue) =>
      local_operator_settings_failure(failure, issue)
  }
}

///|
fn local_host_issue(issue : @local_host.NativeLocalAdoptionIssue) -> String {
  @local_host.local_host_issue(issue)
}

///|
fn[T] local_host_result(
  value : Result[T, @local_host.NativeLocalAdoptionIssue],
) -> T raise ClientStop {
  match value {
    Ok(value) => value
    Err(issue) => stop(local_host_issue(issue))
  }
}

///|
fn LocalCommandPreparationOriginal::read_adoption_original(
  self : Self,
  root : @local_filesystem.Root,
  name : String,
  max_size~ : Int64? = None,
) -> String raise ClientStop {
  let result = @files.read_observed_text_from_current_root(
    root,
    name,
    bytes => {
      match self.prepare_project_text_payload(bytes) {
        Ok(_) => true
        Err(issue) => {
          self.retain_primary(issue)
          false
        }
      }
    },
    max_bytes=max_size.unwrap_or(2147483518L),
  )
  match result {
    Ok(text) => text
    Err(failure) => {
      self.read_failure = Some(failure)
      let issue = self.primary.unwrap_or_else(() => {
        CommandFilesystem(failure.issue())
      })
      self.retain_primary(issue)
      command_preparation_result(Err(issue), stage=Some("configuration-read"))
    }
  }
}

///|
async fn execute_native_local_adoption(
  matches : @argparse.Matches,
  operation : String,
  child : @argparse.Matches,
  preparation~ : LocalCommandPreparationOriginal? = None,
  preparation_runtime~ : LocalPackagedRuntime? = None,
  configuration_original~ : (String, LocalHostSettings)? = None,
) -> String raise ClientStop {
  native_timing_begin(12)
  defer native_timing_end(12)
  guard preparation is Some(original) else {
    guard command_preparation_invocation.val is Some(owner) else {
      stop("ExplicitLocalConfigurationRequiresOriginalSupplier")
    }
    return owner.execute_operator_command(matches, operation, child)
  }
  let root = required(matches, "config-root")
  let name = required(matches, "config-file")
  let input_root = local_document_root(matches, root)
  let selected_root = command_preparation_result(
    original.select_configuration_root(root),
    stage=Some("configuration-root"),
  )
  // The selected Product path already read and decoded this exact body. Its
  // original Session still compares the bytes before opening the Journal.
  let configuration = match configuration_original {
    Some((body, _)) => body
    None => original.read_adoption_original(selected_root, name)
  }
  let cursor = if configuration_original is None {
    native_timing_count(27)
    Some(local_host_settings_cursor(configuration))
  } else {
    None
  }
  if operation == "explain" &&
    optional(child, "run") is None &&
    cursor is Some(settings) {
    let selection = @local_host.native_local_check_environment_only(settings) catch {
      @local_host.NativeLocalOperatorSettingsIssue(issue) => stop(issue)
    }
    if selection is Some((environment_file, evidence_cid)) {
      if native_static_explanation_selected(child) {
        stop("LocalRunStateReadAuthorizationDenied")
      }
      let environment = local_admitted_check_environment(
        original.read_adoption_original(selected_root, environment_file),
        evidence_cid,
      ).unwrap_or_else(() => stop("InvalidLocalCheckEnvironment"))
      return original.explain_from_configuration(
        selected_root, input_root, child, environment,
      )
    }
  }
  // Only the public check-environment path can return without installation
  // privacy. Check the same descriptor before reading any installed originals.
  let root_ownership = selected_root
    .private_ownership()
    .unwrap_or_else(() => stop("LocalConfigurationRootUntrusted"))
  let settings = match (configuration_original, cursor) {
    (Some((_, settings)), _) => settings
    (None, Some(settings)) => local_host_settings_from_original(settings, name)
    _ => stop("LocalConfigurationUnavailable")
  }
  if local_project_explicit_operator_selected(matches) {
    guard original.project is Some(project) &&
      local_product_selected_location(Some(project.state_directory), None)
      is { parent_path, directory_name, } &&
      parent_path == settings.state_parent &&
      directory_name == settings.state_name else {
      stop("ConflictingLocalHostState")
    }
    if project.profile == Some("mock") &&
      matches.subcommand is Some(("check" | "run", _)) &&
      !(settings.model_http_installations is Some(installed) &&
      !installed.is_empty()) {
      stop("LocalOriginalModelHttpEffectUnavailable")
    }
  }
  if configuration_original is None && preparation_runtime is Some(runtime) {
    if settings.sqlite_library != runtime.sqlite ||
      settings.signature_library != runtime.crypto ||
      !settings.installation_files.contains("runtime.json") {
      stop("PackagedLocalRuntimeChanged")
    }
    local_product_require_same_runtime_wire(
      original.read_adoption_original(
        selected_root,
        "runtime.json",
        max_size=Some(65536L),
      ),
      @run_host.client_native_local_runtime_original(runtime.manifest),
    )
  }
  let (environment_file, evidence_cid) = local_configuration(configuration)
  let environment = original.read_adoption_original(
    selected_root, environment_file,
  )
  let check_environment = local_command_check_environment(
    operation,
    child,
    environment,
    evidence_cid,
    admit=Some((body, evidence) => {
      guard settings.calendar_table is Some(table) else {
        return local_admitted_check_environment(body, evidence)
      }
      let host = if settings.initial_host_signing is Some(_) {
        original.select_operator_host(matches, false)
      } else {
        original.read_adoption_original(selected_root, "host.json")
      }
      guard @run_host.admit_client_check_environment_wire(body, evidence)
        is Some(wire) else {
        return None
      }
      Some(
        local_host_result(
          @local_host.admit_native_local_calendar_environment(
            wire,
            selected_root,
            table,
            @utf8.encode(host),
            (retained, execution) => {
              original.prepare_host_metadata(retained, execution) is Ok(_)
            },
            graph=true,
          ),
        ),
      )
    }),
  )
  guard selected_root.private_ownership() is Ok(current) &&
    current == root_ownership else {
    stop("LocalConfigurationRootUntrusted")
  }
  if optional(matches, "host-config") is Some(_) &&
    settings.initial_host_signing is None {
    stop("LocalConfiguredHostInstallationUnavailable")
  }
  if settings.initial_host_signing is Some(_) {
    ignore(original.select_operator_host(matches, false))
  }
  let profile = original.project.bind(project => project.profile)
  // Portable Model projects report the connection after admitting their
  // installed bindings in local_command_project_environment.
  if profile != Some("mock") &&
    !(original.project is Some(project) && project.portable_model is Some(_)) &&
    local_project_execution_operation(operation) {
    local_project_report_connection(profile, "LOCAL", settings.connection)
  }
  // The operator selects installation originals separately from submitted
  // Program data. Their bytes and generations join the same adoption intent;
  // naming a file installs no Source, Policy, credential or execution grant.
  let model_authorization = local_model_authorization_original(root, settings)
  let model_count = settings.selected_model_installation_count()
  if model_count > 0 {
    let installed = settings.installation_files
    let add_host = settings.initial_host_signing is Some(_) &&
      !installed.contains("host.json")
    let count = installed.length() + 2 + (if add_host { 1 } else { 0 })
    // The command's distinct input vector and the selected Model descriptor
    // are live through the next capture's separately funded snapshot.
    let bindings = model_count.to_int64()
    let inventory = local_host_metadata_price(
      local_host_metadata_units(
        10L + 2L * bindings,
        32L + 2L * count.to_int64() + 7L * bindings,
        18L + bindings,
        0L,
      ),
    )
    local_host_metadata_prepare(inventory, inventory)
  }
  let selected_files = settings.selected_configuration_names(
    name, environment_file,
  ) catch {
    @local_host.NativeLocalOperatorSettingsIssue(issue) => stop(issue)
  }
  let configuration_body = @utf8.encode(configuration)
  if original.retained_product is None &&
    root == settings.state_parent + "/source" &&
    operation != "adopt" {
    let access = local_command_source_access(operation, child)
    if access is SavedRunRead || settings.source_file is Some(_) {
      original.retained_product_settings(
        settings.state_parent,
        true,
        source_access=Some(access),
      )
      |> ignore
    }
  }
  let failure = Ref(None)
  let sources = settings.admit_source_originals(
    name,
    file => {
      if file == name {
        configuration_body
      } else {
        @utf8.encode(original.read_adoption_original(selected_root, file))
      }
    },
    funding?=local_operator_settings_funding(failure),
    retained_read=original.retained_product,
  ) catch {
    @local_host.NativeLocalOperatorSettingsIssue(issue) =>
      local_operator_settings_failure(failure, issue)
    ClientStop(_) as issue => raise issue
    _ => stop("LocalInputNotAdmitted")
  }
  let (selected_run, run_original) = match settings.run_file {
    None => (None, None)
    Some(file) => {
      if !settings.installation_files.contains(file) {
        stop("LocalRunOriginalNotSelected")
      }
      let original = local_command_run_installation_original(
        file,
        original.read_adoption_original(selected_root, file),
        installed=preparation_runtime.map(runtime => runtime.installed_contracts),
      )
      (Some((file, original.body)), Some(OperatorRun(original)))
    }
  }
  let selected_read = match settings.read_file {
    None => None
    Some(file) => {
      if !settings.installation_files.contains(file) {
        stop("LocalReadPolicyOriginalNotSelected")
      }
      let body = original.read_adoption_original(selected_root, file)
      ignore(local_read_installation_or_stop(body))
      Some((file, @utf8.encode(body)))
    }
  }
  let selected_reviewer = local_selected_effect_reviewer_original(
    root, settings,
  )
  if !local_command_preparation_operation_selected(
      matches,
      operation,
      original.business is Some(_),
      retained_stream_selected=original.native_storage.publication_snapshot_bytes
        is Some(_),
    ) {
    stop("LocalCommandPreparationOperationUnavailable")
  }
  let additional = sources.configuration_originals()
  for
    selected in [
      selected_run,
      selected_read,
      selected_reviewer,
      model_authorization.map(original => original.selected_file()),
    ] {
    if selected is Some(value) {
      additional.push(value)
    }
  }
  original.execute_adopted_command(
    operation,
    root,
    {
      configuration_name: name,
      configuration_body,
      settings,
      environment_name: environment_file,
      environment_evidence: evidence_cid,
      environment_body: @utf8.encode(environment),
      environment: check_environment,
      run_original,
      sources,
      model_authorization,
    },
    selected_files,
    additional,
    input_root,
    child,
    preparation_runtime~,
  )
}

///|
// Observe the original journal only. A missing record cannot authorize a new
// submission, preparation, acquisition or physical start. The epoch Owner
// authenticates the original token, including after its admission expiry.
fn local_submission_lookup(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  input_root : String,
  child : @argparse.Matches,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
  namespace_id~ : String? = None,
) -> String raise ClientStop {
  local_submission_lookup_selected(
    host,
    settings,
    crypto,
    () => {
      @local_host.admit_native_client_submission_reference(
        text_file(input_root, required(child, "submission-ref-file"), 4096L),
      ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
    },
    capture~,
    namespace_id~,
  )
}

///|
fn local_request_lookup(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  child : @argparse.Matches,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
  namespace_id~ : String? = None,
) -> String raise ClientStop {
  if capture is Some(original) {
    let scope = local_host_result(
      original.authority_scope_cid_in_original_read(
        settings.principal,
        settings.connection,
      ),
    )
    let observed = original
      .lookup_submitted_intent_by_request_id_in_original_read(
        settings.principal,
        settings.connection,
        scope,
        required(child, "request-id"),
        @env.now().to_double(),
        namespace_id~,
      )
      .unwrap_or_else(() => stop("LocalRequestLookupUnavailable"))
      .unwrap_or_else(() => stop("LocalRequestHistoryUnavailable"))
    // The same Owner already checked RunRead and Submit around its one clock
    // and selected row. Keep that admitted row; do not look it up a second time.
    return local_submission_lookup_reply(
      host,
      settings,
      crypto,
      @local_host.native_client_submitted_intent_reference(observed.record),
      scope,
      Some(observed.record),
      observed.refusal,
      capture~,
    )
  }
  let scope = local_host_result(
    host.authority_scope_cid(settings.principal, settings.connection, crypto),
  )
  let reply = local_submission_lookup_selected(host, settings, crypto, () => {
    let reference = host
      .lookup_submission_reference_by_request_id(
        crypto,
        settings.principal,
        settings.connection,
        required(child, "request-id"),
        @env.now().to_double(),
      )
      .unwrap_or_else(() => stop("LocalRequestLookupUnavailable"))
    reference.unwrap_or_else(() => stop("LocalRequestHistoryUnavailable"))
  })
  // Independent compatibility entrance retains its original read boundary.
  if !local_run_operation_allowed(host, settings, crypto, scope, "read") {
    stop("LocalRequestReadAuthorizationDenied")
  }
  reply
}

///|
fn local_submission_lookup_selected(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  select_reference : () -> @local_host.NativeClientSubmissionReference raise ClientStop,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
  namespace_id~ : String? = None,
) -> String raise ClientStop {
  let (reference, scope, observed) = local_submission_lookup_original(
    host,
    settings,
    crypto,
    select_reference,
    capture~,
    namespace_id~,
  )
  let refusal = if observed is Submitted(record) &&
    @local_host.native_local_submission_record_phase(record)
    is PreparationRefused {
    let projected = match capture {
      Some(original) =>
        original
        .read_saved_preparation_refusal_in_original_read(
          record,
          scope,
          settings.principal,
          settings.connection,
          None,
        )
        .to_option()
      None =>
        host
        .read_saved_preparation_refusal(
          crypto,
          record,
          scope,
          settings.principal,
          settings.connection,
        )
        .to_option()
    }
    guard projected is Some(_) else { stop("LocalSubmissionLookupUnavailable") }
    projected
  } else {
    None
  }
  local_submission_lookup_reply(
    host,
    settings,
    crypto,
    reference,
    scope,
    if observed is Submitted(record) {
      Some(record)
    } else {
      None
    },
    refusal,
    capture~,
  )
}

///|
fn local_submission_lookup_original(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  select_reference : () -> @local_host.NativeClientSubmissionReference raise ClientStop,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
  namespace_id~ : String? = None,
) -> (
  @local_host.NativeClientSubmissionReference,
  String,
  @local_host.NativeClientSubmittedIntentLookup,
) raise ClientStop {
  let authorized = match capture {
    Some(original) =>
      original.authorize_in_original_read({
        principal: settings.principal,
        connection: settings.connection,
        resource: "run",
        operation: "submit",
      })
    None =>
      host.authorize({
        principal: settings.principal,
        connection: settings.connection,
        resource: "run",
        operation: "submit",
      })
  }
  guard authorized is Ok(Allow(_)) else {
    stop("LocalSubmissionAuthorizationDenied")
  }
  let reference = select_reference()
  let scope = local_host_result(
    match capture {
      Some(original) =>
        original.authority_scope_cid_in_original_read(
          settings.principal,
          settings.connection,
        )
      None =>
        host.authority_scope_cid(
          settings.principal,
          settings.connection,
          crypto,
        )
    },
  )
  let observed = match capture {
    Some(original) =>
      original
      .lookup_submitted_intent_in_original_read(
        settings.principal,
        settings.connection,
        scope,
        reference,
        @env.now().to_double(),
        namespace_id~,
      )
      .unwrap_or_else(() => stop("LocalSubmissionLookupUnavailable"))
    None => {
      let journal = local_host_result(host.run_journal())
      let epoch = local_host_result(host.epoch_authority())
      let observed = journal
        .lookup_submitted_intent(
          epoch,
          reference,
          scope,
          true,
          @env.now().to_double(),
        )
        .unwrap_or_else(() => stop("LocalSubmissionLookupUnavailable"))
      guard host.authorize({
          principal: settings.principal,
          connection: settings.connection,
          resource: "run",
          operation: "submit",
        })
        is Ok(Allow(_)) else {
        stop("LocalSubmissionAuthorizationDenied")
      }
      observed
    }
  }
  (reference, scope, observed)
}

///|
// Projection of the same checked original. It creates no preparation or Run;
// a retained Run joins only its original Journal record, never current files.
fn local_submission_lookup_reply(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  reference : @local_host.NativeClientSubmissionReference,
  scope : String,
  observed : @local_host.NativeClientSubmittedIntentRecord?,
  refusal : @local_host.NativeLocalSavedPreparationRefusal?,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> String raise ClientStop {
  let reference_json = @json.parse(
    @local_host.native_client_submission_reference_wire(reference),
  ) catch {
    _ => stop("InvalidSubmissionRef")
  }
  let fields : Map[String, Json] = Map([
    ("kind", Json::string("local_submission_lookup")),
    ("submissionRef", reference_json),
    (
      "requestId",
      Json::string(@local_host.native_client_submission_request_id(reference)),
    ),
  ])
  match observed {
    None => fields.set("history", Json::string("unresolved"))
    Some(record) => {
      fields.set("history", Json::string("retained"))
      fields.set(
        "intentCid",
        Json::string(
          @run_host.client_submitted_intent_cid(
            @local_host.native_client_submitted_intent(record),
          ),
        ),
      )
      fields.set(
        "revision",
        Json::string(
          @local_host.native_client_submitted_intent_revision(record).to_string(),
        ),
      )
      match @local_host.native_local_submission_record_phase(record) {
        HeldPreparation => {
          guard host.journal_durability() is Some(durability) else {
            stop("LocalSubmissionAcceptanceUnknown")
          }
          fields["phase"] = "held"
          fields["held"] = record
            .held_request(durability~)
            .unwrap_or_else(() => stop("LocalSubmissionAcceptanceUnknown"))
        }
        AwaitingAdmission => fields.set("phase", Json::string("preparing"))
        PreparationRefused => {
          guard refusal is Some(original) else {
            stop("LocalSubmissionLookupUnavailable")
          }
          let (code, classification) = @run_host.client_submission_problem_view(
            original.problem.0,
            original.problem.1,
          )
          fields.set("phase", Json::string(original.phase))
          fields.set("problem", {
            "code": Json::string(code),
            "classification": Json::string(classification),
          })
        }
        AlreadyAdmitted(admission) => {
          // Resolve the original durable Run rather than rebuilding a reference
          // from current settings or treating admission revision as control.
          let run = match capture {
            Some(original) =>
              original
              .lookup_submitted_run_in_original_read(
                settings.principal,
                settings.connection,
                scope,
                admission,
              )
              .unwrap_or_else(() => stop("LocalOriginalRunUnavailable"))
            None => {
              let journal = local_host_result(host.run_journal())
              let (_, run) = local_resolve_admitted_run(
                journal,
                admission,
                scope,
                () => local_submit_allowed(host, settings, crypto, scope),
              )
              if !local_submit_allowed(host, settings, crypto, scope) {
                stop("LocalSubmissionAuthorizationDenied")
              }
              run
            }
          }
          let definition = @local_host.native_client_run_definition(run)
          fields.set("ref", local_original_run_reference(definition, scope))
          fields.set(
            "controlRevision",
            Json::string(
              @local_host.native_client_run_record_revision(run).to_string(),
            ),
          )
          fields.set("phase", Json::string("ready"))
          fields.set(
            "runDefinitionCid",
            Json::string(
              @local_host.native_client_submitted_run_definition_cid(admission),
            ),
          )
          fields.set(
            "admittedRevision",
            Json::string(
              @local_host.native_client_submitted_run_admission_revision(
                admission,
              ).to_string(),
            ),
          )
        }
      }
    }
  }
  encode_request_json(Json::object(fields), 4096)
}

///|
// A common Run reference is projected only from the already-admitted original
// definition and currently verified authority. It grants no attach, dispatch,
// delivery or cancellation; each operation still uses its existing Owner.
fn local_original_run_reference(
  definition : @publication.PublicationContract,
  scope : String,
) -> Json raise ClientStop {
  // The definition already owns its admitted immutable fields. Projection
  // does not parse its wire again or obtain another current authorization.
  let run_namespace = @publication.publication_contract_run_definition_scope(
    definition,
  ).unwrap_or_else(() => stop("LocalOriginalRunUnavailable"))
  let reference = Json::object(
    Map([
      ("namespaceId", Json::string(run_namespace)),
      ("authorityScopeCid", Json::string(scope)),
      (
        "runDefinitionCid",
        Json::string(@publication.publication_contract_identity(definition)),
      ),
    ]),
  )
  if !wire_run_ref_shape(reference) {
    stop("LocalRunReferenceInvalid")
  }
  reference
}

///|
// Reply presentation only. The caller must obtain all fields through its same
// current adopted Host/capture; these strings cannot issue authority or a Run.
fn local_adoption_metadata_reply(
  adopted : Bool,
  account_id : String,
  configuration_cid : String,
  adoption_cid : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  if child.flags.get("json").unwrap_or(false) {
    encode_request_json(
      Json::object(
        Map([
          (
            "kind",
            Json::string(
              if adopted {
                "local_host_adopted"
              } else {
                "local_host_connected"
              },
            ),
          ),
          ("mode", Json::string("local")),
          ("accountId", Json::string(account_id)),
          ("accountConfigurationCid", Json::string(configuration_cid)),
          ("adoptionCid", Json::string(adoption_cid)),
        ]),
      ),
      4096,
    )
  } else {
    "Local Host " +
    (if adopted { "adopted" } else { "connected" }) +
    "; no Run has been admitted.\nAccount: " +
    account_id +
    "\nAdoption: " +
    adoption_cid
  }
}
