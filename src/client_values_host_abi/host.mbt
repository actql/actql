///|
/// The shared checked Program and compiler owner for Host adapters. Handles
/// remain in process; serialized CIDs never serve as execution authority.
/// The historical package name contains `abi`; this is an internal JS bridge,
/// not a native binary ABI or the public Client wire format.
#export_name("clientValuesHostEnvironment")
pub fn client_values_host_environment(
  body : String,
  evidence_bundle_cid : String,
  text_time : Bool,
  veca : Bool,
  rela : Bool,
  sga : Bool,
  tea : Bool,
  calendar : Bool,
  text_rank : Bool,
  numeric_profile_cid : String?,
) -> @checked.CheckEnvironment? {
  @host.admit_client_check_environment(
    body,
    evidence_bundle_cid,
    { text_time, veca, },
    { rela, sga, tea, calendar, text_rank, },
    numeric_profile_cid~,
  )
}

///|
pub(all) enum ClientValuesHostPreparationIssue {
  InvalidFormat
  SuppliedSyntax(@source.ParseError)
  SuppliedAdmission(@decode.Issue)
  Publication(@source_publication.PreparedPublicationIssue)
  Program(@host.ClientProgramPreparationIssue)
}

///|
/// Shared bounded input decoding for the pure and Effect preparation Owners.
fn client_values_host_program_input(
  format : String,
  parameters : String?,
) -> Result[(@syntax.Format, @decode.Cursor?), ClientValuesHostPreparationIssue] {
  let selected = match format {
    "json" => @syntax.Json
    "yaml" => @syntax.Yaml
    _ => return Err(InvalidFormat)
  }
  let supplied = match parameters {
    None => None
    Some(body) => {
      let parsed = match
        @source.parse_json_bytes(
          @utf8.encode(body),
          { max_input_bytes: 65536, max_nodes: 8192, max_depth: 64, },
          source_path="Client Parameters",
        ) {
        Ok(value) => value
        Err(issue) => return Err(SuppliedSyntax(issue))
      }
      match
        @decode.admit(parsed, {
          max_nodes: 8192,
          max_depth: 64,
          max_string_bytes: 65536,
          max_total_string_bytes: 65536,
        }) {
        Ok(value) => Some(value)
        Err(issue) => return Err(SuppliedAdmission(issue))
      }
    }
  }
  Ok((selected, supplied))
}

///|
/// Parse one normal JSON/YAML Program and separately supplied values.
#export_name("clientValuesHostPrepare")
pub fn client_values_host_prepare(
  document : String,
  format : String,
  environment : @checked.CheckEnvironment,
  parameters : String?,
  publication_environment : @source_publication.PreparedPublishedQueryEnvironment?,
) -> Result[@host.PreparedClientProgram, ClientValuesHostPreparationIssue] {
  let catalog = match
    client_values_host_published_catalog(publication_environment, environment) {
    Ok(value) => value
    Err(issue) => return Err(Publication(issue))
  }
  let (selected, supplied) = match
    client_values_host_program_input(format, parameters) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    @host.prepare_effect_free_client_program(
      document,
      selected,
      environment,
      supplied,
      @host.client_standard_program_preparation_limits(),
      source_catalog=catalog,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(Program(issue))
  }
}

///|
pub(all) enum ClientValuesHostCompilationIssue {
  Manifests(@host.ClientCompilationManifestIssue)
  Compilation(@host.ClientValuesCompilationIssue)
}

///|
/// Compile only the admitted direct Values profile. Other Programs stay with
/// the ordinary checker but cannot receive an unsupported Plan from this bridge.
#export_name("clientValuesHostCompile")
pub fn client_values_host_compile(
  prepared : @host.PreparedClientProgram,
) -> Result[@host.ClientValuesCompilation, ClientValuesHostCompilationIssue] {
  let manifests = match
    @host.admit_client_compilation_manifests(
      @environment.compiler_grammar_manifest_wire(),
      @environment.compiler_barrier_contract_manifest_wire(),
      100000,
      10000,
      100,
    ) {
    Ok(manifests) => manifests
    Err(issue) => return Err(Manifests(issue))
  }
  match
    @host.issue_prepared_client_values_compilation(
      prepared,
      manifests,
      @host.client_standard_values_sequence_limits(),
      1000,
      10000,
      1000000,
      100000,
      100,
    ) {
    Ok(compiled) => Ok(compiled)
    Err(issue) => Err(Compilation(issue))
  }
}

