///|
test "registered effect keeps the original capacity reason separate from dispatch proof" {
  let progress : NativeLocalSavedEffectAnswerIssue = SavedEffectAnswerResume(
    HostAttestationJournal(CapacityExceeded),
  )
  assert_true(progress.application_capacity_refusal())
  assert_true(
    progress.public_application_refusal()
    is Some(EffectApplicationJournalCapacity),
  )
  let content : NativeLocalSavedEffectAnswerIssue = SavedEffectAnswerResume(
    HostAttestationOriginal(
      OriginalResources(Read(Read(Resource(ExecutionLimit)))),
    ),
  )
  assert_true(content.application_capacity_refusal())
  assert_true(
    content.public_application_refusal()
    is Some(EffectApplicationReadExecutionLimit),
  )
  let store : NativeLocalSavedEffectAnswerIssue = SavedEffectAnswerResume(
    HostAttestationOriginal(PublicationBootstrap(Database(CapacityExceeded))),
  )
  assert_true(store.application_capacity_refusal())
  assert_true(
    store.public_application_refusal() is Some(EffectApplicationJournalCapacity),
  )
  let ledger : NativeLocalSavedEffectAnswerIssue = SavedEffectAnswerApplication(
    Resource(RetentionLimit),
  )
  assert_true(ledger.application_capacity_refusal())
  let adoption : Array[
    (NativeLocalAdoptionIssue, @wire_policy.SavedEffectApplicationRefusal),
  ] = [
    (
      OriginalResources(Read(Read(Resource(ExecutionLimit)))),
      EffectApplicationReadExecutionLimit,
    ),
    (
      OriginalResources(Read(Read(Resource(RetentionLimit)))),
      EffectApplicationReadRetentionLimit,
    ),
    (Journal(CapacityExceeded), EffectApplicationJournalCapacity),
  ]
  for (cause, expected) in adoption {
    let refusal = saved_effect_application_funding_issue(cause)
    assert_true(refusal.application_capacity_refusal())
    assert_eq(
      refusal.public_application_refusal().map(reason => reason.code()),
      Some(expected.code()),
    )
    let other = NativeLocalSavedEffectAnswerIssue::SavedEffectAnswerAdoption(
      cause,
    )
    assert_true(other.public_application_refusal() is None)
  }
  let unproved : Array[NativeLocalSavedEffectAnswerIssue] = [
    saved_effect_application_funding_issue(Journal(AuthorizationDenied)),
    saved_effect_application_funding_issue(Journal(ChangedIntent)),
    saved_effect_application_funding_issue(Journal(Checkpoint(StaleRevision))),
    saved_effect_application_funding_issue(TransactionUnknown),
    SavedEffectAnswerResume(HostAttestationJournal(AuthorizationDenied)),
    SavedEffectAnswerResume(HostAttestationJournal(Checkpoint(StaleRevision))),
    SavedEffectAnswerPublication(Construction),
  ]
  for issue in unproved {
    assert_false(issue.application_capacity_refusal())
  }
  assert_true(
    unproved[0] is SavedEffectAnswerAdoption(Journal(AuthorizationDenied)),
  )
  assert_true(unproved[1] is SavedEffectAnswerAdoption(Journal(ChangedIntent)))
  assert_true(
    unproved[2] is SavedEffectAnswerAdoption(Journal(Checkpoint(StaleRevision))),
  )
  assert_true(unproved[3] is SavedEffectAnswerAdoption(TransactionUnknown))
}

///|
test "saved row refusals reuse public codes without authorizing a stop" {
  let cases : Array[(NativeLocalEffectRowIssue, String?)] = [
    (
      ContentAuthorityRead(
        OriginalResources(Read(Read(Resource(ExecutionLimit)))),
      ),
      Some("EffectApplicationReadExecutionLimit"),
    ),
    (ProjectRead(Journal(Checkpoint(StaleRevision))), Some("ResumeClaimStale")),
    (
      WorkStore(StoreOperationSqlite(CapacityExceeded)),
      Some("EffectApplicationJournalCapacity"),
    ),
    (
      WorkStore(StoreOperationCapture(Journal(ChangedIntent))),
      Some("EffectApplicationJournalChangedIntent"),
    ),
    (ContentAuthorityDenied, None),
    (ContentAuthorityRead(Journal(AuthorizationDenied)), None),
    (ProjectRead(Journal(AuthorizationDenied)), None),
    (WorkStore(StoreOperationCapture(TransactionUnknown)), None),
    (WorkExpired, None),
    (ProjectChanged, None),
    (Basis(Admission(ForeignLocator(0))), None),
    (AttemptInterrupted, None),
  ]
  for (row, code) in cases {
    let issues : Array[NativeLocalSavedEffectAnswerIssue] = [
      SavedEffectAnswerResume(HostAttestationRow(row)),
      SavedEffectAnswerApplication(Resume(HostAttestationRow(row))),
    ]
    for issue in issues {
      assert_eq(
        issue.public_application_refusal().map(value => value.code()),
        code,
      )
      assert_false(issue.application_capacity_refusal())
    }
  }
}

