///|
/// Checked identities of one selected file Effect. Rows and permissions are
/// supplied by the same owner in their original order.
pub(all) struct ClientEffectFilePreviewMemberDraft {
  effect_id : String
  effect_kind : String
  target : String
  mapping : String
  mapping_cid : String
  effect_identity_cid : String
  source_result : String
  result_artifact_cid : String
  binding_cid : String
  authority_scope_cid : String
  capabilities : ClientEffectFilePreviewIdentity
  on_item_failure : String
  resource_kind : String
  plan_cid : String?
  count : Int32
}

///|
fn[T] project_client_effect_file_preview_member(
  fields : ClientEffectFilePreviewMemberDraft,
  pending : String,
  changes : T,
  permissions : T,
  empty : T,
  unexecuted : T,
  text : (String) -> T,
  integer : (Int32) -> T,
  object : (Array[(String, T)]) -> T,
) -> T {
  let entries = [
    ("approval", text("required")),
    ("authority_scope_cid", text(fields.authority_scope_cid)),
    ("capability_evidence_cid", text(fields.capabilities.capability_cid)),
    ("changes", changes),
    ("count", integer(fields.count)),
    ("effect_id", text(fields.effect_id)),
    ("effect_identity_cid", text(fields.effect_identity_cid)),
    ("effect_kind", text(fields.effect_kind)),
    ("effect_member_preview_cid", text(pending)),
    ("executed", unexecuted),
    ("mapping", text(fields.mapping)),
    ("max_items", integer(fields.count)),
    ("on_item_failure", text(fields.on_item_failure)),
    ("preview_strength", text("full_diff")),
    ("required_permissions", permissions),
    ("resolved_mapping_contract_cid", text(fields.mapping_cid)),
    ("result_artifact_cid", text(fields.result_artifact_cid)),
    ("row_order", empty),
    ("source_binding_cid", text(fields.binding_cid)),
    ("source_result", text(fields.source_result)),
    ("target", text(fields.target)),
    (
      "write_footprint",
      object([
        ("kind", text("opaque")),
        ("provider_boundary_cid", text(fields.binding_cid)),
        ("provider_namespace", text("local-mock-file")),
        ("provider_object_identity_cids", empty),
        (
          "resource_identity_scheme_cid",
          text(fields.capabilities.resource_identity_cid),
        ),
        ("resource_kind", text(fields.resource_kind)),
      ]),
    ),
  ]
  if fields.plan_cid is Some(plan) {
    entries.insert(9, ("effect_plan_logical_cid", text(plan)))
  }
  object(entries)
}

///|
pub fn client_effect_file_preview_member_json(
  fields : ClientEffectFilePreviewMemberDraft,
  pending : String,
  changes : Array[Json],
  permissions : Json,
) -> Json {
  project_client_effect_file_preview_member(
    fields,
    pending,
    Json::array(changes),
    permissions,
    Json::array([]),
    Json::boolean(false),
    Json::string,
    count => Json::number(count.to_double()),
    file_preview_json_object,
  )
}

///|
/// Immutable original identities and evidence selected for one whole Preview.
pub(all) struct ClientEffectFilePreviewDraftHeader {
  check_environment_cid : String
  compiled_plan_cid : String
  invocation_cid : String
  program_definition_cid : String
  program_semantics_cid : String
  run_cid : String
  pending_cid : String
  barriers : Array[String]
  model_task : String?
  model_invocations : Array[String]
  model_responses : Array[String]
}

///|
fn[T] project_client_effect_file_preview_draft(
  header : ClientEffectFilePreviewDraftHeader,
  authoring : T,
  effects : T,
  text : (String) -> T,
  strings : (Array[String]) -> T,
  flag : (Bool) -> T,
  object : (Array[(String, T)]) -> T,
) -> T {
  object([
    ("authoring_context", authoring),
    ("barrier_provenance_cids", strings(header.barriers)),
    ("check_environment_cid", text(header.check_environment_cid)),
    ("compiled_plan_cid", text(header.compiled_plan_cid)),
    ("effect_preview_cid", text(header.pending_cid)),
    ("effects", effects),
    ("encryption_required", flag(true)),
    ("executed", flag(false)),
    ("invocation_cid", text(header.invocation_cid)),
    ("model_derived", flag(header.model_task is Some(_))),
    ("model_invocation_evidence_cids", strings(header.model_invocations)),
    ("model_response_artifact_cids", strings(header.model_responses)),
    (
      "model_task_contract_cids",
      strings(
        match header.model_task {
          Some(task) => [task]
          None => []
        },
      ),
    ),
    ("program_definition_cid", text(header.program_definition_cid)),
    ("program_semantics_cid", text(header.program_semantics_cid)),
    ("retention_class", text("authority-evidence")),
    ("run_identity_cid", text(header.run_cid)),
    ("sensitivity", text("private")),
    ("version", text("actql-effect-preview/0.1")),
  ])
}

///|
pub fn client_effect_file_preview_draft_json(
  header : ClientEffectFilePreviewDraftHeader,
  authoring : Json,
  effects : Array[Json],
) -> Json {
  project_client_effect_file_preview_draft(
    header,
    authoring,
    Json::array(effects),
    Json::string,
    names => Json::array(names.map(Json::string)),
    Json::boolean,
    file_preview_json_object,
  )
}
