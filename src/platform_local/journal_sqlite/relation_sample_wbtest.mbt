///|
#cfg(target="js")
test "Sample point reads preserve run isolation and retired ordinal custody" {
  let root = new_pager_fixture()
  defer close_pager_fixture(root)
  let journal = LocalJournalSqlite::open(root + "/journal.sqlite3", true, 100).unwrap()
  defer journal.close()
  let run = "sha256:" + "1".repeat(64)
  let other = "sha256:" + "2".repeat(64)
  let port = "sha256:" + "a".repeat(64)
  let generation = "sha256:" + "b".repeat(64)
  let reference = "sha256:" + "c".repeat(64)
  assert_true(journal.sample_append_position(run, generation) is Err(_))
  assert_true(journal.transaction_step(@host.BeginImmediate).result is Ok(_))
  journal.initialize_combined_catalog().unwrap()
  assert_eq(journal.sample_append_position(run, generation).unwrap(), (0L, 0L))
  let key = run + "/" + reference
  let retired = @host.encode_client_relation_sample_adoption(
    {
      run_definition_cid: run,
      sample_ref_cid: reference,
      output_port_id: port,
      source_generation_cid: generation,
      original_capture_cid: "sha256:" + "d".repeat(64),
      emission_provenance_cid: "sha256:" + "e".repeat(64),
      expires_at: 1L,
      journal_receipt_ordinal: 1L,
      run_receipt_ordinal: 1L,
    },
    b"receipt",
    None,
  ).unwrap()
  ignore(
    journal
    .mutate_record(
      @batch.InsertRecord,
      { namespace_name: @host.CLIENT_RELATION_SAMPLE_ADOPTIONS, key, },
      retired,
      retired.length().to_int64(),
    )
    .unwrap(),
  )
  assert_true(
    journal.sample_append_position(run, generation) is Err(OriginalChanged),
  )
  assert_eq(
    journal.sample_append_position(other, generation).unwrap(),
    (1L, 0L),
  )
  assert_eq(journal.sample_append_position(run, other).unwrap(), (1L, 1L))
  assert_eq(journal.sample_port_keys(run, port).unwrap(), [key])
  assert_eq(journal.sample_port_keys(other, port).unwrap(), [])
  assert_true(journal.transaction_step(@host.Rollback).result is Ok(_))
}