///|
test "saved file application holds completed ACK bytes not future page maxima" {
  let physical = @execution.execution_capacity(1024L, 2048L).unwrap()
  let first = saved_effect_file_application_capacity(2, physical, 0L).unwrap()
  let next = saved_effect_file_application_capacity(2, physical, 37L).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(next) -
    @execution.execution_capacity_retained_bytes(first),
    37L,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(next) -
    @execution.execution_capacity_execution_bytes(first),
    37L,
  )
  let slots = saved_effect_file_application_capacity(100, physical, 37L).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(slots) -
    @execution.execution_capacity_retained_bytes(next) <
    100000L,
  )
  assert_true(saved_effect_file_application_capacity(-1, physical, 0L) is None)
  assert_true(saved_effect_file_application_capacity(1, physical, -1L) is None)
}

///|
test "saved application preserves restoration and scratch before entered backing" {
  let original = @execution.execution_capacity(249862830L, 337566898L).unwrap()
  let phase = @execution.execution_capacity(4956488L, 4956488L).unwrap()
  let next = saved_effect_file_next_phase_capacity(original, phase).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(next), 254819318L)
  assert_eq(@execution.execution_capacity_execution_bytes(next), 337566898L)
  let larger = saved_effect_file_next_phase_capacity(
    original,
    @execution.execution_capacity(5000000L, 100000000L).unwrap(),
  ).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(larger), 254862830L)
  assert_eq(@execution.execution_capacity_execution_bytes(larger), 349862830L)
}

///|
test "saved Capture uses its full codec peak before the restored Effect peak" {
  // The admitted Capture's original codec and the earlier restoration quote
  // from the 51+50 receipt-bearing STORE. These are inputs to the same lifecycle
  // arithmetic, not overrides for the configured ledger limits.
  let capture = @local.installed_effect_contract_response_construction_capacity(
    806089, 16427, 11,
  ).unwrap()
  let capture_retained = @execution.execution_capacity_retained_bytes(capture)
  assert_eq(@execution.execution_capacity_execution_bytes(capture), 257195632L)
  let restore = @execution.execution_capacity(
    346733152L - capture_retained,
    476607216L,
  ).unwrap()
  let former = @execution.add_execution_capacity(restore, capture).unwrap()
  assert_eq(@execution.execution_capacity_execution_bytes(former), 733802848L)
  // Use a hypothetical prior holding below the point where Capture dominates.
  let ordered = saved_effect_capture_then_restore_capacity(
    capture, restore, 219411584L,
  ).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(ordered)
  let peak = @execution.execution_capacity_execution_bytes(ordered)
  assert_eq(retained, 346733152L)
  assert_eq(peak, 476607216L + capture_retained)
  assert_true(peak <= 536870912L)
  let limits : @resources.LedgerLimits = {
    planning_work: 0,
    attempts: 0,
    holdings: 0,
    transfer_bytes: 0L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }
  let ledger = @resources.create_ledger(limits).unwrap()
  let opening = @resources.ledger_usage(ledger)
  assert_true(
    @resources.reserve_capacity(
      ledger,
      retained,
      @execution.execution_capacity_execution_bytes(former),
    )
    is Err(ExecutionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), opening)
  let token = @resources.reserve_capacity(ledger, retained, peak).unwrap()
  let used = @resources.ledger_usage(ledger)
  assert_eq(used.reserved_retention_bytes, retained)
  assert_eq(used.reserved_execution_bytes, peak)
  @resources.settle_capacity(ledger, token).unwrap() |> ignore
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  let byte_short = @resources.create_ledger({
    ..limits,
    execution_bytes: peak - 1L,
  }).unwrap()
  assert_true(
    @resources.reserve_capacity(byte_short, retained, peak)
    is Err(ExecutionLimit),
  )
  assert_eq(@resources.ledger_usage(byte_short).reserved_execution_bytes, 0L)
}

///|
test "saved Capture accounts for the material already alive before either constructor" {
  let single = @execution.execution_capacity(281540160L, 377989272L).unwrap()
  let single_capture = @execution.execution_capacity(4597856L, 31617676L).unwrap()
  let prior = 4979104L
  let ordered = saved_effect_capture_then_restore_capacity(
    single_capture, single, prior,
  ).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(ordered), 286138016L)
  assert_eq(@execution.execution_capacity_execution_bytes(ordered), 382587128L)

  // Base retention is common to both phases. For a larger retained Preview
  // the early Capture can dominate, so taking the later extent loses bytes.
  let large_capture = @execution.execution_capacity(36171480L, 257195632L).unwrap()
  let restore = @execution.execution_capacity(310561672L, 476607216L).unwrap()
  let prior = 219411585L
  let ordered = saved_effect_capture_then_restore_capacity(
    large_capture, restore, prior,
  ).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(ordered), 346733152L)
  assert_eq(@execution.execution_capacity_execution_bytes(ordered), 512778697L)
  assert_true(
    saved_effect_capture_then_restore_capacity(
      large_capture, restore, 310561673L,
    )
    is None,
  )
}

