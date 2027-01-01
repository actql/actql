///|
#cfg(target="native")
test "Journal Run decoding shares the original Read with returned Model scratch and retained proof" {
  let construction = @host.RunJournalParse(131072)
  let (decode, _) = @host.client_run_journal_decode_construction(construction).unwrap()
  // The fixture starts with a 64 KiB Read and a 64 KiB bootstrap reservation.
  let initial = 2L * 65536L
  let scratch = 65536L
  let proof = 8192L
  for short in [0L, 1L] {
    let fixture = journal_metadata_original_read_fixture(
      retained_limit=initial + decode + scratch + proof - short,
      journal_name="model-scratch-proof-" + short.to_string(),
    )
    defer account_original_read_close_fixture(fixture)
    let original = fixture.original
    let result = original.stage(@arena.HostRead, () => {
      fixture.host
      .prepare_domain_original_read_reusable_construction(
        fixture.read,
        scratch,
        proof,
        1L,
      )
      .map_err(issue => OriginalResources(@arena.Read(issue)))
      .bind(_ => {
        // A returned frame can be borrowed again, while the first Call's
        // cancellation proof remains in this already entered Read.
        fixture.host
        .prepare_domain_original_read_reusable_construction(
          fixture.read,
          scratch,
          0L,
          1L,
        )
        .map_err(issue => OriginalResources(@arena.Read(issue)))
      })
      .bind(_ => {
        let queries = fixture.queries()
        match queries.prepare_run_decode(construction) {
          Ok(_) => Ok(())
          Err(_) => Err(queries.failure.unwrap())
        }
      })
    })
    if short == 0L {
      result.unwrap()
    } else {
      assert_true(
        result
        is Err(
          OriginalResources(
            @arena.Read(
              @arena.Domain(
                @bootstrap.Accounting(
                  @resources.Resource(@resources.RetentionLimit),
                ),
              )
              | @arena.Read(@resources.Resource(@resources.RetentionLimit)),
            ),
          ),
        ),
      )
    }
  }
}
