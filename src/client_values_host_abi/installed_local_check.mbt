///|
#external
pub type InstalledLocalCheckRequest

///|
extern "js" fn installed_check_field(
  value : InstalledLocalCheckRequest,
  key : String,
) -> InstalledLocalCheckRequest = " (value, key) => value == null ? undefined : Object.getOwnPropertyDescriptor(value, key)?.value"

///|
extern "js" fn installed_check_text(
  value : InstalledLocalCheckRequest,
) -> String? = "value => typeof value === 'string' ? value : undefined"

///|
extern "js" fn installed_static_number(
  value : InstalledLocalCheckRequest,
) -> Double = "value => typeof value === 'number' ? value : NaN"

///|
extern "js" fn installed_check_document(
  value : InstalledLocalCheckRequest,
) -> String? = "value => value == null ? undefined : JSON.stringify(value)"

///|
priv struct InstalledLocalCheckInput {
  document : String
  format : @frontend.Format
  scope : String
  declarations : String?
  parameters : String?
}

///|
priv struct InstalledLocalCheckWork {
  connection : @host.ClientLocalConnectionLease?
  file : @installed_host.NativeLocalFileRun
  scope : @installed_arena.InstalledLocalRequestScope[InstalledLocalCheckInput]
  mut parent : @client.ClientRequestPreparation[InstalledLocalCheckInput]?
  mut entered : Bool
}

///|
fn InstalledLocalRuntime::return_static_check(
  self : Self,
  check : InstalledLocalCheckWork,
) -> Result[Unit, String] {
  check.close().map(_ => self.static_check = None)
}

///|
fn installed_local_check_input(
  request : InstalledLocalCheckRequest,
  planning~ : Bool = false,
) -> InstalledLocalCheckInput? {
  let scope = if planning {
    "bound_input"
  } else {
    guard installed_check_text(installed_check_field(request, "scope"))
      is Some("bound_input" | "template_only" as scope) else {
      return None
    }
    scope
  }
  let parameters = installed_check_document(
    installed_check_field(request, "parameters"),
  )
  guard scope != "template_only" || parameters is None else { return None }
  let input = installed_check_field(request, "input")
  match installed_check_text(installed_check_field(request, "kind")) {
    Some("program") =>
      installed_check_document(input).map(document => {
        document,
        format: @frontend.Json,
        scope,
        declarations: None,
        parameters,
      })
    Some("aql") if planning =>
      installed_local_static_text_input(input, scope, parameters)
    Some("text") if !planning =>
      installed_local_static_text_input(input, scope, parameters)
    _ => None
  }
}

///|
fn installed_local_static_text_input(
  input : InstalledLocalCheckRequest,
  scope : String,
  parameters : String?,
) -> InstalledLocalCheckInput? {
  guard installed_check_text(installed_check_field(input, "text"))
    is Some(document) &&
    installed_check_text(installed_check_field(input, "format")) is Some(format) &&
    @frontend.select_format(format)
    is Ok(@frontend.Sql | @frontend.Text as format) else {
    return None
  }
  Some({
    document,
    format,
    scope,
    declarations: installed_check_document(
      installed_check_field(input, "parameterDeclarations"),
    ),
    parameters,
  })
}

///|
fn InstalledLocalCheckWork::close(self : Self) -> Result[Unit, String] {
  if self.parent is Some(parent) {
    if !self.entered {
      guard self.scope.enter() is Ok(_) else {
        return Err("ClientDispatchCleanupPending")
      }
      self.entered = true
    }
    guard @client.retire_backed_request_preparation_payload(parent) is Ok(_) else {
      return Err("ClientDispatchCleanupPending")
    }
    self.parent = None
  }
  if self.entered {
    guard self.scope.leave() is Ok(_) else {
      return Err("ClientDispatchCleanupPending")
    }
    self.entered = false
  }
  self.scope
  .close()
  .map(_ => self.file.retire_declarations())
  .map_err(_ => "ClientDispatchCleanupPending")
}

///|
fn installed_check_revision(
  crypto : @local_crypto.Library,
  key : Bytes,
  role : String,
  document : String,
) -> String? {
  let digest = @sha.text_hex(document).to_option()
  digest.bind(value => {
    let message = @utf8.encode(
      "actql-check-input/0.1\u{0000}" + role + "\u{0000}" + value,
    )
    crypto
    .hmac_sha256(key, message)
    .to_option()
    .map(tag => "rev:" + @sha.hex_bytes(tag))
  })
}

