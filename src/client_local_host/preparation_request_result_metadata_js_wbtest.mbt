///|
test "READ metadata reconciles ended decode scratch to distinct actual retained roles and row overlap" {
  let input = [1]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let before = @resources.ledger_usage(owner.ledger)
  let capacity = owner.capacity
  reserve_request_result_read_metadata(owner, input, 256).unwrap()
  assert_eq(
    @resources.ledger_usage(owner.ledger).reserved_execution_bytes,
    44544L,
  )
  retain_request_result_metadata_data(owner, input, 0, 3, 128).unwrap()
  finish_request_result_metadata(owner, input).unwrap()
  // Actual three-node/128-unit holding: 3*(4*16+8*8+4*8) + 2*128 = 736.
  assert_eq(
    @resources.ledger_usage(owner.ledger).reserved_execution_bytes,
    736L,
  )
  reserve_request_result_read_metadata(owner, input, 128).unwrap()
  retain_request_result_metadata_data(owner, input, 1, 2, 64).unwrap()
  finish_request_result_metadata(owner, input).unwrap()
  reserve_request_result_read_metadata(owner, input, 128).unwrap()
  retain_request_result_metadata_data(owner, input, 2, 2, 64).unwrap()
  finish_request_result_metadata(owner, input).unwrap()
  // Equal DATA in another live role is not the same holding.
  assert_eq(
    @resources.ledger_usage(owner.ledger).reserved_execution_bytes,
    1632L,
  )
  release_request_result_metadata(owner, input, 1).unwrap()
  release_request_result_metadata(owner, input, 2).unwrap()
  assert_eq(
    @resources.ledger_usage(owner.ledger).reserved_execution_bytes,
    736L,
  )
  assert_eq(
    reserve_request_result_read(owner, input, 64, 128, 64, 32, 64).unwrap(),
    64,
  )
  reserve_request_result_read_metadata(owner, input, 64).unwrap()
  retain_request_result_metadata_data(owner, input, 3, 1, 32).unwrap()
  finish_request_result_metadata(owner, input).unwrap()
  assert_eq(grow_request_result_read_row(owner, input, 50).unwrap(), (64, 64))
  let grown = @resources.ledger_usage(owner.ledger)
  // Coheld roles: metadata736+224, schema32*160+8*64+64,
  // original128-byte frame with initial32-unit row, fixed budget controls,
  // 64-byte output window, and the grown64-unit/32-node row plus buffers.
  let expected = 736L +
    224L +
    (32L * 160L + 8L * 64L + 64L) +
    (128L * 24L + 2L * (64L + 128L) + 32L + 128L) +
    16L +
    64L * 29L +
    (32L * 160L + 12L * 64L + 2L * 64L + 32L + 32L * 64L)
  assert_eq(expected, 20240L)
  assert_eq(
    grown.reserved_retention_bytes - before.reserved_retention_bytes,
    expected,
  )
  assert_eq(grown.reserved_execution_bytes, expected)
  assert_eq(grown.live_reservations, before.live_reservations)
  assert_true(physical_equal(capacity, owner.capacity))
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).reserved_retention_bytes, 0L)
}

///|
test "READ long-string holding uses actual nodes and reuses each completed metadata decode peak" {
  let input = [1]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let before = @resources.ledger_usage(owner.ledger)
  reserve_request_result_read_metadata(owner, input, 100008).unwrap()
  retain_request_result_metadata_data(owner, input, 0, 2, 100001).unwrap()
  finish_request_result_metadata(owner, input).unwrap()
  let held = @resources.ledger_usage(owner.ledger)
  assert_eq(held.reserved_execution_bytes, 200322L)
  assert_true(
    retain_request_result_metadata_data(owner, input, 1, 2, 100001)
    is Err(WrongPhase),
  )
  assert_true(
    reserve_request_result_read_metadata(owner, [1], 32) is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), held)
  for _ in 0..<3 {
    reserve_request_result_read_metadata(owner, input, 32).unwrap()
    assert_eq(
      @resources.ledger_usage(owner.ledger).reserved_execution_bytes,
      205890L,
    )
    finish_request_result_metadata(owner, input).unwrap()
    assert_eq(@resources.ledger_usage(owner.ledger), held)
  }
  release_request_result_metadata(owner, input, 0).unwrap()
  let released = @resources.ledger_usage(owner.ledger)
  assert_eq(released.reserved_retention_bytes, before.reserved_retention_bytes)
  assert_eq(released.reserved_execution_bytes, before.reserved_execution_bytes)
  assert_eq(released.live_reservations, before.live_reservations)
  assert_eq(released.peak_retention_bytes, held.peak_retention_bytes)
  abort_request_preparation_after_cleanup(owner).unwrap()
}

