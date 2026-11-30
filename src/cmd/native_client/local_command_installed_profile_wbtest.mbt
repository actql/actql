///|
test "installed platform matches only the actual compiled target" {
  for platform in ["", "linux-x64", "linux-arm64-gnu", "darwin-x64"] {
    assert_false(command_compiled_platform_matches(platform))
  }
  match command_compiled_platform_ffi() {
    1 => {
      assert_true(command_compiled_platform_matches("darwin-arm64"))
      assert_false(command_compiled_platform_matches("linux-x64-gnu"))
    }
    2 => {
      assert_true(command_compiled_platform_matches("linux-x64-gnu"))
      assert_false(command_compiled_platform_matches("darwin-arm64"))
    }
    _ => {
      assert_false(command_compiled_platform_matches("darwin-arm64"))
      assert_false(command_compiled_platform_matches("linux-x64-gnu"))
    }
  }
  assert_true(command_preparation_invocation.val is None)
}

///|
test "ordinary Local adopt sql and saved result select the joint storage profile" {
  let cases = [
    (
      [
        "actql", "--mode", "local", "--state-dir", "/original", "result", "run-1",
      ],
      true,
    ),
    (["actql", "--mode", "local", "result", "run-1"], true),
    (["actql", "--mode", "local", "adopt"], true),
    (["actql", "--mode", "local", "adopt", "--initialize-signing"], false),
    (["actql", "--mode", "local", "adopt", "--migrate-journal"], false),
    (
      [
        "actql", "--mode", "local", "--state-dir", "/original", "sql", "SELECT 1 AS n",
        "--format", "jsonl",
      ],
      true,
    ),
    (
      [
        "actql", "--mode", "local", "--config-file", "config.json", "sql", "SELECT 1 AS n",
        "--format", "jsonl",
      ],
      false,
    ),
    (
      [
        "actql", "--mode", "local", "--state-dir", "/original", "result", "run-1",
        "--output", "./out.jsonl",
      ],
      true,
    ),
    (
      [
        "actql", "--mode", "local", "--state-dir", "/original", "--config-file",
        "config.json", "result", "run-1",
      ],
      false,
    ),
    (
      [
        "actql", "--mode", "remote", "--state-dir", "/original", "result", "run-1",
      ],
      false,
    ),
  ]
  for (arguments, selected) in cases {
    let control = parse_native_initial_arguments(arguments, false)
    assert_eq(
      local_command_default_publication_snapshot(control.matches.unwrap()),
      if selected {
        Some(8L * 1048576L)
      } else {
        None
      },
    )
    command_initial_control_keep_alive(control)
  }
}

///|
// These tests distinguish the actual compiled provider from ordinary Core's
// unselected profile. A failed arbitrary layout is never accepted as fallback;
// selected Native artifact acceptance remains independently mandatory.
fn local_command_test_selected_layout() -> Bool raise {
  // Leave room for the real control pages: a one-page domain is invalid
  // even when its provider is selected because control must be smaller.
  let necessary = @initial_bootstrap.execution_domain_necessary_bytes(
    native_storage_page_bytes() * 64L,
    1L,
  )
  if necessary <= 0L {
    assert_eq(necessary, -1L)
    assert_eq(local_command_domain_bytes(1L), None)
    false
  } else {
    true
  }
}

///|
fn local_command_test_unselected_profile_refusal() -> Unit raise {
  let failure = try {
    ignore(local_command_installed_profile("a".repeat(40), "b".repeat(64)))
    "unexpected installed profile"
  } catch {
    ClientStop(message) => message
  }
  assert_eq(failure, "LocalCommandPreparationLayoutUnavailable")
}