///|
test "saved target transfer shares funded working bytes and retains consumed history" {
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 0,
    transfer_bytes: 8L,
    retained_bytes: 8L,
    execution_bytes: 8L,
  }).unwrap()
  // The SAME entry already owns all working bytes before this IO attempt.
  let working = @resources.reserve_capacity(ledger, 8L, 8L).unwrap()
  let before = @resources.ledger_usage(ledger)
  let io = saved_effect_file_reserve_transfer(ledger, 4, false).unwrap()
  let reserved = @resources.ledger_usage(ledger)
  assert_eq(reserved.reserved_retention_bytes, before.reserved_retention_bytes)
  assert_eq(reserved.reserved_execution_bytes, before.reserved_execution_bytes)
  assert_eq(reserved.reserved_transfer_bytes, 8L)
  @resources.consume_reserved_attempt(ledger, io).unwrap()
  @resources.charge_transfer(ledger, io, 3L).unwrap()
  @resources.mark_transfer_uncertain(ledger, io, 2L).unwrap()
  @resources.settle_reservation(ledger, io).unwrap()
  let completed = @resources.ledger_usage(ledger)
  assert_eq(completed.attempts, 1)
  assert_eq(completed.transferred_bytes, 3L)
  assert_eq(completed.uncertain_transfer_bytes, 2L)
  assert_eq(completed.reserved_transfer_bytes, 0L)
  assert_true(
    saved_effect_file_reserve_transfer(ledger, 4, false) is Err(AttemptLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), completed)
  assert_true(@resources.capacity_reservation_matches(ledger, working, 8L, 8L))
}

///|
test "registered saved Effect accounts one member read before the row operations" {
  let extent = (operation, retained, peak) => {
    @local.prepare_installed_effect_operation_extent(
      operation,
      @execution.execution_capacity(retained, peak).unwrap(),
      0L,
      true,
    ).unwrap()
  }
  let member_extent = extent("describe", 11L, 120L)
  let target_extent = extent("observe", 7L, 30L)
  let check : NativeRegisteredEffectRead[Bool, Unit] = {
    resource: "record",
    request: {
      operation: "describe",
      verb: "GET",
      path: "/describe",
      body: "",
    },
    operation: {
      resource_origin: "https://example.invalid",
      operation: "describe",
      path: "/describe",
      credential: SecretFile("test"),
      verb: Get,
      max_request_bytes: 0,
      request_headers: None,
      response_headers: None,
    },
    extent: member_extent,
    exchange: (_, _) => Err(@effect.DefinitelyNotSent(())),
    project: _ => Err(HostAttestationUnavailable),
  }
  let original : NativeRegisteredEffectApplication[Unit] = {
    extent: extent("write", 23L, 90L),
    confirmation_extent: Some(extent("confirm", 19L, 110L)),
    member_checks: [],
    row_checks: [
      {
        extent: target_extent,
        checks_target: true,
        prepare: (_, _) => Err(HostAttestationUnavailable),
      },
    ],
    request: _ => Err(HostAttestationUnavailable),
    exchange: (_, _, _) => (_, _) => Err(@effect.DefinitelyNotSent(())),
    unsent: (),
    project: (_, _) => Err(HostAttestationUnavailable),
    return_transport: () => true,
  }
  let create = original.application_capacity().unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(create), 49L)
  assert_eq(@execution.execution_capacity_execution_bytes(create), 140L)
  let update = { ..original, member_checks: [check], }
    .application_capacity()
    .unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(update), 60L)
  assert_eq(@execution.execution_capacity_execution_bytes(update), 151L)
  let compound = {
    ..original,
    row_checks: [
      {
        extent: member_extent,
        checks_target: false,
        prepare: (_, _) => Err(HostAttestationUnavailable),
      },
      original.row_checks[0],
      {
        extent: extent("properties", 13L, 270L),
        checks_target: false,
        prepare: (_, _) => Err(HostAttestationUnavailable),
      },
    ],
  }
  let row_capacity = compound.application_capacity().unwrap()
  let set : NativeRegisteredEffectSet[Unit] = {
    members: [
      { offset: 0, count: 0, physical: RegisteredHttp(compound), },
      { offset: 0, count: 0, physical: RegisteredHttp(original), },
    ],
    rows: [],
  }
  let combined = set.application_capacity().unwrap()
  let overhead = saved_effect_file_application_capacity(
    0,
    @execution.execution_capacity(0L, 0L).unwrap(),
    0L,
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(combined) -
    @execution.execution_capacity_retained_bytes(overhead),
    73L + 49L,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(combined) -
    @execution.execution_capacity_execution_bytes(overhead),
    @execution.execution_capacity_execution_bytes(row_capacity) + 49L,
  )
  assert_eq(@execution.execution_capacity_retained_bytes(row_capacity), 73L)
  assert_eq(@execution.execution_capacity_execution_bytes(row_capacity), 288L)
  let scoped_members = {
      ..compound,
      member_checks: [
        check,
        {
          ..check,
          resource: "properties",
          extent: extent("describe-properties", 17L, 180L),
        },
      ],
    }
    .application_capacity()
    .unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(scoped_members), 101L)
  assert_eq(@execution.execution_capacity_execution_bytes(scoped_members), 316L)
}