///|
test "READ metadata one-byte-short refuses before changing original capacity or authorizing a held role" {
  let policy = client_local_resource_policy()
  let baseline = client_request_preparation_control_capacity(policy).unwrap().0
  let limits = client_local_preparation_initial_limits(policy).unwrap()
  let input = [1]
  let owner = begin_request_preparation(
    request_parent_fixture(
      input,
      initial_limits=Some({
        ..limits,
        retained_bytes: baseline + 2261L,
        execution_bytes: 2262L,
      }),
    ),
    input,
    policy,
  ).unwrap()
  let before = @resources.ledger_usage(owner.ledger)
  assert_true(
    reserve_request_result_read_metadata(owner, input, 13)
    is Err(Capacity(Resource(@resources.RetentionLimit))),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), before)
  assert_true(
    with_request_result_capture_scratch(owner, input, reserve => {
      guard !reserve(2262) else { abort("unfunded Capture was accepted") }
      false
    })
    is Err(Capacity(Resource(@resources.RetentionLimit))),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), before)
  assert_true(owner.phase == Open && owner.result_read is None)
  assert_true(
    retain_request_result_metadata_data(owner, input, 0, 1, 1)
    is Err(WrongPhase),
  )
  assert_true(
    reserve_request_result_read_metadata(owner, input, -1) is Err(Policy),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), before)
  abort_request_preparation_after_cleanup(owner).unwrap()
}

///|
test "returned Capture scratch leaves held metadata and the Result reader funded" {
  let input = [1]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  reserve_request_result_read_metadata(owner, input, 256).unwrap()
  retain_request_result_metadata_data(owner, input, 0, 3, 128).unwrap()
  finish_request_result_metadata(owner, input).unwrap()
  let held = @resources.ledger_usage(owner.ledger).reserved_execution_bytes
  let mut reading = (0L, 0L)
  with_request_result_capture_scratch(owner, input, reserve => {
    guard reserve(20000) else { abort("expected the original Capture reserve") }
    reserve_request_result_read_metadata(owner, input, 32).unwrap()
    finish_request_result_metadata(owner, input, retain=true).unwrap()
    guard @resources.ledger_usage(owner.ledger).reserved_execution_bytes ==
      held + 20000L + 5568L else {
      abort("returned still-live Capture scratch")
    }
    reserve_request_result_read(owner, input, 64, 128, 64, 32, 64).unwrap()
    |> ignore
    let usage = @resources.ledger_usage(owner.ledger)
    reading = (usage.reserved_retention_bytes, usage.reserved_execution_bytes)
    true
  }).unwrap()
  let returned = @resources.ledger_usage(owner.ledger)
  assert_eq(returned.reserved_retention_bytes, reading.0 - 20000L)
  assert_eq(returned.reserved_execution_bytes, reading.1 - 20000L)
  assert_eq(grow_request_result_read_row(owner, input, 50).unwrap(), (64, 64))
  let grown = @resources.ledger_usage(owner.ledger)
  with_request_result_capture_scratch(owner, input, reserve => {
    guard reserve(20000) else {
      abort("expected the next original Capture reserve")
    }
    reserve_request_result_read_metadata(owner, input, 32).unwrap()
    finish_request_result_metadata(owner, input).unwrap()
    guard @resources.ledger_usage(owner.ledger).reserved_execution_bytes ==
      grown.reserved_execution_bytes + 20000L else {
      abort("metadata completion changed the live Capture charge")
    }
    true
  }).unwrap()
  assert_eq(
    @resources.ledger_usage(owner.ledger).reserved_execution_bytes,
    grown.reserved_execution_bytes,
  )
  abort_request_preparation_after_cleanup(owner).unwrap()
}

