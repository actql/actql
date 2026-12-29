///|
fn verify_original_values_journal_rows(
  first : ClientLocalNodeValuesAdmission,
  installed : ClientLocalNodeValuesInstalledPolicy,
  policy : ClientLocalRunPolicyOriginal,
) -> Unit raise {
  let (preparing, reference, request, definition, _, observation) = client_local_node_values_admission_originals(
    first,
  )
  let publication_namespace = "local-results"
  let store_authority = "sha256:" + "d".repeat(64)
  let binding = select_client_local_node_values_publication_binding(
    definition, publication_namespace, store_authority, 9007199254740993UL, 18446744073709551615UL,
  ).unwrap()
  assert_true(
    @publication.run_definition_namespace(definition) !=
    Some(publication_namespace),
  )
  assert_eq(
    binding.body,
    "[\"local-results\",\"" +
    store_authority +
    "\",\"9007199254740993\",\"18446744073709551615\"]",
  )
  assert_true(
    select_client_local_node_values_publication_binding(
      definition, "", store_authority, 7UL, 9UL,
    )
    is None,
  )
  assert_true(
    select_client_local_node_values_publication_binding(
      definition,
      publication_namespace,
      "sha256:" + "D".repeat(64),
      7UL,
      9UL,
    )
    is None,
  )
  let publication_policy = encode_client_source_free_policy_originals(
    installed.result_policy,
  ).unwrap()
  let append = prepare_client_run_journal_initial_append(
    request,
    definition,
    (0, 2L),
    local_run_policy_originals=Some(
      @utf8.decode(client_local_run_policy_original_body(policy)),
    ),
    run_observation_originals=Some(observation.wire().unwrap()),
    publication_policy_originals=Some(publication_policy),
    publication_binding=Some(binding.body),
  ).unwrap()
  let (issued, run) = append.admission_writes()
  let issued = issued.physical()
  let run = run.physical()
  assert_eq(
    (
      issued.target.namespace_name,
      issued.target.key,
      issued.expected_revision,
      issued.body,
    ),
    ("client_run_custody", "issued", Some(2L), b"1"),
  )
  assert_eq(
    (run.target.namespace_name, run.target.key, run.expected_revision),
    ("client_runs", client_request_scope_cid(request), None),
  )
  let run_row = inventory_row(run.target.key, run.body)
  let (stored, _, _) = decode_client_run_journal_row_with_retained_identity(
    run_row.body,
    request,
    definition,
    require_retained_identity=true,
  ).unwrap()
  assert_eq(
    stored.publication_policy_originals,
    Some(source_free_policy_originals_wire),
  )
  verify_node_values_committed_context(
    first,
    run_row,
    installed,
    publication_namespace,
    store_authority,
    binding.body,
  )
  let locators = prepare_client_saved_run_locators(
    reference,
    request,
    definition,
    _ => Ok(None),
    _ => Err("unexpected existing locator"),
  ).unwrap()
  let (_, by_id, by_definition) = locators.first_insertions().unwrap()
  let (_, locator_body) = client_saved_run_reference_locator(
    reference, request, definition,
  ).unwrap()
  assert_eq(by_id.body, locator_body)
  assert_eq(by_definition.body, locator_body)
  verify_local_saved_run_original(first, installed, [
    (
      issued.target.namespace_name,
      inventory_row(issued.target.key, issued.body, revision=3L),
    ),
    (run.target.namespace_name, run_row),
    (
      by_definition.target.namespace_name,
      inventory_row(by_definition.target.key, by_definition.body),
    ),
    ("client_submitted_intents", preparing),
    (by_id.target.namespace_name, inventory_row(by_id.target.key, by_id.body)),
  ])
}