///|
test "registered target Preview keeps the original output through transport return" {
  let coheld = @execution.execution_capacity(85L, 180L).unwrap()
  let decoder = @execution.execution_capacity(25L, 65L).unwrap()
  let (receive, input) = registered_mutation_target_preparation_capacity(
    coheld,
    Some(decoder),
  ).unwrap()
  let input = input.unwrap()
  let projection = (input.measure)(b"record").unwrap()
  assert_eq(projection.retained_bytes, input.maximum.retained_bytes)
  assert_eq(projection.execution_bytes, input.maximum.execution_bytes)
  assert_eq(receive.retained_bytes, 85L)
  assert_eq(receive.execution_bytes, 140L)
  let together = @execution.add_execution_capacity(receive, projection).unwrap()
  assert_eq(together.retained_bytes, coheld.retained_bytes)
  assert_eq(together.execution_bytes, coheld.execution_bytes)
  let ordered = @execution.preparation_sequence_capacity([receive, projection]).unwrap()
  assert_eq(ordered.retained_bytes, 85L)
  assert_eq(ordered.execution_bytes, 140L)
  let (unchanged, unstaged) = registered_mutation_target_preparation_capacity(
    coheld,
    None,
  ).unwrap()
  assert_eq(unchanged.retained_bytes, coheld.retained_bytes)
  assert_eq(unchanged.execution_bytes, coheld.execution_bytes)
  assert_true(unstaged is None)
  assert_true(
    registered_mutation_target_preparation_capacity(
      @execution.execution_capacity(85L, 120L).unwrap(),
      Some(decoder),
    )
    is None,
  )
}

