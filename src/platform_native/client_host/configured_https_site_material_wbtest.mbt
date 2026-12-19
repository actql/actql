///|
#cfg(target="js")
test "adopted Site returns construction backing to a Request while keeping its material" {
  let mib = 1048576L
  let limits = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap()
  let (read_budget, read_limits) = @arena.installed_local_read_budget(
    limits,
    8L * mib,
  )
  let read_bytes = read_limits.retained_bytes + read_limits.execution_bytes
  let journal_bytes = @arena.installed_local_journal_capacity()
  let (pinned_bytes, site_limits) = @arena.installed_local_site_initial_capacity(
    read_budget, read_limits,
  )
  let site_bytes = site_limits.retained_bytes + site_limits.execution_bytes
  assert_eq(pinned_bytes + site_bytes, read_bytes)
  let retained = 48L * mib
  let workspace = 56L * mib
  let host_bytes = read_bytes +
    journal_bytes +
    pinned_bytes +
    retained +
    2L * mib
  let (host_limits, journal_limits) = @arena.installed_local_host_journal_limits(
    host_bytes,
    journal_bytes,
    request_preparation=Some(limits),
  )
  let host = @arena.open_installed_arena_pinned_local_read(
    "0123456789012345678901234567890123456789",
    Bytes::make(32, 17),
    {
      host_bytes,
      host_limits,
      host_control_bytes: mib,
      journal_wal_bytes: 0L,
      read_bytes: pinned_bytes,
      read_limits,
      read_budget,
      journal_bytes,
      journal_limits,
      consumer_retained: mib,
      consumer_execution: 8L * mib,
    },
    grow_in_process_read=true,
  ).unwrap()
  let (arena, read, pinned_resources) = host.originals().unwrap()
  arena.enter_local_host_phase(pinned_resources, HostRead).unwrap()
  arena.prepare_domain_original_read_construction(read, mib, mib, 0L).unwrap()
  arena.leave_local_host_phase(pinned_resources).unwrap()
  let environment = source_policy_environment()
  let (publication, _) = native_local_file_publication(environment, [], []).unwrap()
  let input = Ref(7)
  let site = prepare_native_local_installed_site_material(host, input).unwrap()
  let seed = site.acquire(site_limits).unwrap()
  site.accept_cleanup()
  let material : @resources.PreparationCapacity[
    Ref[Int32],
    (Ref[Int32], @source_publication.PreparedPublishedQueryEnvironment),
  ] = @resources.continue_preparation_capacity(seed, input).unwrap()
  let quote = @execution.execution_capacity(retained + 2L * mib, workspace).unwrap()
  @local.reserve_installed_source_construction(material, input, quote).unwrap()
  let first = @resources.begin_preparation_io(material, input, 16384L).unwrap()
  let second = @resources.begin_preparation_io(material, input, 16384L).unwrap()
  @resources.charge_preparation_io(first, 4L).unwrap()
  @resources.charge_preparation_io(second, 8L).unwrap()
  @resources.finish_preparation_io_after_cleanup(first).unwrap()
  @resources.finish_preparation_io_after_cleanup(second).unwrap()
  @local.complete_installed_source_material(
    material,
    input,
    input,
    publication,
    @execution.execution_capacity(retained, retained).unwrap(),
  ).unwrap()
  assert_eq(
    @resources.preparation_capacity_reserved_extents(material, input).unwrap(),
    (retained, 0L),
  )

  assert_true(site.leave())
  arena.require_local_host_resources_current(pinned_resources).unwrap()

  let unreturned = host.prepare_local_request_scope(Ref(8)).unwrap()
  assert_true(
    unreturned.acquire(read_bytes, limits, {
      bootstrap_retained: mib,
      bootstrap_execution: mib,
    })
    is Err(_),
  )
  unreturned.close().unwrap()
  assert_true(site.finish_construction(true))

  let request = Ref(8)
  let scope = host.prepare_local_request_scope(request).unwrap()
  let (_, admission) = scope
    .acquire(read_bytes, limits, {
      bootstrap_retained: mib,
      bootstrap_execution: mib,
    })
    .unwrap()
  scope.close().unwrap()
  @resources.cleanup_backed_preparation_admission(admission).unwrap()
  assert_true(@local.retire_installed_source_material(material, input).unwrap())
  assert_true(site.close())
  host.close().unwrap()
}
