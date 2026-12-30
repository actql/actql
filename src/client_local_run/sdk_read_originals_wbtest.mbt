///|
let submitted_rows_reference_wire : String =
  #|{"epoch":{"authenticator":"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","authorityScopeCid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","epochNonce":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","expiresAt":2000,"notBefore":1000,"version":"actql-submission-epoch/0.1"},"nonce":"original-submit"}

///|
// The shared saved-read tests consume a real validated Task publication.
// No Local adapter creates an attempt or decides the delivery outcome.
priv struct SDKReadFixture {
  plan : TaskFixture
  request : @publication.PublicationContract
  owner : @publication.PublicationCommitPreparation
  view : @publication.PublicationCommitReadView
  schema : String
  canonical_rows : Array[String]
  cleanup : () -> Unit raise
}

///|
fn sdk_read_fixture(row_count~ : Int32 = 1) -> SDKReadFixture raise {
  let (statement, rows) = match row_count {
    0 => ("SELECT n FROM UNNEST(ARRAY<INT64>[]) AS n", [])
    1 => ("SELECT 1 AS n", ["{\"n\":1}"])
    3 =>
      (
        "SELECT n FROM UNNEST([1,2,3]) AS n ORDER BY n",
        ["{\"n\":1}", "{\"n\":2}", "{\"n\":3}"],
      )
    _ => abort("Unsupported Result test row count")
  }
  let at = "2026-10-13T00:00:00.001Z"
  let mut saved = None
  exercise_source_free_named_publication(
    statement,
    rows,
    "[" + rows.join(",") + "]",
    ["n"],
    (name, _, _) => assert_eq(name, "answer"),
    prepare=Some(input => {
      plan(
        input,
        "sdk-original-run",
        created=at,
        expiry="2026-10-14T00:00:00.001Z",
      )
    }),
    capture=Some((plan, output, wire) => {
      let bootstrap = @host.client_local_product_sdk_bootstrap_originals(
        "/private/local", at,
      ).unwrap()
      let retention = @host.issue_client_local_run_retention_policy(
        bootstrap.profile,
        at,
      ).unwrap()
      let (observation, invocation) = @host.issue_client_compiled_source_free_task_invocation(
        plan.compiled,
        plan.definition,
        source_free_original_policy_cid,
        1048576,
        100000,
        64,
      ).unwrap()
      let definition = output.definition().unwrap()
      let authority = @host.client_request_authority_scope_cid(plan.request)
      output
      .issue_result_evidence(
        @publication.publication_contract_identity(plan.compiled.plan),
        [],
        @publication.publication_contract_identity(plan.definition),
        source_free_original_policy_cid,
        authority,
        1048576,
        100000,
        64,
      )
      .unwrap()
      let artifact = output
        .issue_artifact(invocation, retention, 1048576, 100000, 64)
        .unwrap()
      let manifest = @publication.issue_result_manifest(
        plan.definition,
        invocation,
        [definition],
        [artifact],
        1048576,
        100000,
        64,
      ).unwrap()
      let journal = @host.prepared_client_local_normalization_evidence(
        plan.prepared,
        @host.issue_prepared_client_local_normalization(plan.prepared).unwrap(),
      ).unwrap()
      let receipt = @publication.issue_effect_free_run_receipt(
        @host.client_compiled_run_admission(plan.compiled),
        plan.definition,
        invocation,
        observation,
        [definition],
        [artifact],
        manifest,
        journal,
        [],
        [],
        [],
        [],
        [],
        1048576,
        100000,
        64,
      ).unwrap()
      let snapshot = @publication.admit_captured_result_snapshot(
        definition,
        artifact,
        wire,
        ["n"],
        65536,
        4096,
        64,
      ).unwrap()
      let authoring = @host.issue_prepared_client_authoring_context(
        plan.prepared,
        1048576,
        100000,
        64,
      ).unwrap()
      let captured = @publication.issue_effect_free_captured_run(
        plan.definition,
        invocation,
        [definition],
        [artifact],
        manifest,
        receipt,
        [snapshot],
        [],
        authoring,
        [],
        1048576,
        100000,
        64,
      ).unwrap()
      let cid = (ch : String) => "sha256:" + ch.repeat(64)
      let schema = output.result_schema_wire().unwrap()
      let bytes = @utf8.encode(wire)
      let binding = @publication.issue_durable_result_binding(
        plan.definition,
        definition,
        invocation,
        artifact,
        output.ordering().unwrap(),
        retention,
        cid("1"),
        ["n"],
        schema,
        cid("2"),
        cid("4"),
        row_count.to_int64(),
        bytes.length().to_int64(),
        @sha.hex(bytes),
        1048576,
        100000,
        64,
      ).unwrap()
      let request = @publication.issue_publication_request(
        plan.definition,
        [definition],
        "local-results",
        authority,
        account(Allow).configuration_cid(),
        cid("4"),
        at,
        1048576,
        100000,
        64,
      ).unwrap()
      let attempt = @publication.issue_publication_attempt(
        request,
        plan.definition,
        "publication-attempt",
        cid("5"),
        None,
        "2026-10-13T00:00:01.000Z",
        1048576,
        100000,
        64,
      ).unwrap()
      let index = @publication.issue_public_index_entry(
        plan.definition,
        invocation,
        manifest,
        receipt,
        captured,
        [binding],
        request,
        attempt,
        "2026-10-13T00:00:03.000Z",
        1048576,
        100000,
        64,
      ).unwrap()
      let owner = @publication.start_effect_free_publication_commit_check(
        plan.definition,
        invocation,
        [definition],
        [artifact],
        [output.derivation().unwrap()],
        [output.ordering().unwrap()],
        [retention],
        [binding],
        manifest,
        receipt,
        captured,
        request,
        attempt,
        index,
        1048576,
        100000,
        64,
        1000000,
      )
      for _ in 0..<10000 {
        if owner.advance(16).unwrap().0 {
          break
        }
      }
      let view = owner.finish_view().unwrap()
      owner.begin_observed_commit(view, request, attempt, index).unwrap()
      for _ in 0..<10000 {
        if owner.advance_observed_commit(view, 16).unwrap().0 {
          break
        }
      }
      owner.finish_observed_commit(view).unwrap() |> ignore
      saved = Some({
        plan,
        request,
        owner,
        view,
        schema,
        canonical_rows: rows,
        cleanup: () => {
          owner.release_observed_commit(view).unwrap()
          owner.release_view(view).unwrap()
        },
      })
    }),
  )
  saved.unwrap()
}
