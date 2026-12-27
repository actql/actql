///|
// Immutable preparation DATA for one command. The original Session and capture
// still join the selected bytes; this record supplies no current or Account
// decision, physical capacity, signing key or replacement installation.
priv struct LocalCommandConfiguration {
  configuration_name : String
  configuration_body : Bytes
  settings : LocalHostSettings
  environment_name : String
  environment_evidence : String
  environment_body : Bytes
  environment : @checked.CheckEnvironment?
  run_original : LocalCommandRunInstallationOriginal?
  sources : @local_host.NativeLocalInstalledSources
  model_authorization : @local_host.NativeLocalModelAuthorizationOriginal?
}

///|
fn local_model_authorization_original(
  root : String,
  settings : LocalHostSettings,
) -> @local_host.NativeLocalModelAuthorizationOriginal? raise ClientStop {
  guard settings.model_authorization_file is Some(name) else { return None }
  let wire = text_file(root, name, 65536L)
  let failure = Ref(None)
  let original = @local_host.prepare_native_local_model_authorization_original(
    settings,
    wire,
    local_operator_settings_funding(failure),
  ) catch {
    @local_host.NativeLocalOperatorSettingsIssue(issue) =>
      local_operator_settings_failure(failure, issue)
  }
  Some(original)
}

///|
fn LocalCommandConfiguration::declared_file_source_current(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
) -> Bool {
  guard self.sources.declared_file() is Some(original) else { return true }
  self.settings.source_configurations.contains(original.name) &&
  capture.declared_file_source_current(original)
}

///|
fn LocalCommandConfiguration::resident_source_current(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  original : @local_host.NativeLocalResidentSourceSettingsOriginal,
) -> Bool {
  let binding = original.binding
  self.settings.source_configurations.contains(binding.name) &&
  capture.selected_configuration_in_original_read(binding.name) is Ok(body) &&
  body == binding.body
}

///|
// Parsed configuration DATA for this command's selected bytes. This holds no
// Store, Root, permission or current decision independently of its capture.
priv enum LocalCommandRunInstallationOriginal {
  OperatorRun(@local_host.NativeLocalOperatorRunOriginal)
  SdkRun(String, Bytes, LocalRunInstallation, LocalCommandAdoptedResultSettings)
}

///|
fn local_command_run_installation_original(
  name : String,
  text : String,
  installed~ : @local_values.ClientInstalledSequenceContracts? = None,
) -> @local_host.NativeLocalOperatorRunOriginal raise ClientStop {
  let admitted = @local_host.NativeLocalOperatorRunOriginal::admit(
    name,
    @utf8.encode(text),
    installed~,
  ) catch {
    @local_host.NativeLocalOperatorSettingsIssue(issue) => stop(issue)
    _ => stop("LocalInputNotAdmitted")
  }
  match admitted {
    Ok(original) => original
    Err(issue) => stop(local_run_data_issue(issue))
  }
}

///|
fn LocalCommandConfiguration::adopted_sdk(
  self : Self,
) -> LocalCommandAdoptedResultSettings? {
  match self.run_original {
    Some(SdkRun(_, _, _, sdk)) => Some(sdk)
    _ => None
  }
}

///|
fn LocalCommandConfiguration::run_installation(
  self : LocalCommandConfiguration,
  name : String,
  body : Bytes,
) -> LocalRunInstallation raise ClientStop {
  guard self.settings.run_file == Some(name) &&
    self.run_original is Some(original) else {
    stop("LocalRunOriginalNotSelected")
  }
  match original {
    OperatorRun(run) => {
      guard run.name == name else { stop("LocalRunOriginalNotSelected") }
      run
      .select(name, body)
      .unwrap_or_else(() => stop("LocalConfigurationChanged"))
    }
    SdkRun(file, original, installation, _) => {
      guard file == name else { stop("LocalRunOriginalNotSelected") }
      guard original == body else { stop("LocalConfigurationChanged") }
      installation
    }
  }
}

///|
fn LocalCommandConfiguration::submission_namespace(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
) -> String? raise ClientStop {
  guard self.settings.run_file is Some(file) else { return None }
  let body = local_host_result(
    capture.selected_configuration_in_original_read(file),
  )
  Some(self.run_installation(file, body).namespace_id)
}