///|
test "Run journal handoff keeps the decoded original and releases only its completed scratch" {
  let input = [1]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  // An earlier physical copy and a separate still-live observation overlap
  // this decoder. Neither is released by its successful handoff.
  reserve_request_result_read_metadata(owner, input, 96).unwrap()
  let before = @resources.ledger_usage(owner.ledger)
  let parse = @publication_host.RunJournalParse(1024)
  let canonical = @publication_host.RunJournalCanonical(1024, 2048L, 12, 1)
  let retained = @publication_host.RunJournalRetained(1024, 2048L, 12, 1)
  let (original, _) = @publication_host.client_run_journal_decode_construction(
    retained,
  ).unwrap()
  let (_, parsing) = @publication_host.client_run_journal_decode_construction(
    parse,
  ).unwrap()
  let (_, comparing) = @publication_host.client_run_journal_decode_construction(
    canonical,
  ).unwrap()
  reserve_request_run_journal_decode(owner, input, parse).unwrap()
  reserve_request_run_journal_decode(owner, input, canonical).unwrap()
  let ready = @resources.ledger_usage(owner.ledger)
  assert_eq(
    ready.reserved_execution_bytes,
    before.reserved_execution_bytes + Int64::max(parsing, comparing),
  )
  assert_true(
    reserve_request_run_journal_decode(owner, [1], retained)
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), ready)
  reserve_request_run_journal_decode(owner, input, retained).unwrap()
  let held = @resources.ledger_usage(owner.ledger)
  assert_eq(
    held.reserved_retention_bytes,
    before.reserved_retention_bytes + original,
  )
  assert_eq(
    held.reserved_execution_bytes,
    before.reserved_execution_bytes + original,
  )
  assert_eq(held.live_reservations, before.live_reservations)
  reserve_request_run_journal_decode(owner, input, parse).unwrap()
  reserve_request_run_journal_decode(owner, input, canonical).unwrap()
  reserve_request_run_journal_decode(owner, input, retained).unwrap()
  assert_eq(
    @resources.ledger_usage(owner.ledger).reserved_execution_bytes,
    before.reserved_execution_bytes + 2L * original,
  )
  finish_request_result_metadata(owner, input).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).reserved_execution_bytes, 0L)
  abort_request_preparation_after_cleanup(owner).unwrap()
}

///|
test "Run Definition growth refuses a one-byte-short ledger before handoff" {
  let input = [1]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let parse = @publication_host.RunJournalParse(15454)
  let canonical = @publication_host.RunJournalCanonical(15454, 30908L, 12, 1)
  let definition = @publication_host.RunJournalDefinition(15454, 676, 71, 11, 1)
  let retained = @publication_host.RunJournalRetained(15454, 30908L, 12, 1)
  let initial = @resources.ledger_usage(owner.ledger)
  reserve_request_run_journal_decode(owner, input, parse).unwrap()
  reserve_request_run_journal_decode(owner, input, canonical).unwrap()
  let before = @resources.ledger_usage(owner.ledger)
  let (_, ready) = @publication_host.client_run_journal_decode_construction(
    definition,
  ).unwrap()
  let (held, _) = @publication_host.client_run_journal_decode_construction(
    retained,
  ).unwrap()
  let (_, scanning) = @publication_host.client_run_journal_decode_construction(
    canonical,
  ).unwrap()
  let increase = ready - scanning
  assert_true(increase > 0L)
  let headroom = @resources.ledger_limits(owner.ledger).execution_bytes -
    before.reserved_execution_bytes
  let blocker = @resources.reserve_capacity(
    owner.ledger,
    0L,
    headroom - increase + 1L,
  ).unwrap()
  let blocked = @resources.ledger_usage(owner.ledger)
  assert_true(
    reserve_request_run_journal_decode(owner, input, definition)
    is Err(Capacity(Resource(@resources.ExecutionLimit))),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), blocked)
  @resources.settle_capacity(owner.ledger, blocker).unwrap()
  let blocker = @resources.reserve_capacity(
    owner.ledger,
    0L,
    headroom - increase,
  ).unwrap()
  reserve_request_run_journal_decode(owner, input, definition).unwrap()
  assert_eq(
    @resources.ledger_usage(owner.ledger).reserved_execution_bytes,
    @resources.ledger_limits(owner.ledger).execution_bytes,
  )
  reserve_request_run_journal_decode(owner, input, retained).unwrap()
  @resources.settle_capacity(owner.ledger, blocker).unwrap()
  assert_eq(
    @resources.ledger_usage(owner.ledger).reserved_execution_bytes,
    initial.reserved_execution_bytes + held,
  )
  finish_request_result_metadata(owner, input).unwrap()
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
test "Submitted journal handoff keeps the exact original and returns only its own scratch" {
  let input = [1]
  let policy = client_local_resource_policy()
  let parse = @publication_host.SubmittedJournalParse(1024)
  let canonical = @publication_host.SubmittedJournalCanonical(1024, 512L, 12, 3)
  let retained = @publication_host.SubmittedJournalRetained(1024, 512L, 12, 3)
  let (_, parsing, _) = @publication_host.client_submitted_journal_decode_construction(
    parse,
  ).unwrap()
  let (held, comparing, _) = @publication_host.client_submitted_journal_decode_construction(
    canonical,
  ).unwrap()
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    policy,
  ).unwrap()
  reserve_request_result_read_metadata(owner, input, 96).unwrap()
  let before = @resources.ledger_usage(owner.ledger)
  reserve_request_submitted_journal_decode(owner, input, parse).unwrap()
  reserve_request_submitted_journal_decode(owner, input, canonical).unwrap()
  let ready = @resources.ledger_usage(owner.ledger)
  assert_eq(
    ready.reserved_execution_bytes,
    before.reserved_execution_bytes + Int64::max(parsing, comparing),
  )
  assert_true(
    reserve_request_submitted_journal_decode(owner, [1], retained)
    is Err(ForeignOriginal),
  )
  assert_true(
    reserve_request_submitted_journal_decode(
      owner,
      input,
      @publication_host.SubmittedJournalRetained(1024, 511L, 12, 3),
    )
    is Err(Policy),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), ready)
  reserve_request_submitted_journal_decode(owner, input, retained).unwrap()
  let after = @resources.ledger_usage(owner.ledger)
  assert_eq(
    after.reserved_retention_bytes,
    before.reserved_retention_bytes + held,
  )
  assert_eq(
    after.reserved_execution_bytes,
    before.reserved_execution_bytes + held,
  )
  assert_eq(after.live_reservations, before.live_reservations)
  finish_request_result_metadata(owner, input).unwrap()
  abort_request_preparation_after_cleanup(owner).unwrap()

  let limits = client_local_preparation_initial_limits(policy).unwrap()
  let baseline = client_request_preparation_control_capacity(policy).unwrap().0
  let short = begin_request_preparation(
    request_parent_fixture(
      input,
      initial_limits=Some({
        ..limits,
        retained_bytes: baseline + parsing - 1L,
        execution_bytes: parsing,
      }),
    ),
    input,
    policy,
  ).unwrap()
  let before = @resources.ledger_usage(short.ledger)
  assert_true(
    reserve_request_submitted_journal_decode(short, input, parse)
    is Err(Capacity(Resource(@resources.RetentionLimit))),
  )
  assert_eq(@resources.ledger_usage(short.ledger), before)
  abort_request_preparation_after_cleanup(short).unwrap()
}