///|
fn InstalledLocalRuntime::check_observation(
  self : Self,
  input : InstalledLocalCheckInput,
  scope : String,
  environment : @checked.CheckEnvironment,
  publication_wire : String,
) -> @client.LocalBoundCheckObservation? {
  if self.check_context_key is None {
    self.check_context_key = self.crypto.random_bytes(32).to_option()
  }
  guard self.check_context_key is Some(key) &&
    self.crypto.random_bytes(16) is Ok(correlation) else {
    return None
  }
  let kind = if input.format == @frontend.Json { "program" } else { "source" }
  guard installed_check_revision(self.crypto, key, kind, input.document)
    is Some(revision) else {
    return None
  }
  let declarations_revision = input.declarations.bind(body => {
    installed_check_revision(self.crypto, key, "parameter_declarations", body)
  })
  let parameters_revision = input.parameters.bind(body => {
    installed_check_revision(self.crypto, key, "parameters", body)
  })
  guard (input.declarations is None || declarations_revision is Some(_)) &&
    (input.parameters is None || parameters_revision is Some(_)) else {
    return None
  }
  let (reason_schema_cid, outcome_schema_cid) = @local.client_program_check_reporting_schema_cids()
  // Opaque comparison data covers only the original caller and the visible
  // checking context. Document digests never leave this keyed preimage.
  let identity : Json = {
    "version": "actql-check-context/0.1",
    "scope": input.scope,
    "authority_scope": scope,
    "compiler": @local.client_program_check_compiler_identity(),
    "reason_schema_cid": reason_schema_cid,
    "outcome_schema_cid": outcome_schema_cid,
    "checking_context": @local.client_program_check_context_identity(
      environment,
    ),
    "publication": publication_wire,
    "format": match input.format {
      Json => "json"
      Sql => "sql"
      _ => "aql-text"
    },
    "document": revision,
    "parameter_declarations": declarations_revision
    .map(Json::string)
    .unwrap_or(Json::null()),
    "parameters": parameters_revision.map(Json::string).unwrap_or(Json::null()),
  }
  self.crypto
  .hmac_sha256(key, @utf8.encode(identity.stringify()))
  .to_option()
  .map(tag => {
    publication_wire,
    reference: "ctx:" + @sha.hex_bytes(tag),
    revision,
    declarations_revision: if kind == "program" {
      Some(revision)
    } else {
      declarations_revision
    },
    parameters_revision,
    correlation: "corr:" + @sha.hex_bytes(correlation),
  })
}

///|
fn InstalledLocalRuntime::authored_submit_refusal_report(
  self : Self,
  submission : InstalledLocalSubmission,
  input : InstalledLocalSubmissionInput,
  scope : String,
  environment : @checked.CheckEnvironment,
  publication_wire : String,
  issue : @client.ClientRequestTerminalIssue,
  code : String,
) -> Json? {
  guard submission.parent is Some(owner) &&
    @client.original_failed_query_text(owner, input) is Some((document, format)) &&
    self.check_observation(
      {
        document,
        format,
        scope: "bound_input",
        declarations: None,
        parameters: None,
      },
      scope,
      environment,
      publication_wire,
    )
    is Some(observation) &&
    @client.project_local_bound_check(
      owner,
      input,
      Err(issue),
      document,
      format,
      None,
      None,
      observation,
    )
    is Ok(wire) else {
    return None
  }
  @client.authored_query_refusal_report(wire, code)
}

