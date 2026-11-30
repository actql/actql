///|
test "Model waiting requires the exact original Run and commits one scoped locator" {
  let account = Ref(evidence_account(@authorization.Allow))
  let at = "2026-10-02T00:00:00.000Z"
  let (active, prepared, _, prefix_work) = entry_gate_fixture(
    Ref(0),
    account,
    Ref(at),
    Ref(Some(egress_fixture_observation())),
  )
  let run = active.run_binding.unwrap()
  let publication = @publication_host.client_compiled_run_admission(
    run.compiled,
  )
  let scope = @model.prepared_model_scope(prepared).unwrap()
  let (run_id, definition_cid, unit_id) = @publication.model_invocation_scope_run(
    scope,
  )
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  let field_cid = "sha256:" + "a".repeat(64)
  let review = @publication.seal_run_evidence_value(
    "run_review_projection",
    fixture_canonical(
      Json::object({
        "version": Json::string("actql-run-review-projection/0.1"),
        "prepared_invocation_cid": Json::string(
          @publication.model_invocation_scope_prepared_cid(scope),
        ),
        "execution_context_cid": Json::string(
          @publication.run_publication_execution_context(publication),
        ),
        "host_policy_cid": Json::string(
          @publication.run_publication_host_policy(publication),
        ),
        "approval_claims": Json::array([
          Json::string("invocation_scope_approved"),
        ]),
        "authoring_context_cid": Json::string(field_cid),
        "redaction_policy_cid": Json::string(field_cid),
        "sensitivity": Json::string("restricted"),
        "retention_class": Json::string("approval-evidence"),
        "encryption_required": Json::boolean(true),
        "expires_at": Json::string("2026-10-04T00:00:00.000Z"),
        "displayed_scope": Json::object({
          "model_invocation_scope_cid": Json::string(scope_cid),
          "model_call_slot_cids": Json::array(
            @publication.model_invocation_scope_slots(scope).map(Json::string),
          ),
        }),
        "displayed_authoring_context": Json::array([]),
      }),
    ),
    65536,
    4096,
    64,
  ).unwrap()
  let checkpoint = @checkpoint.seal_checkpoint(
    {
      checkpoint_id: "model-original",
      continuation_state_cid: field_cid,
      subject: @checkpoint.RunUnit(
        run_id~,
        unit_id~,
        run_definition_cid=definition_cid,
      ),
      phase: Preflight,
      kind: ModelInvocation,
      required_artifact_cid: scope_cid,
      review_projection_cid: @publication.run_evidence_value_identity(review),
      requirements: [InvocationScopeApproved],
      reason_code: "delegated_decision_deferred",
      human_summary: "Approve fixed Model calls",
      created_at: at,
      expires_at: "2026-10-03T00:00:00.000Z",
    },
    { max_wire_bytes: 65536, max_nodes: 4096, max_depth: 64, },
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    active.prepared.unwrap(),
    field_cid,
    "waiting-original",
  ).unwrap()
  let body = @publication_host.client_run_journal_row_body(
    {
      request,
      definition: run.definition,
      dispatch_reserved: true,
      physical_start_claimed: true,
      cancellation_head: None,
      publication_binding: Some("retained-publisher-binding"),
      publication_policy_originals: None,
      effect_material_originals: None,
      task_materials_cid: None,
      checkpoint: None,
    },
    local_run_policy_originals=Some("{}"),
    run_observation_originals=Some("{}"),
  ).unwrap()
  let before : @publication_host.ClientJournalPhysicalRow = {
    key: @publication_host.client_request_scope_cid(request),
    revision: 2L,
    body,
  }
  let prepare = (
    before : @publication_host.ClientJournalPhysicalRow,
    current : () -> Bool,
  ) => {
    @publication_host.prepare_client_model_waiting_checkpoint_write(
      request,
      run.compiled,
      run.definition,
      before,
      checkpoint,
      scope,
      review,
      {
        authorization_context_cid: field_cid,
        environment_binding_cid: field_cid,
      },
      at,
      current,
      _ => Ok(()),
      () => true,
      (_, _, _) => Ok(()),
    )
  }
  assert_true(prepare(before, () => false) is Err(@publication_host.NotCurrent))
  assert_true(
    prepare({ ..before, key: "foreign", }, () => true)
    is Err(@publication_host.ForeignOriginal),
  )
  let plan = prepare(before, () => true).unwrap()
  let (original, mutations) = @publication_host.client_model_waiting_checkpoint_storage(
    plan,
  )
  assert_eq(original.row.body, before.body)
  assert_eq(mutations.length(), 2)
  assert_eq(mutations[0].target.namespace_name, "client_runs")
  assert_eq(mutations[0].expected_revision, Some(2L))
  assert_eq(mutations[1].target.namespace_name, "client_checkpoint_id_index")
  assert_eq(
    mutations[1].target.key,
    @publication_host.client_checkpoint_locator_key(field_cid, "model-original"),
  )
  assert_eq(mutations[1].expected_revision, None)
  let (restored, policy, observation) = @publication_host.decode_client_run_journal_row_with_retained_identity(
    mutations[0].body,
    request,
    run.definition,
    require_retained_identity=true,
  ).unwrap()
  assert_eq(restored.publication_binding, Some("retained-publisher-binding"))
  assert_eq(policy, Some("{}"))
  assert_eq(observation, Some("{}"))
  assert_true(restored.checkpoint is Some(_))
  let points = Ref(0)
  let confirm = (locator_revision : Int64) => {
    @publication_host.confirm_client_model_waiting_checkpoint_write(
      plan,
      (namespace_name, key, extent) => {
        let index = points.val
        points.val += 1
        let mutation = mutations[index]
        if namespace_name != mutation.target.namespace_name ||
          key != mutation.target.key ||
          extent != mutation.body.length().to_int64() {
          return Err(7)
        }
        Ok(
          Some({
            key,
            revision: if index == 0 {
              3L
            } else {
              locator_revision
            },
            body: mutation.body,
          }),
        )
      },
      9,
    )
  }
  let observed = confirm(0L).unwrap()
  assert_eq(observed.artifact.checkpoint_cid, checkpoint.checkpoint_cid)
  assert_true(observed.state.status == @publication.WaitingCheckpoint)
  assert_eq(points.val, 2)
  points.val = 0
  assert_true(confirm(1L) is Err(9))
  assert_eq(points.val, 2)
  cancel(active) |> ignore
  assert_true(fixture_finish(active, initial_work=prefix_work) is Stopped(_))
  assert_true(cleanup(active).unwrap())
}