///|
test "registered Preview funds metadata as workspace on the returned reservation" {
  let receive = @execution.execution_capacity(13112188L, 29711955L).unwrap()
  let projection = @execution.execution_capacity(175248L, 545689L).unwrap()
  let coheld = registered_mutation_preview_input_capacity(
    Metadata,
    receive,
    projection,
    false,
  ).unwrap()
  let target = registered_mutation_preview_input_capacity(
    Target,
    receive,
    projection,
    true,
  ).unwrap()
  let preview = registered_mutation_preview_input_capacity(
    Metadata,
    receive,
    projection,
    true,
  ).unwrap()
  assert_eq(preview.retained_bytes, receive.retained_bytes)
  assert_eq(preview.execution_bytes, receive.execution_bytes)
  assert_eq(preview.execution_bytes, target.execution_bytes)
  assert_eq(coheld.retained_bytes, 13287436L)
  assert_eq(coheld.execution_bytes, 30257644L)
  assert_eq(target.retained_bytes, coheld.retained_bytes)

  let other_bytes = 17287427L
  for short in [0L, 1L] {
    let ledger = @resources.create_ledger({
      planning_work: 0,
      attempts: 1,
      holdings: 0,
      transfer_bytes: 4000001L,
      retained_bytes: other_bytes + preview.retained_bytes - short,
      execution_bytes: 536870912L,
    }).unwrap()
    let other = @resources.reserve_capacity(ledger, other_bytes, other_bytes).unwrap()
    let before = @resources.ledger_usage(ledger)
    let reserved = @resources.reserve_attempt(
      ledger,
      4000001L,
      receive.retained_bytes,
      receive.execution_bytes,
    )
    if short == 1L {
      assert_true(reserved is Err(RetentionLimit))
      assert_eq(@resources.ledger_usage(ledger), before)
    } else {
      let child = reserved.unwrap()
      @resources.charge_transfer(ledger, child, 435L).unwrap()
      let received = @resources.ledger_usage(ledger)
      assert_true(
        @resources.grow_execution_reservation_capacity(
          ledger,
          child,
          target.retained_bytes,
          target.execution_bytes,
        )
        is Err(RetentionLimit),
      )
      assert_eq(@resources.ledger_usage(ledger), received)
      @resources.grow_execution_reservation_capacity(
        ledger,
        child,
        preview.retained_bytes,
        preview.execution_bytes,
      ).unwrap()
      let projected = @resources.ledger_usage(ledger)
      assert_eq(projected.attempts, received.attempts)
      assert_eq(projected.transferred_bytes, received.transferred_bytes)
      assert_eq(
        projected.reserved_retention_bytes,
        received.reserved_retention_bytes,
      )
      @resources.settle_reservation(ledger, child).unwrap()
    }
    @resources.settle_capacity(ledger, other).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}

///|
test "registered physical phases retain fixed live backing at the credential and receive boundaries" {
  let sizing : NativeSavedCreateTransportSizing = {
    secret_bytes: 65536,
    response_header_bytes: 16384,
    response_buffer: Chunked(16384),
    may_use_credential_command: true,
  }
  let command = installed_effect_command_workspace(sizing.secret_bytes, true).unwrap()
  assert_eq(command.execution_bytes, 129591985L)
  let physical = @execution.execution_capacity(13112188L, 29711955L).unwrap()
  let resolver = installed_effect_command_workspace(sizing.secret_bytes, false).unwrap()
  let resolved = registered_mutation_command_capacity(
    physical, 4000000, 8001192L, resolver, sizing,
  ).unwrap()
  assert_eq(resolved.retained_bytes, physical.retained_bytes)
  assert_eq(resolved.execution_bytes, physical.execution_bytes)
  let coheld = @execution.add_execution_capacity(physical, command).unwrap()
  let staged = registered_mutation_command_capacity(
    physical, 4000000, 8001192L, command, sizing,
  ).unwrap()
  assert_eq(coheld.execution_bytes, 159303940L)
  assert_eq(staged.retained_bytes, coheld.retained_bytes)
  assert_eq(staged.execution_bytes, 130182027L)
  let limits : @resources.LedgerLimits = {
    planning_work: 0,
    attempts: 1,
    holdings: 0,
    transfer_bytes: 4000001L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }
  let ledger = @resources.create_ledger(limits).unwrap()
  let prior = @resources.reserve_capacity(ledger, 0L, 400316872L).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    @resources.reserve_attempt(
      ledger,
      4000001L,
      coheld.retained_bytes,
      coheld.execution_bytes,
    )
    is Err(ExecutionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  let remaining = limits.execution_bytes - before.reserved_execution_bytes
  let one_short = @resources.reserve_capacity(
    ledger,
    0L,
    remaining - staged.execution_bytes + 1L,
  ).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    @resources.reserve_attempt(
      ledger,
      4000001L,
      staged.retained_bytes,
      staged.execution_bytes,
    )
    is Err(ExecutionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  @resources.settle_capacity(ledger, one_short).unwrap()
  let retention_remaining = limits.retained_bytes -
    before.reserved_retention_bytes
  let retained_short = @resources.reserve_capacity(
    ledger,
    retention_remaining - staged.retained_bytes + 1L,
    0L,
  ).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    @resources.reserve_attempt(
      ledger,
      4000001L,
      staged.retained_bytes,
      staged.execution_bytes,
    )
    is Err(RetentionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  @resources.settle_capacity(ledger, retained_short).unwrap()
  let exact = @resources.reserve_capacity(
    ledger,
    retention_remaining - staged.retained_bytes,
    remaining - staged.execution_bytes,
  ).unwrap()
  let child = @resources.reserve_attempt(
    ledger,
    4000001L,
    staged.retained_bytes,
    staged.execution_bytes,
  ).unwrap()
  @resources.mark_cleanup_pending(ledger, child).unwrap()
  assert_eq(
    @resources.reservation_capacity_amounts(ledger, child).unwrap(),
    (staged.retained_bytes, staged.execution_bytes),
  )
  @resources.settle_reservation(ledger, child).unwrap()
  @resources.settle_capacity(ledger, exact).unwrap()
  @resources.settle_capacity(ledger, prior).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)

  // A request backing owned by the same child survives both stages. Only
  // the proved receive/decoder workspace can cease coexisting with command.
  let target = @execution.execution_capacity(13112225L, 29711992L).unwrap()
  let staged_target = registered_mutation_command_capacity(
    target, 4000000, 8001192L, command, sizing,
  ).unwrap()
  assert_eq(staged_target.retained_bytes, 13112225L)
  assert_eq(staged_target.execution_bytes, 130182064L)
  let write = @execution.execution_capacity(13112188L, 21710763L).unwrap()
  let staged_write = registered_mutation_command_capacity(
    write, 4000000, 0L, command, sizing,
  ).unwrap()
  assert_eq(staged_write.retained_bytes, 13112188L)
  assert_eq(staged_write.execution_bytes, 130182027L)
  let unstaged = registered_mutation_command_capacity(
    physical,
    4000000,
    physical.execution_bytes,
    command,
    sizing,
  ).unwrap()
  assert_eq(unstaged.execution_bytes, coheld.execution_bytes)
}

///|
test "saved HTTP checks retain the ordered slot and claim in the request identity" {
  let request : NativeOperatorEffectHttpRequest = {
    operation: "catalog:properties",
    verb: "GET",
    path: "/catalog/properties",
    body: "",
  }
  let origin = "https://example.invalid"
  let expected = @sha.text_hex(
    "actql-effect-target-check-request/0.1\u{0}intent\u{0}claimant\u{0}7\u{0}row\u{0}" +
    origin +
    "\u{0}catalog:properties\u{0}GET\u{0}/catalog/properties\u{0}body\u{0}row\u{0}0",
  ).unwrap()
  let identity = (generation, occurrence) => {
    registered_effect_check_request_cid(
      "intent", "claimant", generation, "row", origin, request, "body", occurrence,
    ).unwrap()
  }
  let before = identity(7L, RowCheck(0, checks_target=false))
  assert_eq(before, "sha256:" + expected)
  assert_eq(before, identity(7L, RowCheck(0, checks_target=true)))
  assert_true(before != identity(7L, RowCheck(2, checks_target=false)))
  assert_true(before != identity(7L, MemberCheck(0)))
  assert_true(before != identity(8L, RowCheck(0, checks_target=false)))
}

///|
test "registered metadata reads require the exact linked Source scope" {
  let linked = Some(("account-original", "properties-original"))
  let member_check = MemberCheck(0)
  let metadata_check = RowCheck(0, checks_target=false)
  let target_check = RowCheck(1, checks_target=true)
  for resource in ["account-original", "properties-original"] {
    assert_true(
      registered_effect_check_resource_matches(
        member_check, "rows", resource, linked,
      ),
    )
    assert_true(
      registered_effect_check_resource_matches(
        metadata_check, "rows", resource, linked,
      ),
    )
    assert_false(
      registered_effect_check_resource_matches(
        target_check, "rows", resource, linked,
      ),
    )
    assert_false(
      registered_effect_check_resource_matches(
        member_check,
        "rows",
        resource,
        None,
      ),
    )
  }
  assert_false(
    registered_effect_check_resource_matches(
      member_check, "rows", "unselected", linked,
    ),
  )
  assert_false(
    registered_effect_check_resource_matches(
      member_check, "rows", "rows", linked,
    ),
  )
  assert_false(
    registered_effect_check_resource_matches(
      metadata_check, "rows", "rows", linked,
    ),
  )
  assert_false(
    registered_effect_check_resource_matches(
      metadata_check,
      "rows",
      "rows",
      None,
    ),
  )
  assert_true(
    registered_effect_check_resource_matches(
      target_check, "rows", "rows", linked,
    ),
  )
  assert_true(
    registered_effect_check_resource_matches(member_check, "rows", "rows", None),
  )
}

///|
test "registered write recovery preserves an optional original target wire" {
  let limits = native_checkpoint_limits()
  let request =
    #|{"integrity":"request","body":"{\"field\":\"accepted\"}"}
  let observation =
    #|{"status":200,"headers":[["etag","W/\"1\""]],"body":"eyJpZCI6MX0="}
  for target in [None, Some(observation)] {
    let saved = installed_mutation_recovery_row_wire(request, target)
    let wire = saved_registered_create_outcome(saved, limits).unwrap()
    let cursor = registered_effect_recovery_cursor(wire, limits, (_, _) => true).unwrap()
    assert_eq(installed_mutation_recovery_row(cursor), Some((request, target)))
  }
  let invalid = registered_effect_recovery_cursor(
    (
      #|{"target":"","request":"known"}
    ),
    limits,
    (_, _) => true,
  ).unwrap()
  assert_true(installed_mutation_recovery_row(invalid) is None)
}

///|
test "saved guard reads reserve only the receive bound before the same fenced write" {
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 2,
    holdings: 0,
    transfer_bytes: 11L,
    retained_bytes: 0L,
    execution_bytes: 0L,
  }).unwrap()
  let read = saved_effect_file_reserve_transfer(ledger, 4, true).unwrap()
  assert_eq(@resources.ledger_usage(ledger).reserved_transfer_bytes, 4L)
  @resources.consume_reserved_attempt(ledger, read).unwrap()
  @resources.charge_transfer(ledger, read, 3L).unwrap()
  @resources.settle_reservation(ledger, read).unwrap()
  let write = saved_effect_file_reserve_transfer(ledger, 4, false).unwrap()
  assert_eq(@resources.ledger_usage(ledger).reserved_transfer_bytes, 8L)
  @resources.consume_reserved_attempt(ledger, write).unwrap()
  @resources.charge_transfer(ledger, write, 7L).unwrap()
  @resources.settle_reservation(ledger, write).unwrap()
  let completed = @resources.ledger_usage(ledger)
  assert_eq(completed.attempts, 2)
  assert_eq(completed.transferred_bytes, 10L)
  assert_eq(completed.reserved_transfer_bytes, 0L)
  assert_true(saved_effect_file_reserve_transfer(ledger, 1, true) is Err(_))
}

///|
test "saved target guard slots overlap the entered reader and expire before ACKs" {
  let physical = @execution.execution_capacity(120L, 500L).unwrap()
  let plain = saved_file_target_capacity(2, physical, 0L, false).unwrap()
  let observed = saved_file_target_capacity(2, physical, 0L, true).unwrap()
  let ack = saved_file_target_capacity(2, physical, 13L, false).unwrap()
  let charged = @execution.execution_capacity_retained_bytes(observed) -
    @execution.execution_capacity_retained_bytes(plain)
  assert_true(charged >= 2L * 2L * 71L)
  assert_eq(
    @execution.execution_capacity_execution_bytes(observed) -
    @execution.execution_capacity_execution_bytes(plain),
    charged,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(ack) -
    @execution.execution_capacity_execution_bytes(plain),
    13L,
  )
  assert_true(saved_file_target_capacity(-1, physical, 0L, true) is None)
}

///|
test "registered metadata reserves live body buffers independently of callback count" {
  let zero = @execution.execution_capacity(0L, 0L).unwrap()
  let metadata = @execution.execution_capacity(4000000L, 12001192L).unwrap()
  let command = installed_effect_command_workspace(65536, true).unwrap()
  fn quote(buffer : @local.InstalledEffectResponseBuffer, headers : Int32) {
    let sizing : NativeSavedCreateTransportSizing = {
      secret_bytes: 65536,
      response_header_bytes: headers,
      response_buffer: buffer,
      may_use_credential_command: true,
    }
    let capacities = @local.installed_described_effect_recipe_capacities(
      Some([
        (zero, None, None),
        (zero, None, None),
        (zero, None, None),
        (metadata, None, None),
      ]),
      Some([zero, zero, zero]),
      1000000,
      100000,
      64,
      1000000,
      100000,
      64,
      100000,
      100000,
      true,
      1048576,
      100000,
      1048576,
      4000000,
      sizing.secret_bytes,
      "Authorization: Bearer ".length(),
      headers,
      1000000,
      512,
      16,
      8000L,
      response_buffer=buffer,
      metadata_on_child=true,
      target_on_child=true,
    ).unwrap()
    let physical = capacities[7]
    let staged = registered_mutation_command_capacity(
      physical,
      4000000,
      metadata.execution_bytes - metadata.retained_bytes,
      command,
      sizing,
    ).unwrap()
    (physical, staged)
  }
  let headers = @connector_io.CREDENTIAL_MAX_RESPONSE_HEADERS_BYTES
  let (fragmented, old) = quote(Chunked(1), headers)
  let (single, native) = quote(Contiguous, headers)
  let (_, node) = quote(Chunked(16384), 16384)
  assert_eq(fragmented.retained_bytes, single.retained_bytes)
  assert_eq(fragmented.execution_bytes - single.execution_bytes, 3999999L * 40L)
  assert_eq(native.execution_bytes, node.execution_bytes)
  // Reuse the neighboring staging test's prior reservation. This is a
  // controlled ledger comparison, independent of any individual Run.
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 0,
    transfer_bytes: 4000001L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }).unwrap()
  let prior = @resources.reserve_capacity(ledger, 0L, 400316872L).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    @resources.reserve_attempt(
      ledger,
      4000001L,
      old.retained_bytes,
      old.execution_bytes,
    )
    is Err(ExecutionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  let extra = 536870912L -
    before.reserved_execution_bytes -
    native.execution_bytes
  let short = @resources.reserve_capacity(ledger, 0L, extra + 1L).unwrap()
  assert_true(
    @resources.reserve_attempt(
      ledger,
      4000001L,
      native.retained_bytes,
      native.execution_bytes,
    )
    is Err(ExecutionLimit),
  )
  @resources.settle_capacity(ledger, short).unwrap()
  let exact = @resources.reserve_capacity(ledger, 0L, extra).unwrap()
  let child = @resources.reserve_attempt(
    ledger,
    4000001L,
    native.retained_bytes,
    native.execution_bytes,
  ).unwrap()
  @resources.mark_cleanup_pending(ledger, child).unwrap()
  assert_eq(
    @resources.reservation_capacity_amounts(ledger, child).unwrap(),
    (native.retained_bytes, native.execution_bytes),
  )
  @resources.settle_reservation(ledger, child).unwrap()
  @resources.settle_capacity(ledger, exact).unwrap()
  @resources.settle_capacity(ledger, prior).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "saved Capture uses exact UTF8 and outer JSON geometry with escaped original text" {
  let text = "雪😀\\\"\n".repeat(50000)
  let embedded = Json::string(
    "{\"wire\":" + Json::string(text).stringify() + "}",
  ).stringify()
  let wire = "{\"capture\":" + embedded + ",\"markers\":[1,true,null]}"
  let bytes = @utf8.encode(wire).length()
  assert_true(bytes > wire.length() && bytes < 1048576)
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: bytes,
    max_nodes: 32,
    max_depth: 8,
  }
  let (geometry, _, _) = saved_effect_capture_geometry(wire, limits).unwrap()
  let syntax : @source.ParseLimits = {
    max_input_bytes: bytes,
    max_nodes: geometry.node_upper,
    max_depth: geometry.depth_upper,
  }
  let parsed = @source.parse_json_measured(wire, syntax).unwrap()
  assert_eq(geometry.input_bytes, bytes)
  assert_eq(geometry.input_utf16_units, wire.length())
  assert_eq(geometry.node_upper, parsed.usage.nodes)
  assert_eq(geometry.depth_upper, parsed.usage.depth)
  assert_true(geometry.node_upper < 16)
  assert_true(
    saved_effect_capture_geometry(wire, { ..limits, max_wire_bytes: bytes - 1, })
    is Err(Journal(CustodyLost)),
  )
  // This geometry is the allowance for the real decoder. The scalar
  // preflight does not classify grammar or spend the decoder's node budget.
  assert_true(
    @source.parse_json_measured(wire + "]", {
      ..syntax,
      max_input_bytes: bytes + 1,
    })
    is Err(_),
  )
  assert_true(
    @source.parse_json_measured(wire, {
      ..syntax,
      max_nodes: geometry.node_upper - 1,
    })
    is Err(_),
  )
  assert_true(
    @source.parse_json_measured(wire, {
      ..syntax,
      max_depth: geometry.depth_upper - 1,
    })
    is Err(_),
  )
}

