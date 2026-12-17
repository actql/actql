///|
struct ProcessChannelTestFixture {
  value : ProcessRegionTestFixture
  holder : @executor.NativeScopedExecutorHolder
  borrowed : @executor.NativeScopedDuplexBorrow
  channel : NativeBackedLiveChannel[WorkerTestOriginal, WorkerTestOriginal]
  frame : @resources.ImportedChildLedger
}

///|
fn process_channel_fixture(label : String) -> ProcessChannelTestFixture raise {
  let value = process_fixture(label)
  let holder = process_fixture_holder(label)
  let transport = holder.prepare_duplex().unwrap()
  let borrowed = transport.borrow_transport(holder).unwrap()
  let (writer, reader) = borrowed.parent_descriptors(holder).unwrap()
  let channel = match
    prepare_backed_live_channel_before_spawn(
      value.host,
      value.original,
      value.domain,
      value.child,
      reader,
      writer,
      1L,
    ).unwrap() {
    PreparedLiveChannel(channel) => channel
    _ => fail("same original channel preparation failed")
  }
  let frame = prepare_backed_original_channel_ledger(
    value.host,
    value.original,
    channel,
  ).unwrap()
  start_backed_channel_ledger(value.host, value.original, channel, frame).unwrap()
  reserve_backed_channel_bootstrap(
    value.host,
    value.original,
    channel,
    frame,
    0L,
    32L * test_page_bytes_ffi(),
  ).unwrap()
  { value, holder, borrowed, channel, frame, }
}

///|
fn process_channel_binding(
  fixture : ProcessChannelTestFixture,
  descriptor : Int32,
) -> NativeBackedProcessRegion[WorkerTestOriginal, WorkerTestOriginal] raise {
  let value = fixture.value
  match
    bind_prepared_process_channel_region(
      value.host,
      value.original,
      fixture.channel,
      fixture.holder,
      fixture.borrowed,
      descriptor,
    ).unwrap() {
    ProcessRegionReady(record) => record
    _ => fail("same original process/channel capture failed")
  }
}

///|
fn process_channel_unbound_finish(
  fixture : ProcessChannelTestFixture,
) -> Unit raise {
  let value = fixture.value
  stop_backed_live_channel_transport_use(
    value.host,
    value.original,
    fixture.channel,
  ).unwrap()
  fixture.borrowed.return_transport(fixture.holder).unwrap()
  assert_true(fixture.holder.cleanup())
  retire_backed_channel_bootstrap_after_owner_ack(
    value.host,
    value.original,
    fixture.channel,
    fixture.frame,
  ).unwrap()
  retire_backed_live_channel_after_owner_ack(
    value.host,
    value.original,
    fixture.channel,
  ).unwrap()
  process_fixture_finish(value)
}

///|
test "process channel binding rejects foreign holder and endpoint identities before capture" {
  let fixture = process_channel_fixture("process-channel-foreign")
  let value = fixture.value
  let foreign = process_fixture_holder("process-channel-other")
  let foreign_transport = foreign.prepare_duplex().unwrap()
  let foreign_borrow = foreign_transport.borrow_transport(foreign).unwrap()
  assert_true(
    bind_prepared_process_channel_region(
      value.host,
      value.original,
      fixture.channel,
      foreign,
      fixture.borrowed,
      value.descriptor,
    )
    is Err(Process(@executor.NotHeld)),
  )
  assert_true(!value.scope.has_process())
  assert_true(
    bind_prepared_process_channel_region(
      value.host,
      value.original,
      fixture.channel,
      foreign,
      foreign_borrow,
      value.descriptor,
    )
    is Err(Domain(Bootstrap(Physical(-1)))),
  )
  assert_true(!value.scope.has_process())
  assert_true(fixture.borrowed.require_current(fixture.holder) is Ok(_))
  assert_true(
    fixture.channel.ledger_frame is Some(original) &&
    physical_equal(original, fixture.frame),
  )
  foreign_borrow.return_transport(foreign).unwrap()
  assert_true(foreign.cleanup())
  process_channel_unbound_finish(fixture)
}

///|
test "unstarted process channel keeps generic refusal and requires transport restriction before return" {
  let fixture = process_channel_fixture("process-channel-unstarted")
  let value = fixture.value
  let record = process_channel_binding(fixture, value.descriptor)
  assert_true(
    value.host.require_backed_domain_current(
      value.original,
      value.domain,
      value.child,
    )
    is Err(_),
  )
  let foreign_original = { identity: value.original.identity, }
  assert_true(
    original_backed_channel_ledger_frame(
      value.host,
      foreign_original,
      fixture.channel,
    )
    is Err(Domain(Bootstrap(ForeignOriginal))),
  )
  require_backed_channel_ledger_current(
    value.host,
    value.original,
    fixture.channel,
    fixture.frame,
  ).unwrap()
  require_backed_channel_bootstrap_current(
    value.host,
    value.original,
    fixture.channel,
    fixture.frame,
  ).unwrap()
  assert_true(
    return_process_channel_transport(value.host, value.original, record)
    is Err(Domain(Bootstrap(ReadersPending))),
  )
  assert_false(fixture.holder.cleanup())
  stop_backed_live_channel_transport_use(
    value.host,
    value.original,
    fixture.channel,
  ).unwrap()
  return_process_channel_transport(value.host, value.original, record).unwrap()
  assert_true(fixture.borrowed.parent_descriptors(fixture.holder) is Err(_))
  assert_false(record.retired)
  value.scope.require_region().unwrap()
  abandon_prepared_process_region(value.host, value.original, record).unwrap()
  abandon_prepared_process_region(value.host, value.original, record).unwrap()
  assert_true(record.retired && record.pin_closed)
  assert_true(record.channel is None && record.transport is None)
  assert_true(fixture.channel.retired && !value.domain.has_worker_channel())
  assert_true(!value.scope.has_process())
  value.scope.require_original(value.original).unwrap()
  assert_true(
    original_backed_channel_ledger_frame(
      value.host,
      value.original,
      fixture.channel,
    )
    is Err(Domain(Bootstrap(ForeignOriginal))),
  )
  assert_true(
    value.host.close_backed_read_context(
      value.original,
      value.domain,
      value.child,
    )
    is Err(Bootstrap(Unavailable)),
  )
  assert_true(
    value.scope.retain_channel(() => true) is Err(Bootstrap(AlreadyConsumed)),
  )
  process_fixture_finish(value)
}