///|
// Actual compiled layout queries only. No Host, backing, Read, Library or
// numerical funding is acquired by these profile assertions.
test "static profile uses its selected layout or refuses before backing" {
  if local_command_test_selected_layout() {
    let mib = 1048576L
    let profile = local_command_installed_profile(
      "a".repeat(40),
      "b".repeat(64),
    )
    assert_true(
      profile.native_storage.read_selection is CommandReadFiniteFacility(value) &&
      value == 96L * mib,
    )
    assert_true(
      profile.native_storage.sqlite_domain_selection
      is CommandSqliteDomainFiniteFacility(value) &&
      value == 48L * mib,
    )
    assert_eq(profile.sqlite_heap_bytes, 32L * mib)
    assert_eq(profile.read_budget.bootstrap_retained, mib)
    assert_eq(profile.read_budget.bootstrap_execution, mib)
    assert_eq(profile.read_budget.workspace_execution, 8L * mib)
    assert_eq(profile.read_budget.read_retained, 7L * mib)
    assert_eq(profile.read_budget.read_execution, 96L * mib)
    assert_eq(
      profile.read_domain_limits.retained_bytes,
      @local_values.client_local_preparation_initial_limits(
        @local_values.client_local_resource_policy(),
      ).unwrap().retained_bytes,
    )
    assert_eq(
      profile.read_domain_limits.execution_bytes,
      @local_values.client_local_preparation_initial_limits(
        @local_values.client_local_resource_policy(),
      ).unwrap().execution_bytes,
    )
    assert_eq(profile.sqlite_domain_limits.execution_bytes, 48L * mib)
    let payload = profile.read_domain_limits.retained_bytes +
      profile.read_domain_limits.execution_bytes
    assert_true(
      @initial_bootstrap.execution_domain_necessary_bytes(
        profile.read_domain_bytes,
        payload,
      ) <=
      profile.read_domain_bytes,
    )
    assert_true(
      @initial_bootstrap.execution_domain_necessary_bytes(
        profile.sqlite_domain_bytes,
        48L * mib,
      ) <=
      profile.sqlite_domain_bytes,
    )
    assert_true(
      @local_sqlite.command_domain_necessary_bytes(
        profile.sqlite_domain_bytes,
        profile.sqlite_heap_bytes,
      ).unwrap() <=
      48L * mib,
    )
    assert_true(
      profile.read_domain_bytes + profile.sqlite_domain_bytes >= payload,
    )
    assert_true(
      profile.arena_bytes >=
      profile.read_domain_bytes +
      profile.sqlite_domain_bytes +
      profile.control_bytes,
    )
    assert_eq(
      @initial_bootstrap.command_backing_control_necessary_bytes(
        profile.arena_bytes,
      ),
      Some(profile.control_bytes),
    )
    let storage = quote_local_command_native_storage(profile).unwrap()
    assert_eq(storage.read_facility_ceiling, Some(96L * mib))
    assert_eq(storage.sqlite_domain_facility_ceiling, Some(48L * mib))
    assert_eq(storage.snapshot_bytes, 8L * mib)
    // Count is the later configured Journal policy, not a preallocated facility.
    assert_true(storage.covers_journal(profile.source, 1025, 8L * mib))
  } else {
    local_command_test_unselected_profile_refusal()
  }
  assert_true(command_preparation_invocation.val is None)
  assert_true(initial_crypto_invocation.val is None)
}

///|
test "business profile requires selected layout for enclosing original control" {
  if local_command_test_selected_layout() {
    let profile = local_command_installed_profile(
      "a".repeat(40),
      "b".repeat(64),
    )
    let (combined, business) = local_command_source_free_business_profile(
      profile,
    )
    assert_eq(
      business.limits,
      @local_values.client_local_preparation_initial_limits(
        @local_values.client_local_resource_policy(),
      ).unwrap(),
    )
    assert_eq(business.limits.retained_bytes, 536870912L)
    assert_eq(business.limits.execution_bytes, 536870912L)
    assert_eq(
      [
        combined.read_budget.bootstrap_retained,
        combined.read_budget.bootstrap_execution,
        combined.read_budget.workspace_execution,
        combined.read_budget.read_retained,
        combined.read_budget.read_execution,
      ],
      [
        profile.read_budget.bootstrap_retained,
        profile.read_budget.bootstrap_execution,
        profile.read_budget.workspace_execution,
        profile.read_budget.read_retained,
        profile.read_budget.read_execution,
      ],
    )
    assert_true(
      combined.native_storage.read_selection is CommandReadFiniteFacility(value) &&
      value == 96L * 1048576L,
    )
    assert_true(
      combined.native_storage.sqlite_domain_selection
      is CommandSqliteDomainFiniteFacility(value) &&
      value == 48L * 1048576L,
    )
    assert_eq(combined.sqlite_heap_bytes, profile.sqlite_heap_bytes)
    let domains = combined.read_domain_bytes +
      combined.sqlite_domain_bytes +
      business.domain_bytes
    assert_true(combined.arena_bytes >= domains + combined.control_bytes)
    assert_eq(
      @initial_bootstrap.command_backing_control_necessary_bytes(
        combined.arena_bytes,
      ),
      Some(combined.control_bytes),
    )
    assert_eq(combined.host_limits.execution_bytes, combined.arena_bytes)
    quote_local_command_native_storage(combined).unwrap() |> ignore
  } else {
    local_command_test_unselected_profile_refusal()
  }
  assert_true(local_command_domain_bytes(0L) is None)
  assert_true(local_command_domain_bytes(9223372036854775807L) is None)
  assert_true(local_command_backing_layout(0L) is None)
  assert_true(local_command_backing_layout(9223372036854775807L) is None)
  assert_true(command_preparation_invocation.val is None)
  assert_true(initial_crypto_invocation.val is None)
}