///|
test "saved Effect codec quotes actual key spelling independently of its large value" {
  let wire = "{\"rows\":[{\"amount\":\"" + String::make(6000, '日') + "\"}]}"
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 18100,
    max_nodes: 100,
    max_depth: 8,
  }
  let (geometry, codec) = saved_effect_capture_codec_capacity(wire, limits).unwrap()
  let whole = @local.installed_effect_contract_response_construction_capacity(
    geometry.input_bytes,
    geometry.node_upper,
    geometry.depth_upper,
  ).unwrap()
  assert_eq(codec.retained_bytes, whole.retained_bytes)
  assert_true(codec.execution_bytes < whole.execution_bytes)
  let (same_shape, keys, longest) = @source.preflight_json_source_with_key_extent(
    wire,
    {
      max_input_bytes: geometry.input_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    },
  ).unwrap()
  assert_eq(same_shape, geometry)
  assert_eq(keys, 10)
  assert_eq(longest, 6)
  assert_true(
    saved_effect_capture_codec_capacity(wire, {
      ..limits,
      max_wire_bytes: geometry.input_bytes - 1,
    })
    is Err(Journal(CustodyLost)),
  )
}

///|
test "Effect dependency construction charges the same key extent from a retained or measured body" {
  let wire = "{\"résumé\":\"" +
    String::make(2000, '日') +
    "\",\"tag\":\"x\"}"
  let bytes = @utf8.encode(wire).length()
  let old = @local.installed_effect_canonical_body_capacity(bytes, 3, 1).unwrap()
  let from_wire : Array[@execution.ExecutionCapacity] = []
  assert_true(
    native_local_effect_fund_canonical_body(
      bytes,
      3,
      1,
      @host.OriginalWire(wire),
      capacity => {
        from_wire.push(capacity.unwrap())
        true
      },
    ),
  )
  let from_writer : Array[@execution.ExecutionCapacity] = []
  assert_true(
    native_local_effect_fund_canonical_body(
      bytes,
      3,
      1,
      @host.MeasuredKeys(11, 8),
      capacity => {
        from_writer.push(capacity.unwrap())
        true
      },
    ),
  )
  assert_eq(from_wire.length(), 2)
  assert_eq(from_writer.length(), 1)
  assert_eq(from_wire[0].retained_bytes, 0L)
  assert_eq(from_wire[1].retained_bytes, from_writer[0].retained_bytes)
  assert_eq(from_wire[1].execution_bytes, from_writer[0].execution_bytes)
  assert_eq(from_wire[1].retained_bytes, old.retained_bytes)
  assert_true(from_wire[1].execution_bytes < old.execution_bytes)
  let calls = Ref(0)
  assert_false(
    native_local_effect_fund_canonical_body(
      bytes,
      3,
      1,
      @host.OriginalWire(wire),
      _ => {
        calls.val += 1
        false
      },
    ),
  )
  assert_eq(calls.val, 1)
}