///|
test "same process child and scoped stop precede channel metadata and original region retirement" {
  let fixture = process_channel_fixture("process-channel-started")
  let value = fixture.value
  let record = process_channel_binding(fixture, value.descriptor)
  assert_true(
    bind_process_channel_child(value.host, value.original, record)
    is Err(Process(@executor.InvalidConfiguration)),
  )
  assert_false(fixture.channel.child_binding_attempted)
  fixture.holder.spawn_duplex("/usr/bin/true", []).unwrap()
  bind_process_channel_child(value.host, value.original, record).unwrap()
  assert_true(fixture.holder.poll_stop() is Err(@executor.Busy))
  assert_true(
    bind_process_channel_child(value.host, value.original, record) is Err(_),
  )
  assert_false(record.physical_retired || record.retired)
  stop_backed_live_channel_transport_use(
    value.host,
    value.original,
    fixture.channel,
  ).unwrap()
  return_process_channel_transport(value.host, value.original, record).unwrap()
  let stop = process_fixture_stop(fixture.holder)
  value.scope.require_region().unwrap()
  assert_true(
    value.host.close_backed_domain(value.original, value.domain, value.child)
    is Err(Bootstrap(ReadersPending)),
  )
  retire_stopped_process_region(value.host, value.original, record, stop).unwrap()
  retire_stopped_process_region(value.host, value.original, record, stop).unwrap()
  assert_true(record.physical_retired && record.pin_closed && record.retired)
  assert_true(record.channel is None && record.transport is None)
  assert_true(
    value.scope.require_original(value.original)
    is Err(Bootstrap(ForeignOriginal)),
  )
  assert_true(!value.scope.has_process())
  assert_true(fixture.channel.retired && !value.domain.has_worker_channel())

  value.scope.require_region().unwrap()
  process_fixture_finish(value)
}

///|
test "failed same-channel descriptor capture retains original unstarted carrier and cleanup" {
  let fixture = process_channel_fixture("process-channel-pending")
  let value = fixture.value
  let record = match
    bind_prepared_process_channel_region(
      value.host,
      value.original,
      fixture.channel,
      fixture.holder,
      fixture.borrowed,
      -1,
    ).unwrap() {
    ProcessRegionPending(record, Domain(Bootstrap(Physical(-1)))) => record
    _ => fail("bad original capture did not retain its partial carrier")
  }
  assert_true(value.scope.has_process())
  assert_false(record.retired || record.pin_closed)
  assert_true(
    value.host.close_backed_domain(value.original, value.domain, value.child)
    is Err(Bootstrap(ReadersPending)),
  )
  let foreign = { identity: value.original.identity, }
  assert_true(
    abandon_prepared_process_region(value.host, foreign, record)
    is Err(Domain(Bootstrap(ForeignOriginal))),
  )
  assert_true(
    retire_backed_live_channel_after_owner_ack(
      value.host,
      foreign,
      fixture.channel,
    )
    is Err(Bootstrap(ForeignOriginal)),
  )
  assert_true(value.scope.has_process())
  assert_true(value.domain.has_worker_channel())
  stop_backed_live_channel_transport_use(
    value.host,
    value.original,
    fixture.channel,
  ).unwrap()
  return_process_channel_transport(value.host, value.original, record).unwrap()
  abandon_prepared_process_region(value.host, value.original, record).unwrap()
  assert_true(record.retired && fixture.channel.retired)
  assert_true(record.channel is None && record.transport is None)
  assert_true(!value.scope.has_process())
  process_fixture_finish(value)
}

///|
test "process channel keeps its original process and frame on a second preparation" {
  let fixture = process_channel_fixture("process-channel-held-owner")
  let value = fixture.value
  let record = process_channel_binding(fixture, value.descriptor)
  assert_true(
    bind_prepared_process_channel_region(
      value.host,
      value.original,
      fixture.channel,
      fixture.holder,
      fixture.borrowed,
      value.descriptor,
    )
    is Err(Domain(Bootstrap(ReadersPending))),
  )
  assert_true(value.scope.has_process())
  assert_true(
    fixture.channel.ledger_frame is Some(original) &&
    physical_equal(original, fixture.frame),
  )
  stop_backed_live_channel_transport_use(
    value.host,
    value.original,
    fixture.channel,
  ).unwrap()
  return_process_channel_transport(value.host, value.original, record).unwrap()
  abandon_prepared_process_region(value.host, value.original, record).unwrap()
  process_fixture_finish(value)
}