///|
pub(all) enum ClientValuesHostTaskCompilationIssue {
  Manifests(@host.ClientCompilationManifestIssue)
  Compilation(@host.ClientTaskCompilationIssue)
}

///|
#export_name("clientValuesHostCompileTasks")
pub fn client_values_host_compile_tasks(
  prepared : @host.PreparedClientProgram,
) -> Result[@host.ClientTaskCompilation, ClientValuesHostTaskCompilationIssue] {
  let manifests = match
    @host.admit_client_compilation_manifests(
      @environment.compiler_grammar_manifest_wire(),
      @environment.compiler_barrier_contract_manifest_wire(),
      100000,
      10000,
      100,
    ) {
    Ok(manifests) => manifests
    Err(issue) => return Err(Manifests(issue))
  }
  @host.issue_prepared_client_task_compilation(
    prepared,
    manifests,
    @host.client_standard_values_sequence_limits(),
    1000,
    10000,
    1000000,
    100000,
    100,
  ).map_err(issue => Compilation(issue))
}

///|
#export_name("clientValuesHostStaticPlanView")
pub fn client_values_host_static_plan_view(
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientValuesCompilation,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @host.ClientInteractivePlanIssue] {
  @host.client_values_static_plan_view(
    prepared, compiled, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientValuesHostTaskStaticPlanView")
pub fn client_values_host_task_static_plan_view(
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientTaskCompilation,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @host.ClientInteractivePlanIssue] {
  @host.client_task_static_plan_view(
    prepared, compiled, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientValuesHostTaskPlanWire")
pub fn client_values_host_task_plan_wire(
  value : @host.ClientTaskCompilation,
) -> String {
  @host.client_task_executable_plan_wire(
    @host.client_task_compilation_plan(value),
  )
}

///|
#export_name("clientValuesHostTaskTemplateWire")
pub fn client_values_host_task_template_wire(
  value : @host.ClientTaskCompilation,
) -> String {
  @publication.run_evidence_value_json(
    @host.client_task_compilation_template(value),
  )
}

///|
#export_name("clientValuesHostTaskCompiledPlanWire")
pub fn client_values_host_task_compiled_plan_wire(
  value : @host.ClientTaskCompilation,
) -> String {
  @publication.publication_contract_json(
    @host.client_task_compilation_compiled_plan(value),
  )
}

///|
#export_name("clientValuesHostTaskResultNames")
pub fn client_values_host_task_result_names(
  value : @host.ClientTaskCompilation,
) -> FixedArray[String] {
  let names = value.result_names
  let length = names.length()
  let copied = FixedArray::make(length, "")
  for index in 0..<length {
    copied[index] = names[index]
  }
  copied
}

///|
#external
type JsTaskKeys

///|
extern "js" fn make_js_task_keys() -> JsTaskKeys =
  #|() => []

///|
extern "js" fn append_js_task_key(keys : JsTaskKeys, key : String) -> Unit =
  #|(keys, key) => { keys[keys.length] = key; }

///|
#export_name("clientValuesHostTaskKeys")
pub fn client_values_host_task_keys(
  prepared : @host.PreparedClientProgram,
) -> Result[JsTaskKeys, @host.ClientTaskFragmentIssue] {
  let keys = make_js_task_keys()
  for
    task in 0..<@strategy.graph_task_count(
      @host.prepared_client_graph(prepared),
    ) {
    let fragment = match
      @host.issue_prepared_client_task_fragment(
        prepared,
        task,
        @host.client_standard_values_sequence_limits(),
        1000000,
        100000,
        100,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    append_js_task_key(keys, @host.client_task_fragment_node_id(fragment))
  }
  Ok(keys)
}

///|
#export_name("clientValuesHostCompiledPlanWire")
pub fn client_values_host_compiled_plan_wire(
  value : @host.ClientValuesCompilation,
) -> String {
  @publication.publication_contract_json(
    @host.client_values_compilation_compiled_plan(value),
  )
}

///|
pub fn client_values_host_result_names(
  value : @host.ClientValuesCompilation,
) -> Array[String] {
  @host.client_values_compilation_result_names(value)
}

///|
pub(all) enum ClientValuesHostTaskResultSchemaIssue {
  MissingResult
  Root(@host.ClientDirectResultRootIssue)
  Schema(@host.ClientTaskOutputSchemaIssue)
}

///|
#external
type JsTaskResultSchemaFacts

///|
extern "js" fn make_js_task_result_schema_facts(
  cid : String,
  wire : String,
) -> JsTaskResultSchemaFacts =
  #|(cid, wire) => [cid, wire]

///|
extern "js" fn append_js_task_result_schema_field(
  facts : JsTaskResultSchemaFacts,
  field : String,
) -> Unit =
  #|(facts, field) => { facts[facts.length] = field; }

///|
#export_name("clientValuesHostTaskResultSchema")
pub fn client_values_host_task_result_schema(
  prepared : @host.PreparedClientProgram,
  result : Int32,
) -> Result[JsTaskResultSchemaFacts, ClientValuesHostTaskResultSchemaIssue] {
  let schema = match
    @host.issue_prepared_client_result_schema(prepared, result, {
      max_fields: 100,
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
    }) {
    Ok(schema) => schema
    Err(issue) => return Err(Schema(issue))
  }
  let facts = make_js_task_result_schema_facts(
    @execution.relation_schema_cid(schema),
    @execution.relation_schema_wire(schema),
  )
  for field in @execution.relation_schema_field_names(schema) {
    append_js_task_result_schema_field(facts, field)
  }
  Ok(facts)
}

///|
#export_name("clientValuesHostTaskExecutionShape")
pub fn client_values_host_task_execution_shape(
  prepared : @host.PreparedClientProgram,
) -> FixedArray[Int32] {
  let graph = @host.prepared_client_graph(prepared)
  [@strategy.graph_task_count(graph), @strategy.graph_captured_prefix(graph)]
}

///|
/// The complete checked Result inventory for the single Values task. The
/// flattened triples are name, CID and canonical body in declaration order.
/// These identities do not authorize publication or payload access.
pub fn client_values_host_result_definitions(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientValuesCompilation,
) -> Result[Array[String], @publication.PublicationInventoryIssue] {
  let names = @host.client_values_compilation_result_names(compilation)
  let tasks : Array[Int32] = []
  for _ in names {
    tasks.push(0)
  }
  let inventory = match
    @publication.prepare_checked_publication_inventory(
      @host.prepared_client_identity(prepared).program_definition_cid,
      names,
      tasks,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let definitions : Array[String] = []
  for index = 0; index < names.length(); index = index + 1 {
    let name = match
      @publication.checked_publication_inventory_name(inventory, index) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let cid = match
      @publication.checked_publication_inventory_definition_cid(
        inventory, index,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let wire = match
      @publication.checked_publication_inventory_definition_json(
        inventory, index,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    definitions.push(name)
    definitions.push(cid)
    definitions.push(wire)
  }
  Ok(definitions)
}

///|
pub fn client_values_host_task_result_definitions(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientTaskCompilation,
) -> Result[Array[String], @publication.PublicationInventoryIssue] {
  let names = @host.client_task_compilation_result_names(compilation)
  let graph = @host.prepared_client_graph(prepared)
  let tasks : Array[Int32] = []
  for index in 0..<names.length() {
    guard @strategy.graph_result_task(graph, index) is Some(task) else {
      return Err(@publication.PublicationInventoryIssue::InvalidTask(index))
    }
    tasks.push(task)
  }
  let inventory = match
    @publication.prepare_checked_publication_inventory(
      @host.prepared_client_identity(prepared).program_definition_cid,
      names,
      tasks,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let definitions : Array[String] = []
  for index in 0..<names.length() {
    let name = match
      @publication.checked_publication_inventory_name(inventory, index) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let cid = match
      @publication.checked_publication_inventory_definition_cid(
        inventory, index,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let wire = match
      @publication.checked_publication_inventory_definition_json(
        inventory, index,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    definitions.push(name)
    definitions.push(cid)
    definitions.push(wire)
  }
  Ok(definitions)
}

///|
/// Form the acquired task Invocation from one completed, checked source
/// observation. The physical Host remains responsible for issuing the source
/// evidence from its live capture and for current provider authorization.
pub fn client_values_host_issue_task_invocation(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  source_evidence_wire : String,
  input_logical_wire : String,
  source_ref : String,
  source_contract_cid : String,
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Array[String], @publication.RunEvidenceValueIssue] {
  let (observation, invocation) = match
    @host.issue_client_task_invocation(
      prepared, compilation, admission, run_definition, source_evidence_wire, input_logical_wire,
      source_ref, source_contract_cid, authority_scope_cid, data_policy_cid, capture_started_at,
      capture_completed_at, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok([
    @publication.run_evidence_value_identity(observation),
    @publication.run_evidence_value_json(observation),
    @publication.publication_contract_identity(invocation),
    @publication.publication_contract_json(invocation),
  ])
}

///|
#export_name("clientValuesHostAdmitRunEvidenceValue")
pub fn client_values_host_admit_run_evidence_value(
  name : String,
  wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.RunEvidenceValue, @publication.RunEvidenceValueIssue] {
  @publication.admit_run_evidence_value(
    name, wire, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientValuesHostRunEvidenceValueIdentity")
pub fn client_values_host_run_evidence_value_identity(
  value : @publication.RunEvidenceValue,
) -> String {
  @publication.run_evidence_value_identity(value)
}

///|
#export_name("clientValuesHostSourceFreeRequestIdentity")
pub fn client_values_host_source_free_request_identity(
  prepared : @host.PreparedClientProgram,
  authority_scope_cid : String,
  caller_request_id : String,
) -> Result[@host.ClientRequestIdentity, @host.ClientRequestIdentityIssue] {
  @host.prepare_source_free_client_request_identity(
    prepared, authority_scope_cid, caller_request_id,
  )
}

///|
#export_name("clientValuesHostRequestProgramCid")
pub fn client_values_host_request_program_cid(
  identity : @host.ClientRequestIdentity,
) -> String {
  @host.client_request_program_cid(identity)
}

///|
pub(all) enum ClientValuesHostRunAdmissionIssue {
  Prepared(@publication.RunEvidenceValueIssue)
  Authorization(@publication.RunEvidenceValueIssue)
  Binding(@publication.RunPublicationAdmissionIssue)
}

///|
/// Host policy remains external. Once the Host has authorized this exact
/// caller, the shared owner issues and checks both linked evidence values.
pub struct ClientValuesHostAllowedRun {
  prepared_wire : String
  authorization_wire : String
  admission : @publication.RunPublicationAdmission
}

///|
#export_name("clientValuesHostIssueAllowedRun")
pub fn client_values_host_issue_allowed_run(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientValuesCompilation,
  execution_context_cid : String,
  host_policy_cid : String,
  expires_at : String,
) -> Result[ClientValuesHostAllowedRun, ClientValuesHostRunAdmissionIssue] {
  let template = @host.client_values_compilation_template(compilation)
  let plan = @host.client_values_compilation_compiled_plan(compilation)
  client_values_host_issue_allowed_run_with_compilation(
    prepared, template, plan, execution_context_cid, host_policy_cid, expires_at,
  )
}

///|
#export_name("clientValuesHostIssueAllowedTaskRun")
pub fn client_values_host_issue_allowed_task_run(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientTaskCompilation,
  execution_context_cid : String,
  host_policy_cid : String,
  expires_at : String,
) -> Result[ClientValuesHostAllowedRun, ClientValuesHostRunAdmissionIssue] {
  client_values_host_issue_allowed_run_with_compilation(
    prepared,
    @host.client_task_compilation_template(compilation),
    @host.client_task_compilation_compiled_plan(compilation),
    execution_context_cid,
    host_policy_cid,
    expires_at,
  )
}

///|
fn client_values_host_issue_allowed_run_with_compilation(
  prepared : @host.PreparedClientProgram,
  template : @publication.RunEvidenceValue,
  plan : @publication.PublicationContract,
  execution_context_cid : String,
  host_policy_cid : String,
  expires_at : String,
) -> Result[ClientValuesHostAllowedRun, ClientValuesHostRunAdmissionIssue] {
  let (prepared_value, authorization) = match
    @host.issue_client_allowed_run_evidence(
      template, plan, execution_context_cid, host_policy_cid, expires_at,
    ) {
    Ok(values) => values
    Err(Prepared(issue)) => return Err(Prepared(issue))
    Err(Authorization(issue)) => return Err(Authorization(issue))
  }
  let admission = match
    @host.admit_prepared_client_run_publication(
      prepared, template, prepared_value, authorization, plan,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Binding(issue))
  }
  Ok({
    prepared_wire: @publication.run_evidence_value_json(prepared_value),
    authorization_wire: @publication.run_evidence_value_json(authorization),
    admission,
  })
}

///|
#export_name("clientValuesHostAllowedRunPreparedWire")
pub fn client_values_host_allowed_run_prepared_wire(
  value : ClientValuesHostAllowedRun,
) -> String {
  value.prepared_wire
}

///|
#export_name("clientValuesHostAllowedRunAuthorizationWire")
pub fn client_values_host_allowed_run_authorization_wire(
  value : ClientValuesHostAllowedRun,
) -> String {
  value.authorization_wire
}

///|
#export_name("clientValuesHostAllowedRunAdmission")
pub fn client_values_host_allowed_run_admission(
  value : ClientValuesHostAllowedRun,
) -> @publication.RunPublicationAdmission {
  value.admission
}

///|
pub(all) enum ClientValuesHostSourceFreeDefinitionIssue {
  Definition(@publication.RunPublicationAdmissionIssue)
  Binding(@host.ClientValuesRunBindingIssue)
}

///|
/// Issue only when the checked Program has no captured Run-start inputs.
#export_name("clientValuesHostIssueSourceFreeRunDefinition")
pub fn client_values_host_issue_source_free_run_definition(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientValuesCompilation,
  admission : @publication.RunPublicationAdmission,
  scope_id : String,
  run_id : String,
  created_at : String,
  valid_until : String,
) -> Result[
  @publication.PublicationContract,
  ClientValuesHostSourceFreeDefinitionIssue,
] {
  let definition = match
    @publication.issue_run_definition(
      admission,
      scope_id,
      run_id,
      @publication.empty_initial_input_artifact_set_cid(),
      created_at,
      valid_until,
      100000,
      10000,
      100,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Definition(issue))
  }
  match
    @host.bind_source_free_client_values_run(
      prepared, compilation, admission, definition,
    ) {
    Ok(_) => Ok(definition)
    Err(issue) => Err(Binding(issue))
  }
}

///|
pub(all) enum ClientValuesHostTaskDefinitionIssue {
  Definition(@publication.RunPublicationAdmissionIssue)
  Binding(@host.ClientTaskRunBindingIssue)
}

///|
/// Later provider capture is distinct from the empty Run-start Artifact set.
#export_name("clientValuesHostIssueTaskRunDefinition")
pub fn client_values_host_issue_task_run_definition(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  scope_id : String,
  run_id : String,
  created_at : String,
  valid_until : String,
) -> Result[
  @publication.PublicationContract,
  ClientValuesHostTaskDefinitionIssue,
] {
  let definition = match
    @publication.issue_run_definition(
      admission,
      scope_id,
      run_id,
      @publication.empty_initial_input_artifact_set_cid(),
      created_at,
      valid_until,
      100000,
      10000,
      100,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Definition(issue))
  }
  match
    @host.bind_client_task_run(prepared, compilation, admission, definition) {
    Ok(_) => Ok(definition)
    Err(issue) => Err(Binding(issue))
  }
}

///|
#export_name("clientValuesHostRunDefinitionWire")
pub fn client_values_host_run_definition_wire(
  definition : @publication.PublicationContract,
) -> String {
  @publication.publication_contract_json(definition)
}

///|
#export_name("clientValuesHostRunDefinitionCid")
pub fn client_values_host_run_definition_cid(
  definition : @publication.PublicationContract,
) -> String {
  @publication.publication_contract_identity(definition)
}

///|
/// Project retained source-free Run materials through the existing owner.
#export_name("clientValuesHostIssueSourceFreeRunMaterials")
pub fn client_values_host_issue_source_free_run_materials(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientValuesCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  environment : @checked.CheckEnvironment,
  environment_wire : String,
  program : String,
  parameters_wire : String?,
) -> Result[String, @host.ClientValuesRunMaterialsIssue] {
  @host.issue_client_values_run_materials(
    prepared, compilation, admission, definition, environment, environment_wire,
    program, parameters_wire,
  )
}

///|
/// Project the original checked task Run without changing authorization,
/// identity, expiry or physical Source configuration.
#export_name("clientValuesHostIssueTaskRunMaterials")
pub fn client_values_host_issue_task_run_materials(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  environment : @checked.CheckEnvironment,
  environment_wire : String,
  program : String,
  parameters_wire : String?,
) -> Result[String, @host.ClientTaskRunMaterialsIssue] {
  @host.issue_client_task_run_materials(
    prepared, compilation, admission, definition, environment, environment_wire,
    program, parameters_wire,
  )
}

///|
#export_name("clientValuesHostDispatchCid")
pub fn client_values_host_dispatch_cid(
  request : @remote.DispatchRequest,
) -> String {
  @remote.dispatch_request_identity(request)
}

///|
#export_name("clientValuesHostDispatchWire")
pub fn client_values_host_dispatch_wire(
  request : @remote.DispatchRequest,
) -> Result[String, @remote.DispatchIssue] {
  @remote.dispatch_request_json(request)
}

///|
pub fn client_values_host_source_evidence_facts(
  prepared : @host.PreparedClientProgram,
  stage : Int32,
  source_index : Int32,
) -> Array[String]? {
  @host.prepared_client_source_evidence_facts(prepared, stage, source_index).map(
    @planning.query_source_evidence_fact_values,
  )
}

///|
#export_name("clientValuesHostTaskInputBinding")
pub fn client_values_host_task_input_binding(
  prepared : @host.PreparedClientProgram,
  task : Int32,
) -> Result[String, @host.ClientTaskDispatchIssue] {
  @host.prepare_client_task_input_binding(prepared, task).map(
    @remote.remote_input_binding_body,
  )
}

///|
#export_name("clientValuesHostPrepareTaskDispatch")
pub fn client_values_host_prepare_task_dispatch(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  request : @host.ClientRequestIdentity,
  task : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  site_key : String,
  site_generation : Int32,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
  obligations_cid : String,
  budget_cid : String,
  evidence_issuer_capability_cid : String,
  grant_cid : String,
) -> Result[@remote.DispatchRequest, @host.ClientTaskDispatchIssue] {
  @host.prepare_client_task_dispatch(
    prepared,
    compilation,
    admission,
    definition,
    request,
    task,
    task_attempt,
    dispatch_id,
    {
      site_key,
      site_generation,
      runtime_bundle_cid,
      connector_registration,
      connector_revision,
      strategy_revision,
      obligations_cid,
      budget_cid,
      evidence_issuer_capability_cid,
      grant_cid,
    },
  )
}

///|
/// Portable publication contract admission for a Host or Store adapter.
/// Admission checks the canonical body and self identity; it grants no read
/// or publication authority.
#export_name("clientValuesHostAdmitPublicationContract")
pub fn client_values_host_admit_publication_contract(
  name : String,
  wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication.PublicationContract,
  @publication.PublicationContractIssue,
] {
  @publication.admit_publication_contract(
    name, wire, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientValuesHostPublicationContractIdentity")
pub fn client_values_host_publication_contract_identity(
  contract : @publication.PublicationContract,
) -> String {
  @publication.publication_contract_identity(contract)
}

///|
#export_name("clientValuesHostResultNames")
pub fn client_values_host_result_names__js(
  js_arg_0 : @host.ClientValuesCompilation,
) -> FixedArray[String] {
  let js_boundary_export_result = client_values_host_result_names(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientValuesHostResultDefinitions")
pub fn client_values_host_result_definitions__js(
  js_arg_0 : @host.PreparedClientProgram,
  js_arg_1 : @host.ClientValuesCompilation,
) -> Result[FixedArray[String], @publication.PublicationInventoryIssue] {
  let js_boundary_export_result = client_values_host_result_definitions(
    js_arg_0, js_arg_1,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientValuesHostTaskResultDefinitions")
pub fn client_values_host_task_result_definitions__js(
  js_arg_0 : @host.PreparedClientProgram,
  js_arg_1 : @host.ClientTaskCompilation,
) -> Result[FixedArray[String], @publication.PublicationInventoryIssue] {
  let js_boundary_export_result = client_values_host_task_result_definitions(
    js_arg_0, js_arg_1,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientValuesHostIssueTaskInvocation")
pub fn client_values_host_issue_task_invocation__js(
  js_arg_0 : @host.PreparedClientProgram,
  js_arg_1 : @host.ClientTaskCompilation,
  js_arg_2 : @publication.RunPublicationAdmission,
  js_arg_3 : @publication.PublicationContract,
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : String,
  js_arg_8 : String,
  js_arg_9 : String,
  js_arg_10 : String,
  js_arg_11 : String,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
) -> Result[FixedArray[String], @publication.RunEvidenceValueIssue] {
  let js_boundary_export_result = client_values_host_issue_task_invocation(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7,
    js_arg_8, js_arg_9, js_arg_10, js_arg_11, js_arg_12, js_arg_13, js_arg_14,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientValuesHostSourceEvidenceFacts")
pub fn client_values_host_source_evidence_facts__js(
  js_arg_0 : @host.PreparedClientProgram,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
) -> FixedArray[String]? {
  let js_boundary_export_result = client_values_host_source_evidence_facts(
    js_arg_0, js_arg_1, js_arg_2,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}