///|
test "Submitted intent grammar refuses one byte short before construction" {
  let input = [1]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let parse = @publication_host.SubmittedJournalParse(15454)
  let intent = @publication_host.SubmittedJournalIntent(15454, 12000, 512, 16)
  let (_, preflight, _) = @publication_host.client_submitted_journal_decode_construction(
    parse,
  ).unwrap()
  let (_, grammar, _) = @publication_host.client_submitted_journal_decode_construction(
    intent,
  ).unwrap()
  let increase = grammar - preflight
  assert_true(increase > 0L)
  reserve_request_submitted_journal_decode(owner, input, parse).unwrap()
  let before = @resources.ledger_usage(owner.ledger)
  let available = @resources.ledger_limits(owner.ledger).execution_bytes -
    before.reserved_execution_bytes
  let blocker = @resources.reserve_capacity(
    owner.ledger,
    0L,
    available - increase + 1L,
  ).unwrap()
  let blocked = @resources.ledger_usage(owner.ledger)
  assert_true(
    reserve_request_submitted_journal_decode(owner, input, intent)
    is Err(Capacity(Resource(@resources.ExecutionLimit))),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), blocked)
  @resources.settle_capacity(owner.ledger, blocker).unwrap()
  let blocker = @resources.reserve_capacity(
    owner.ledger,
    0L,
    available - increase,
  ).unwrap()
  reserve_request_submitted_journal_decode(owner, input, intent).unwrap()
  assert_eq(
    @resources.ledger_usage(owner.ledger).reserved_execution_bytes,
    @resources.ledger_limits(owner.ledger).execution_bytes,
  )
  @resources.settle_capacity(owner.ledger, blocker).unwrap()
  finish_request_result_metadata(owner, input).unwrap()
  abort_request_preparation_after_cleanup(owner).unwrap()
}

///|
test "dispatch returns the original after Write and preserves response funding" {
  let input = [1]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  reserve_request_result_read_construction(owner, input, 1000).unwrap()
  let original = @resources.ledger_usage(owner.ledger)
  for index in 1..<=5 {
    with_request_effect_dispatch_original(owner, input, fund => {
      guard fund(() => {
        reserve_request_result_read_construction(owner, input, 2000) is Ok(_)
      }) else {
        abort("dispatch original reserve rejected")
      }
      reserve_request_result_read_construction(owner, input, 300).unwrap()
      let in_write = @resources.ledger_usage(owner.ledger)
      guard in_write.reserved_execution_bytes ==
        original.reserved_execution_bytes + 2000L + 300L * index.to_int64() else {
        abort("dispatch original returned during the Write")
      }
      true
    }).unwrap()
    let returned = @resources.ledger_usage(owner.ledger)
    assert_eq(
      returned.reserved_retention_bytes,
      original.reserved_retention_bytes + 300L * index.to_int64(),
    )
    assert_eq(
      returned.reserved_execution_bytes,
      original.reserved_execution_bytes + 300L * index.to_int64(),
    )
  }
  abort_request_preparation_after_cleanup(owner).unwrap()
}
