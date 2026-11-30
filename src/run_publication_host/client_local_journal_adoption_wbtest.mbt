///|
test "canonical Journal adoption distinguishes the same exclusive first file from retained evidence" {
  let account_original = initialization_fixture_account()
  let account = local_scope_test_account()
  let physical = initialization_fixture_physical()
  let settings_original = b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}"
  let configuration_generation = (9UL, 10UL, 270L)
  let initialization = initialization_fixture_body()
  let configuration = client_local_configuration_custody_body(
    initialization, configuration_generation,
  ).unwrap()
  let journal = client_local_journal_custody_body(
    initialization,
    configuration,
    (11UL, 12UL),
  ).unwrap()
  fn select(
    observed,
    row_size,
    source,
    journal_original,
    generation : (UInt64, UInt64),
  ) {
    select_client_local_journal_installation(
      account, account_original, settings_original, source, initialization,
    ).bind(installed => {
      select_client_local_journal_adoption(
        installed,
        source.root,
        configuration_generation,
        (generation.0, generation.1, row_size),
        configuration,
        journal_original,
        observed,
      )
    })
  }
  let installed = select_client_local_journal_installation(
    account, account_original, settings_original, physical, initialization,
  ).unwrap()
  assert_eq(client_local_journal_installation_state(installed), (3UL, 4UL))
  assert_true(
    select_client_local_journal_adoption(
      installed,
      (3UL, 5UL),
      configuration_generation,
      (11UL, 12UL, 0L),
      configuration,
      journal,
      FirstFile((11UL, 12UL)),
    )
    is Err(ForeignState),
  )
  let current = (11UL, 12UL)
  let first = select(FirstFile(current), 0L, physical, journal, current).unwrap()
  guard first is InitializeOriginal(row) else {
    fail("expected first original")
  }
  assert_eq(row.namespace_name, "client_local_adoption")
  assert_eq(row.row.key, "adoption")
  assert_eq(row.row.revision, 0L)
  assert_eq(row.row.body, journal)
  assert_true(confirm_client_local_journal_adoption(first, Some(row.row)))

  let retained = select(
    RetainedMarker(journal),
    8192L,
    physical,
    journal,
    current,
  ).unwrap()
  assert_true(retained is ObserveRetainedOriginal(_))
  assert_true(confirm_client_local_journal_adoption(retained, Some(row.row)))
  assert_false(confirm_client_local_journal_adoption(retained, None))
  assert_false(
    confirm_client_local_journal_adoption(
      retained,
      Some({ ..row.row, revision: 1L, }),
    ),
  )
  assert_false(
    confirm_client_local_journal_adoption(
      retained,
      Some({ ..row.row, body: b"wrong", }),
    ),
  )
  assert_true(
    select(RetainedMarker(journal), 0L, physical, journal, current)
    is Ok(ObserveRetainedOriginal(_)),
  )
  assert_true(
    select(RetainedMarker(journal), 8192L, physical, journal, (11UL, 13UL))
    is Err(ChangedOriginal),
  )
  assert_true(
    select(RetainedMarker(b"other"), 8192L, physical, journal, current)
    is Err(ChangedOriginal),
  )
  assert_true(
    select(FirstFile((11UL, 13UL)), 0L, physical, journal, current)
    is Err(ChangedOriginal),
  )
  assert_true(
    select(FirstFile(current), 1L, physical, journal, current)
    is Err(ChangedOriginal),
  )
  assert_true(
    select(FirstFile(current), 0L, physical, b"wrong", current)
    is Err(ChangedOriginal),
  )
  assert_true(
    select(CommitUnknown, 0L, physical, journal, current) is Err(CommitUnknown),
  )
  assert_true(
    select(
      FirstFile(current),
      0L,
      { ..physical, state_name: "host", },
      journal,
      current,
    )
    is Err(ForeignState),
  )
  assert_true(
    select(
      FirstFile(current),
      0L,
      { ..physical, root: (3UL, 5UL), },
      journal,
      current,
    )
    is Err(ChangedOriginal),
  )
}