///|
fn local_admitted_check_environment(
  environment : String,
  evidence : String,
) -> @checked.CheckEnvironment? {
  // Count actual Environment admissions, not uses of the typed result.
  native_timing_count(21)
  @local_host.admit_native_local_check_environment(environment, evidence)
}

///|
// Saved operations restore their checked Run/Checkpoint originals. They do
// not prepare a Program using the installation's current Environment. This
// does not skip selection, custody or either independent read permission.
fn local_command_check_environment(
  operation : String,
  child : @argparse.Matches,
  environment : String,
  evidence : String,
  admit~ : ((String, String) -> @checked.CheckEnvironment? raise ClientStop)? = None,
) -> @checked.CheckEnvironment? raise ClientStop {
  if operation == "result" ||
    operation == "read" ||
    local_run_observation_operation(operation) ||
    operation == "approve" ||
    operation == "reject" ||
    (operation == "explain" && optional(child, "run") is Some(_)) {
    return None
  }
  let admitted = match admit {
    Some(load) => load(environment, evidence)
    None => local_admitted_check_environment(environment, evidence)
  }
  Some(admitted.unwrap_or_else(() => stop("InvalidLocalCheckEnvironment")))
}

///|
fn LocalCommandConfiguration::checked_environment(
  self : LocalCommandConfiguration,
) -> @checked.CheckEnvironment raise ClientStop {
  self.environment.unwrap_or_else(() => {
    stop("LocalBusinessEnvironmentUnavailable")
  })
}

///|
// First-adoption default DATA only, before configuration signing or Program
// checking. An absent selection is the explicit/retained pass-through. The
// original packaged asset bytes and independent runtime identity stay intact.
fn local_product_policy_originals(
  originals : Array[(String, Bytes)],
  policy : @local_values.ClientLocalResourcePolicy?,
  ordinary~ : Bool = false,
) -> Array[(String, Bytes)] raise ClientStop {
  guard policy is Some(policy) else { return originals }
  guard @local_values.client_local_preparation_initial_limits(policy) is Some(_) else {
    stop("LocalResourcePolicyUnavailable")
  }
  let original = fn(name : String) -> (Int32, String) raise ClientStop {
    let mut found = None
    for index, (key, value) in originals {
      if key == name {
        if found is Some(_) || value.length() > 65536 {
          stop("LocalProductDefaultsNotAdmitted")
        }
        let text = @utf8.decode(value) catch {
          _ => stop("LocalProductDefaultsNotAdmitted")
        }
        found = Some((index, text))
      }
    }
    found.unwrap_or_else(() => stop("LocalProductDefaultsNotAdmitted"))
  }
  let (environment_index, environment) = original("environment.json")
  let (configuration_index, configuration) = original("config.json")
  let configuration = @json.parse(configuration) catch {
    _ => stop("LocalProductDefaultsNotAdmitted")
  }
  guard configuration is Object(config) &&
    config.get("native") is Some(Object(native)) &&
    native.get("check_environment") is Some(Object(selection)) &&
    selection.get("file") == Some(Json::string("environment.json")) else {
    stop("LocalProductDefaultsNotAdmitted")
  }
  guard @run_host.client_local_product_default_environment(
      environment,
      ordinary~,
      model_request_bytes=@infer.standard_limits().model.max_request_bytes,
    )
    is Ok((environment, cid)) else {
    stop("LocalProductDefaultsNotAdmitted")
  }
  selection["evidence_bundle_cid"] = Json::string(cid)
  // The ordinary selected configuration consumer performs its one Environment
  // admission. This constructor changes only the selected policy and the
  // canonical references; it does not add a second checker here.
  // New first-adoption originals, never mutation of an issued configuration
  // or the raw packaged assets. The existing initialization Owner signs and
  // retains this exact complete tuple, including its new Environment CID.
  let selected = originals.copy()
  selected[environment_index] = ("environment.json", @utf8.encode(environment))
  let config = @local_host.local_project_mock_relation_wire(configuration).unwrap_or_else(() => {
      stop("LocalProductDefaultsNotAdmitted")
    },
  )
  selected[configuration_index] = ("config.json", @utf8.encode(config))
  selected
}