///|
test "business demand refusal is capacity not original unavailable" {
  let limits = @local_values.client_local_preparation_initial_limits(
    @local_values.client_local_resource_policy(),
  ).unwrap()
  for
    exceeded in [
      { ..limits, planning_work: limits.planning_work + 1, },
      { ..limits, attempts: limits.attempts + 1, },
      { ..limits, holdings: limits.holdings + 1, },
      { ..limits, transfer_bytes: limits.transfer_bytes + 1L, },
      { ..limits, retained_bytes: limits.retained_bytes + 1L, },
      { ..limits, execution_bytes: limits.execution_bytes + 1L, },
    ] {
    assert_true(
      local_command_business_capacity(exceeded, limits)
      is Err(CommandBusinessCapacity),
    )
  }
  assert_eq(
    command_preparation_cleanup_kind(CommandBusinessCapacity),
    "business-capacity",
  )
  assert_eq(
    command_preparation_cleanup_cause(CommandBusinessCapacity),
    "BusinessCapacityExceeded",
  )
  assert_true(local_command_business_capacity(limits, limits) is Ok(_))
}

///|
test "shared Journal selects its own occupied bytes in ordinary and business profiles" {
  if local_command_test_selected_layout() {
    let source = "a".repeat(40)
    let manifest = "b".repeat(64)
    let original = local_command_installed_profile(source, manifest)
    let shared = local_command_installed_profile(
      source,
      manifest,
      shared_journal_wal=true,
    )
    let quote = quote_local_command_native_storage(shared).unwrap()
    let bytes = quote.journal_shared_wal_bytes
    let CommandSqliteDomainFiniteFacility(legacy) = original.native_storage.sqlite_domain_selection
    let CommandSqliteDomainFiniteFacility(backed) = shared.native_storage.sqlite_domain_selection
    assert_eq(bytes, 131072L)
    assert_eq(backed + bytes, legacy)
    assert_eq(shared.sqlite_heap_bytes, original.sqlite_heap_bytes)
    assert_eq(shared.host_limits.execution_bytes, shared.arena_bytes + bytes)
    assert_true(
      shared.host_limits.execution_bytes <= original.host_limits.execution_bytes,
    )
    let (business, _) = local_command_source_free_business_profile(shared)
    assert_eq(
      business.host_limits.execution_bytes,
      business.arena_bytes + bytes,
    )
    assert_eq(
      quote_local_command_native_storage(business).unwrap().journal_shared_wal_bytes,
      bytes,
    )
    let both = local_command_installed_profile(
      source,
      manifest,
      shared_journal_wal=true,
      publication_snapshot_bytes=Some(8L * 1048576L),
    )
    let quote_both = quote_local_command_native_storage(both).unwrap()
    let publication = quote_both.publication_shared_wal_bytes
    let CommandSqliteDomainFiniteFacility(dual) = both.native_storage.sqlite_domain_selection
    assert_eq(quote_both.journal_shared_wal_bytes, bytes)
    assert_eq(quote_both.publication_snapshot_bytes, Some(8L * 1048576L))
    assert_eq(publication, 131072L)
    assert_eq(dual + publication + bytes, legacy)
    assert_eq(both.sqlite_heap_bytes, original.sqlite_heap_bytes)
    assert_eq(
      both.host_limits.execution_bytes,
      both.arena_bytes + bytes + publication,
    )
    assert_true(
      both.host_limits.execution_bytes <= original.host_limits.execution_bytes,
    )
    let smaller = local_command_installed_profile(
      source,
      manifest,
      shared_journal_wal=true,
      publication_snapshot_bytes=Some(1048576L),
    )
    let quote_smaller = quote_local_command_native_storage(smaller).unwrap()
    assert_eq(quote_smaller.journal_shared_wal_bytes, bytes)
    assert_eq(quote_smaller.publication_shared_wal_bytes, 32768L)
    for profile in [original, shared, both, business] {
      if require_native_command_platform_original() is Ok(_) {
        assert_true(
          prepare_local_command_preparation_original(profile) is Ok(_),
        )
      }
      assert_true(
        prepare_local_command_preparation_original({
          ..profile,
          host_limits: {
            ..profile.host_limits,
            execution_bytes: profile.host_limits.execution_bytes - 1L,
          },
        })
        is Err(CommandNativeStorage(NativeStorageInsufficient)),
      )
      assert_true(
        prepare_local_command_preparation_original({
          ..profile,
          host_limits: {
            ..profile.host_limits,
            execution_bytes: profile.host_limits.execution_bytes + 1L,
          },
        })
        is Err(CommandNativeStorage(NativeStorageInvalidInput)),
      )
      assert_true(
        prepare_local_command_preparation_original({
          ..profile,
          native_storage: { ..profile.native_storage, source: "c".repeat(40), },
        })
        is Err(CommandNativeStorage(NativeStorageInvalidInput)),
      )
    }
  } else {
    local_command_test_unselected_profile_refusal()
  }
}