///|
fn InstalledLocalCheckWork::run(
  self : Self,
  original : InstalledLocalRuntime,
  input : InstalledLocalCheckInput,
  scope : String,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  publication_wire : String,
  plan_limits~ : (Int32, Int32, Int32)? = None,
) -> Result[String, String] {
  let policy = @client.client_local_resource_policy()
  let limits = original.request_limits
  guard self.scope.acquire(
      limits.retained_bytes + limits.execution_bytes,
      limits,
      { bootstrap_retained: 1048576L, bootstrap_execution: 1048576L, },
    )
    is Ok((_, initial)) &&
    @client.begin_backed_request_preparation(
      initial,
      input,
      policy,
      memory=Some((limits.retained_bytes, limits.execution_bytes)),
    )
    is Ok(parent) else {
    return Err("ClientHostFailure")
  }
  self.parent = Some(parent)
  guard self.scope.enter() is Ok(_) else {
    return Err("ClientDispatchCleanupPending")
  }
  self.entered = true
  // The SDK captured these immutable strings before entering the Host. Bind
  // their actual wire footprint to this Request before parsing or checking.
  let wire_bytes = @utf8.encode(input.document).length().to_int64() +
    input.declarations
    .map(body => @utf8.encode(body).length().to_int64())
    .unwrap_or(0L) +
    input.parameters
    .map(body => @utf8.encode(body).length().to_int64())
    .unwrap_or(0L)
  guard wire_bytes < 2147483519L &&
    @client.reserve_request_native_intake_wire(
      parent,
      input,
      Int64::max(1L, wire_bytes).to_int(),
    )
    is Ok(_) else {
    return Err("ClientHostFailure")
  }
  let check_document = () => {
    Ok(
      @client.prepare_request_native_document_check(
        parent,
        input,
        input.document,
        input.format,
        input.parameters,
        input.declarations,
        environment,
        publication,
        static_check=plan_limits is None,
      ),
    ) catch {
      issue => Err(issue)
    }
  }
  if plan_limits is Some((bytes, nodes, depth)) {
    guard check_document() is Ok(_) else {
      return Err("InvalidClientPlanRequest")
    }
    try {
      ignore(
        @client.finish_request_checked_computation(
          parent, input, environment, publication,
        ),
      )
      return Ok(
        @client.request_prepared_static_plan_view(
          parent,
          input,
          @installed_host.native_local_request_compilation_manifests(),
          bytes,
          nodes,
          depth,
        ),
      )
    } catch {
      _ => return Err("InvalidClientHostPlanView")
    }
  }
  guard original.check_observation(input, scope, environment, publication_wire)
    is Some(observation) else {
    return Err("ClientHostFailure")
  }
  if input.scope == "template_only" {
    // The existing template checker retains conditions on missing inputs.
    // Those conditions cannot be inferred from a bound diagnostic.
    return @client.project_local_template_check(
      parent,
      input,
      input.document,
      input.format,
      input.declarations,
      environment,
      observation,
    ).map_err(_ => "ClientHostFailure")
  }
  @client.project_local_bound_check(
    parent,
    input,
    check_document(),
    input.document,
    input.format,
    input.parameters,
    input.declarations,
    observation,
  ).map_err(_ => "ClientHostFailure")
}

///|
fn installed_static_plan_limits(
  request : InstalledLocalCheckRequest,
) -> (Int32, Int32, Int32)? {
  let bytes = installed_static_number(
    installed_check_field(request, "maxWireBytes"),
  )
  let nodes = installed_static_number(
    installed_check_field(request, "maxNodes"),
  )
  let depth = installed_static_number(
    installed_check_field(request, "maxDepth"),
  )
  guard @host.client_static_plan_limits_valid(bytes, nodes, depth) else {
    return None
  }
  Some((bytes.to_int(), nodes.to_int(), depth.to_int()))
}

///|
#export_name("clientInstalledLocalStaticPlan")
pub fn client_installed_local_static_plan(
  lease : InstalledLocalSdkLease,
  request : InstalledLocalCheckRequest,
  site : NodeConfiguredHttpsSite,
) -> Result[String, String] {
  guard lease.connection.is_open() else { return Err("ClientConnectionDenied") }
  guard installed_static_plan_limits(request) is Some(limits) else {
    return Err("InvalidClientPlanRequest")
  }
  lease.original.check_installed_request(
    request,
    connection=Some(lease.connection),
    describe_site=site.physical_ports().map(ports => ports.describe),
    plan_limits=Some(limits),
  )
}

///|
#export_name("clientInstalledConfiguredHttpsStaticPlan")
pub fn client_installed_configured_https_static_plan(
  original : InstalledLocalRuntime,
  principal : String,
  account : () -> Bytes?,
  request : InstalledLocalCheckRequest,
  site : NodeConfiguredHttpsSite,
) -> Result[String, String] {
  guard original.configured_https_scope is Some(_) else {
    return Err("ClientConnectionDenied")
  }
  guard installed_static_plan_limits(request) is Some(limits) else {
    return Err("InvalidClientPlanRequest")
  }
  original.check_installed_request(
    request,
    https=Some((principal, account())),
    describe_site=site.physical_ports().map(ports => ports.describe),
    plan_limits=Some(limits),
  )
}

///|
#export_name("clientInstalledLocalCheck")
pub fn client_installed_local_check(
  lease : InstalledLocalSdkLease,
  request : InstalledLocalCheckRequest,
  site : NodeConfiguredHttpsSite,
) -> Result[String, String] {
  guard lease.connection.is_open() else { return Err("ClientConnectionDenied") }
  lease.original.check_installed_request(
    request,
    connection=Some(lease.connection),
    describe_site=site.physical_ports().map(ports => ports.describe),
  )
}

