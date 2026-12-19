///|
#cfg(target="js")
test "adopted Site material releases initialization work and shares the default Host with a Request" {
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
  let host_bytes = read_bytes + journal_bytes + read_bytes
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
      read_bytes,
      read_limits,
      read_budget,
      journal_bytes,
      journal_limits,
      consumer_retained: mib,
      consumer_execution: 8L * mib,
    },
    site_preparation=true,
  ).unwrap()
  let environment = source_policy_environment()
  let (publication, _) = native_local_file_publication(environment, [], []).unwrap()
  let input = Ref(7)
  let seed = host.begin_site_material(input).unwrap()
  assert_true(host.begin_site_material(input) is Err(ForeignOriginal))
  let material : @resources.PreparationCapacity[
    Ref[Int32],
    (Ref[Int32], @source_publication.PreparedPublishedQueryEnvironment),
  ] = @resources.continue_preparation_capacity(seed, input).unwrap()
  let quote = @execution.execution_capacity(4096L, 8192L).unwrap()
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
    @execution.execution_capacity(4096L, 4096L).unwrap(),
  ).unwrap()

  let request = Ref(8)
  let scope = host.prepare_local_request_scope(request).unwrap()
  let (_, admission) = scope
    .acquire(limits.retained_bytes + limits.execution_bytes, limits, {
      bootstrap_retained: mib,
      bootstrap_execution: mib,
    })
    .unwrap()
  scope.close().unwrap()
  @resources.cleanup_backed_preparation_admission(admission).unwrap()
  assert_true(@local.retire_installed_source_material(material, input).unwrap())
  host.close().unwrap()
}
