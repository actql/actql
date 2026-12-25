///|
test "Direct Effect custody checks the complete prepared witness without opening a continuation" {
  let fixture = checkpoint_reconciliation_fixture()
  let limits = checkpoint_reconciliation_limits()
  let preview = admit_client_effect_review_checkpoint_preview(
    fixture.checkpoint,
    fixture.allowed,
    fixture.definition,
    fixture.checkpoint.wire,
    fixture.preview_wire,
    limits,
  ).unwrap()
  let run = {
    ..journal_encoding_original(),
    definition: fixture.definition,
    publication_binding: Some("original publication binding"),
    effect_material_originals: Some("retained original materials"),
    dispatch_reserved: true,
    physical_start_claimed: true,
  }
  let scope = client_request_logical_scope(run.request)
  let preview_cid = @publication.effect_preview_semantic_identity(preview)
  let correlation = @publication.effect_preview_row_correlation_wire(
    preview, 0, 0,
  ).unwrap()
  let key = @effect.prepare_effect_dispatch_key(
    scope, preview_cid, correlation, 4096, 256, 16,
  ).unwrap()
  let locator = @effect.prepare_logical_item_locator(
    scope, "original-program", "original-unit", "save", correlation, 512, 4096, 256,
    16,
  ).unwrap()
  fn cid(digit : String) -> String {
    "sha256:" + digit.repeat(64)
  }
  let basis = @effect.prepare_effect_ledger_basis(
    scope,
    locator,
    key,
    cid("3"),
    @publication.effect_preview_member_identity(preview, 0).unwrap(),
    cid("5"),
    cid("6"),
    cid("7"),
    "unavailable",
    cid("8"),
    cid("9"),
  ).unwrap()
  let original = inventory_row(
    client_request_scope_cid(run.request),
    client_run_journal_row_body(run).unwrap(),
    revision=7L,
  )
  let prepared = prepare_direct_effect_ledger_for_run(
    original,
    run,
    None,
    run.publication_binding.unwrap(),
    preview,
    cid("c"),
    [{ locator, key, basis, }],
    (_, _, _, _) => Ok(()),
  ).unwrap()
  let rows = prepared.write.mutations
    .iter()
    .map(mutation => {
      (
        mutation.target.namespace_name,
        inventory_row(mutation.target.key, mutation.body),
      )
    })
    .collect()
  let read = (table, key, _) => inventory_read(rows, table, key)
  let fund = (_, _, _) => Ok(())
  let entries = confirm_client_direct_effect_ledger_custody(
    run,
    prepared.witness,
    read,
    fund,
  ).unwrap()
  assert_eq(entries.length(), 1)
  assert_true(entries[0].state is @effect.Prepared)
  assert_true(
    confirm_client_direct_effect_ledger_custody(
      run,
      prepared.witness,
      (table, key, limit) => {
        if table == CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE {
          Ok(None)
        } else {
          read(table, key, limit)
        }
      },
      fund,
    )
    is Err(DispatchOriginalChanged),
  )
  assert_true(
    confirm_client_direct_effect_ledger_custody(
      run,
      { ..prepared.witness, revision: 1L, },
      read,
      fund,
    )
    is Err(DispatchOriginalChanged),
  )
  assert_true(
    confirm_client_direct_effect_ledger_custody(
      { ..run, physical_start_claimed: false, },
      prepared.witness,
      read,
      fund,
    )
    is Err(DispatchOriginalChanged),
  )
}