///|
#export_name("clientInstalledConfiguredHttpsCheck")
pub fn client_installed_configured_https_check(
  original : InstalledLocalRuntime,
  principal : String,
  account : () -> Bytes?,
  request : InstalledLocalCheckRequest,
  site : NodeConfiguredHttpsSite,
) -> Result[String, String] {
  guard original.configured_https_scope is Some(_) else {
    return Err("ClientConnectionDenied")
  }
  original.check_installed_request(
    request,
    https=Some((principal, account())),
    describe_site=site.physical_ports().map(ports => ports.describe),
  )
}

///|
#export_name("clientInstalledCheckUnavailable")
pub fn client_installed_check_unavailable(
  original : InstalledLocalRuntime,
) -> Result[String, String] {
  original.crypto
  .random_bytes(16)
  .map(correlation => {
    @local.client_program_check_unavailable(
      "corr:" + @sha.hex_bytes(correlation),
    )
  })
  .map_err(_ => "ClientHostFailure")
}

///|
fn InstalledLocalRuntime::check_installed_request(
  original : Self,
  request : InstalledLocalCheckRequest,
  connection~ : @host.ClientLocalConnectionLease? = None,
  https~ : (String, Bytes?)? = None,
  describe_site~ : ((String) -> @installed_host.NativeLocalSiteProfile?)? = None,
  plan_limits~ : (Int32, Int32, Int32)? = None,
) -> Result[String, String] {
  guard original.journal is Some(journal) && original.runtime is Some(runtime) else {
    return Err("ClientConnectionDenied")
  }
  guard original.static_check is None && original.submission is None else {
    return Err("ClientDispatchCleanupPending")
  }
  let planning = plan_limits is Some(_)
  guard installed_local_check_input(request, planning~) is Some(input) else {
    return Err(
      if planning {
        "InvalidClientPlanRequest"
      } else {
        "InvalidCheckRequest"
      },
    )
  }
  let unavailable = () => {
    if planning {
      Err("ClientConnectionDenied")
    } else {
      client_installed_check_unavailable(original)
    }
  }
  let result = journal.with_original_read(_ => {
    let https_subject = if https is Some((principal, account)) {
      guard journal.configured_https_check_subject_in_original_read(
          principal, account,
        )
        is Ok(selected) else {
        return unavailable()
      }
      Some(selected)
    } else {
      None
    }
    guard journal.bind_adopted_sdk_run_policy_in_original_read() is Ok(policy) &&
      journal.bind_adopted_sdk_runtime_in_original_read(
        runtime,
        policy,
        capacity_policy=original.capacity_policy,
      )
      is Ok(_) else {
      return Err("ClientConnectionDenied")
    }
    let (principal, subject_connection) = policy.subjects()
    let (scope, https_visibility) = match https_subject {
      Some((caller, caller_connection, scope, visible)) => {
        guard caller == principal && caller_connection == subject_connection else {
          return unavailable()
        }
        (scope, Some(visible))
      }
      None => {
        guard journal.authority_scope_cid_in_original_read(
            principal, subject_connection,
          )
          is Ok(scope) else {
          return Err("ClientConnectionDenied")
        }
        (scope, None)
      }
    }
    guard runtime.installed_assets() is Ok((assets, _)) &&
      journal.adopted_sdk_request_environment_in_original_read(policy, assets)
      is Ok(context) else {
      return Err("ClientHostFailure")
    }
    let file = @installed_host.NativeLocalFileRun::new()
    let mut file_retained = false
    defer (if !file_retained { file.retire_declarations() })
    guard file.prepare_request_source_context(
        journal,
        runtime,
        context.source,
        principal,
        subject_connection,
        context.environment,
        checking=true,
        https_visibility~,
        describe_site~,
      )
      is Ok((environment, publication, publication_wire)) &&
      original.read.prepare_local_request_scope(input) is Some(scope_owner) &&
      journal.suspend_original_read_for_preparation() is Ok(_) else {
      return Err("ClientHostFailure")
    }
    let check : InstalledLocalCheckWork = {
      connection,
      file,
      scope: scope_owner,
      parent: None,
      entered: false,
    }
    file_retained = true
    original.static_check = Some(check)
    let report = check.run(
      original,
      input,
      scope,
      environment,
      publication,
      publication_wire,
      plan_limits~,
    )
    let cleanup = original.return_static_check(check)
    let returned = journal.resume_original_read_after_preparation()
    guard cleanup is Ok(_) && returned is Ok(_) else {
      return Err("ClientDispatchCleanupPending")
    }
    guard connection.map(lease => lease.is_open()).unwrap_or(true) &&
      journal.authority_scope_cid_in_original_read(
        principal, subject_connection,
      )
      is Ok(current) &&
      current == scope else {
      return Err("ClientConnectionDenied")
    }
    report
  })
  result.map_err(_ => "ClientConnectionDenied").bind(value => value)
}
