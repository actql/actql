///|
/// A live loan of the existing staging record and its named reservation.
/// The Store remains the owner of both if a Write acknowledgement is lost.
struct ClientNodeStagedResult {
  store : ClientNodeGeneratedContentStore
  record : @payload.PublicationResultStagingRecord
  ledger_root : (UInt64, UInt64)
  current : () -> Unit
  output : @publication_host.PublicationOutputExport
  original_completed : () -> Bool
  mut reservation : Int64?
  mut allocation : @node_sqlite.SqliteRecordPoint?
  mut written : Int64
  mut driving : Bool
  mut finished : Bool
}

///|
fn node_staged_result_changed() -> Unit {
  @node_journal.abort_write(
    node_publication_coded_error("LocalPublicationPayloadOriginalChanged"),
  )
}

///|
fn node_staged_result_capacity() -> Unit {
  @node_journal.abort_write(
    node_publication_coded_error("PublicationStoreCapacity"),
  )
}

///|
fn ClientNodeStagedResult::write(
  self : ClientNodeStagedResult,
  change : (@node_journal.WriteRows) -> Unit,
  confirm : (@node_journal.ReadRows) -> Bool,
) -> Result[Unit, @node_journal.HostError] {
  @node_journal.attempt(self.store.current).bind(_ => {
    (self.current)()
    match
      self.store.journal.write(
        (rows, _) => {
          change(rows)
          (self.current)()
        },
        () => (),
      ) {
      Ok(_) => Ok(())
      Err(cause) =>
        match
          self.store.journal.recover(cause, rows => {
            (self.current)()
            confirm(rows)
          }) {
          Ok(true) => Ok(())
          _ => Err(cause)
        }
    }
  })
}

///|
fn ClientNodeStagedResult::stage_point(
  self : ClientNodeStagedResult,
) -> @node_sqlite.SqliteRecordPoint {
  { revision: 0L, body: self.record.encode(), }
}

///|
fn ClientNodeStagedResult::matches_stage(
  self : ClientNodeStagedResult,
  reader : @node_sqlite.SqliteRecordLoan,
) -> Bool {
  reader.matches(
    @payload.PUBLICATION_RESULT_STAGING_NAMESPACE,
    self.record.generation,
    Some(self.stage_point()),
  ) &&
  reader.matches(
    @payload.publication_payload_allocation_namespace(),
    self.record.generation,
    self.allocation,
  ) &&
  node_result_stage_head_absent(reader, self.record.index_key)
}

///|
fn ClientNodeStagedResult::reservation_at(
  self : ClientNodeStagedResult,
  rows : @node_journal.ReadRows,
) -> Int64? {
  match
    node_read_publication_reservation(
      rows,
      @payload.PUBLICATION_PAYLOAD_NAMESPACE,
      self.record.reservation(),
      None,
      (bytes, objects) => Some({ bytes, objects, }),
    ) {
    Some({ bytes, objects: 1L, }) => Some(bytes)
    _ => None
  }
}

///|
fn node_staged_result_capacity_matches(
  rows : @node_journal.ReadRows,
  expected : (Int64, Int64, Int64, Int64)?,
) -> Bool {
  guard expected is Some((bytes, objects, count, total)) &&
    read_node_journal_capacity_snapshot(
      rows,
      @payload.PUBLICATION_PAYLOAD_NAMESPACE,
    )
    is Some(observed) &&
    observed.in_namespace is Some(usage) else {
    return false
  }
  usage.bytes == bytes &&
  usage.objects == objects &&
  usage.count == count &&
  observed.total == total &&
  !observed.records_present &&
  !observed.payload_bytes_present
}

///|
fn ClientNodeStagedResult::adjust_reservation(
  self : ClientNodeStagedResult,
  rows : @node_journal.WriteRows,
  required : Int64,
  on_adjusted : (Int64, (Int64, Int64, Int64, Int64)) -> Unit,
) -> Unit {
  let namespace_name = @payload.PUBLICATION_PAYLOAD_NAMESPACE
  let key = self.record.reservation()
  let previous = self.reservation
  let before = previous.unwrap_or(0L)
  let read = node_content_write_as_read(rows)
  let observed = node_read_publication_reservation(
    read,
    namespace_name,
    key,
    None,
    (bytes, objects) => Some({ bytes, objects, }),
  )
  guard (match (previous, observed) {
    (None, None) => true
    (Some(expected), Some({ bytes, objects: 1L, })) => expected == bytes
    _ => false
  }) else {
    node_staged_result_changed()
    return
  }
  node_content_usage(rows, namespace_name, (
    present,
    used,
    objects,
    count,
    total,
  ) => {
    let capacity = (self.store.remaining_capacity)()
    let initial = previous is None
    guard used >= before && count == objects && count <= total else {
      node_staged_result_changed()
      return
    }
    let available = capacity.bytes - (used - before)
    guard (!initial || available >= 1L) &&
      @capacity_arithmetic.journal_reservation_fits(
        (used, objects),
        (required - before, if initial { 1L } else { 0L }),
        (capacity.bytes, capacity.objects),
      ) &&
      (
        !initial ||
        @capacity_arithmetic.journal_reservation_fits(
          (total, 0L),
          (1L, 0L),
          (self.store.max_reservations, 0L),
        )
      ) &&
      self.record.reserve_append(before, required, available) is Some(bytes) else {
      node_staged_result_capacity()
      return
    }
    guard @capacity_arithmetic.journal_reservation_totals_after(
        (count, used, objects),
        previous.map(value => (value, 1L)),
        Some((bytes, 1L)),
      )
      is Ok((next_count, next_bytes, next_objects)) else {
      node_staged_result_changed()
      return
    }
    let next_total = if initial { total + 1L } else { total }
    if initial {
      node_content_add_reservation(rows, namespace_name, key, bytes)
      node_content_replace_total(rows, total, next_total)
    } else {
      node_content_resize_reservation(rows, namespace_name, key, before, bytes)
    }
    if present {
      node_content_replace_usage(
        rows, namespace_name, used, objects, count, next_bytes, next_objects, next_count,
      )
    } else {
      node_content_insert_usage(
        rows, namespace_name, next_bytes, next_objects, next_count,
      )
    }
    on_adjusted(bytes, (next_bytes, next_objects, next_count, next_total))
  })
}

///|
fn ClientNodeStagedResult::reserve(
  self : ClientNodeStagedResult,
) -> Result[Unit, @node_journal.HostError] {
  let (device, inode) = self.ledger_root
  let namespace_name = @payload.publication_payload_allocation_namespace()
  let generation = self.record.generation
  let allocation_body = @payload.encode_publication_payload_allocation(
    self.record.directory(),
    None,
  )
  let allocation : @node_sqlite.SqliteRecordPoint = {
    revision: 0L,
    body: allocation_body,
  }
  let mut expected = None
  self
  .write(
    rows => {
      let reader = rows.record_reader()
      guard node_result_stage_head_absent(reader, self.record.index_key) &&
        node_result_stage_run_matches(
          rows,
          self.record,
          self.store.authority,
          device,
          inode,
        ) &&
        reader.observe(@payload.PUBLICATION_PAYLOAD_NAMESPACE, generation)
        is Ok(None) &&
        reader.observe(
          @payload.PUBLICATION_RESULT_STAGING_NAMESPACE,
          generation,
        )
        is Ok(None) &&
        reader.observe(namespace_name, generation) is Ok(None) else {
        node_staged_result_changed()
        return
      }
      self.adjust_reservation(rows, 0L, (_, counts) => {
        expected = Some(counts)
        rows.insert(
          @payload.PUBLICATION_RESULT_STAGING_NAMESPACE,
          generation,
          self.stage_point().body,
        )
        rows.insert(namespace_name, generation, allocation_body)
      })
    },
    rows => {
      let reader = rows.record_reader()
      reader.matches(
        @payload.PUBLICATION_RESULT_STAGING_NAMESPACE,
        generation,
        Some(self.stage_point()),
      ) &&
      reader.matches(namespace_name, generation, Some(allocation)) &&
      self.reservation_at(rows) == Some(0L) &&
      node_staged_result_capacity_matches(rows, expected)
    },
  )
  .map(_ => {
    self.allocation = Some(allocation)
    self.reservation = Some(0L)
  })
}

///|
fn ClientNodeStagedResult::confirm_directory(
  self : ClientNodeStagedResult,
  physical : @payload.PublicationPayloadOwnership,
) -> Result[Unit, @node_journal.HostError] {
  guard self.allocation is Some(previous) && previous.revision == 0L else {
    return Err(
      node_publication_coded_error("LocalPublicationPayloadOriginalChanged"),
    )
  }
  let namespace_name = @payload.publication_payload_allocation_namespace()
  let generation = self.record.generation
  let body = @payload.encode_publication_payload_allocation(
    self.record.directory(),
    Some(physical),
  )
  let replacement : @node_sqlite.SqliteRecordPoint = { revision: 1L, body, }
  self
  .write(
    rows => {
      guard self.matches_stage(rows.record_reader()) &&
        rows
        .record_writer()
        .replace_exact_at(
          namespace_name,
          generation,
          previous,
          replacement.revision,
          body,
        ) else {
        node_staged_result_changed()
        return
      }
    },
    rows => {
      rows
      .record_reader()
      .matches(namespace_name, generation, Some(replacement)) &&
      rows
      .record_reader()
      .matches(
        @payload.PUBLICATION_RESULT_STAGING_NAMESPACE,
        generation,
        Some(self.stage_point()),
      ) &&
      self.reservation_at(rows) == Some(0L)
    },
  )
  .map(_ => self.allocation = Some(replacement))
}

///|
fn ClientNodeStagedResult::reserve_through(
  self : ClientNodeStagedResult,
  required : Int64,
) -> Result[Unit, @node_journal.HostError] {
  guard self.reservation is Some(previous) else {
    return Err(
      node_publication_coded_error("LocalPublicationPayloadOriginalChanged"),
    )
  }
  if required <= previous {
    return Ok(())
  }
  let mut reserved = previous
  let mut expected = None
  self
  .write(
    rows => {
      guard self.matches_stage(rows.record_reader()) else {
        node_staged_result_changed()
        return
      }
      self.adjust_reservation(rows, required, (value, counts) => {
        reserved = value
        expected = Some(counts)
      })
    },
    rows => {
      reserved >= required &&
      self.matches_stage(rows.record_reader()) &&
      self.reservation_at(rows) == Some(reserved) &&
      node_staged_result_capacity_matches(rows, expected)
    },
  )
  .map(_ => self.reservation = Some(reserved))
}

///|
/// Derive the staging key from the same Publisher, attempt and Store as the
/// completed Result. Authorization is evaluated before the first acquisition.
fn begin_node_staged_result(
  store : ClientNodeGeneratedContentStore,
  output : @publication_host.PublicationOutputExport,
  publisher : @publication.PublicationPublisherPort,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  ledger_device : UInt64,
  ledger_inode : UInt64,
  max_bytes : Int32,
  current : () -> Unit,
  original_completed : () -> Bool,
) -> Result[ClientNodeStagedResult, @node_journal.HostError] {
  let changed = node_publication_coded_error(
    "LocalPublicationPayloadOriginalChanged",
  )
  guard publisher.reclaims_unpublished_results() &&
    @publication.project_publication_request_context(request) is Ok(context) else {
    return Err(changed)
  }
  match publisher.check(request, attempt, store.authority, Request, None) {
    Ok(_) => ()
    Err(issue) =>
      return Err(client_node_publication_write_error(PublisherRefused(issue)))
  }
  let limits = node_committed_result_limits()
  guard @publication.publication_index_scope_storage_key(
      context.namespace_id,
      context.authority_scope_cid,
      context.run_definition_cid,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    is Ok(index_key) &&
    @payload.PublicationResultStagingRecord::prepare(
      context.run_definition_cid,
      @publication.publication_contract_identity(attempt),
      client_node_result_payload_generation(),
      index_key,
      max_bytes.to_int64(),
    )
    is Ok(record) &&
    output.start_logical_mirror() is Ok(_) else {
    return Err(changed)
  }
  let staged = {
    store,
    record,
    ledger_root: (ledger_device, ledger_inode),
    current,
    output,
    original_completed,
    reservation: None,
    allocation: None,
    written: 0L,
    driving: false,
    finished: false,
  }
  staged.reserve().map(_ => staged)
}

///|
pub(all) struct ClientNodeResultStagingRequest {
  publisher : @publication.PublicationPublisherPort
  request : @publication.PublicationContract
  attempt : @publication.PublicationContract
  definition : @publication.PublicationContract
  invocation : @publication.PublicationContract
  ledger_device : UInt64
  ledger_inode : UInt64
  max_bytes : Int32
  can_begin : () -> Bool
  current : () -> Unit
}

///|
fn ClientNodeResultStagingRequest::begin(
  self : Self,
  store : ClientNodeGeneratedContentStore,
  output : StrategyHostOutputExport,
  original_completed : () -> Bool,
) -> Result[ClientNodeStagedResult, @node_journal.HostError] {
  guard (self.can_begin)() else {
    return Err(
      node_publication_coded_error("ClientNodeValuesResultPayloadUnavailable"),
    )
  }
  begin_node_staged_result(
    store,
    output.core,
    self.publisher,
    self.request,
    self.attempt,
    self.ledger_device,
    self.ledger_inode,
    self.max_bytes,
    self.current,
    original_completed,
  )
}

///|
#export_name("clientBeginNodeValuesResultStaging")
pub fn client_begin_node_values_result_staging(
  store : ClientNodeGeneratedContentStore,
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  output : StrategyHostOutputExport,
  request : ClientNodeResultStagingRequest,
) -> Result[ClientNodeStagedResult, @node_journal.HostError] {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(host),
  )
  guard output.core.matches_captured_run(run) else {
    return Err(
      node_publication_coded_error("LocalPublicationPayloadOriginalChanged"),
    )
  }
  request.begin(store, output, () => output.core.matches_captured_run(run))
}

///|
#export_name("clientBeginNodeInferResultStaging")
pub fn client_begin_node_infer_result_staging(
  store : ClientNodeGeneratedContentStore,
  original : @infer_host.ResultPublication,
  output : StrategyHostOutputExport,
  request : ClientNodeResultStagingRequest,
) -> Result[ClientNodeStagedResult, @node_journal.HostError] {
  guard @infer_host.result_publication_matches_export(
    original,
    output.core,
    request.definition,
    request.invocation,
  ) else {
    return Err(
      node_publication_coded_error("LocalPublicationPayloadOriginalChanged"),
    )
  }
  request.begin(store, output, () => {
    @infer_host.result_publication_matches_export(
      original,
      output.core,
      request.definition,
      request.invocation,
    )
  })
}

///|
#export_name("clientBeginNodeSerialResultStaging")
pub fn client_begin_node_serial_result_staging(
  store : ClientNodeGeneratedContentStore,
  selection : @publication_host.ClientResultTransformationPreparation,
  generation : @publication_host.ClientSerializationGeneration,
  output : StrategyHostOutputExport,
  request : ClientNodeResultStagingRequest,
) -> Result[ClientNodeStagedResult, @node_journal.HostError] {
  guard selection.matches_pending_serialization_export(
    output.core,
    generation,
    request.definition,
  ) else {
    return Err(
      node_publication_coded_error("LocalPublicationPayloadOriginalChanged"),
    )
  }
  request.begin(store, output, () => {
    selection.matches_serialization_export(
      output.core,
      generation,
      request.definition,
    )
  })
}

///|
pub(all) struct ClientNodeResultStagingFilePorts {
  open_directory : (String) -> Unit
  sync_directory : () -> @payload.PublicationPayloadOwnership
  open_writer : (String, Int64) -> Unit
}

///|
#export_name("clientOpenNodeStagedResultWriter")
pub fn client_open_node_staged_result_writer(
  value : ClientNodeStagedResult,
  ports : ClientNodeResultStagingFilePorts,
) -> Result[Unit, @node_journal.HostError] {
  guard value.reservation == Some(0L) &&
    value.allocation is Some({ revision: 0L, .. }) else {
    return Err(
      node_publication_coded_error("LocalPublicationPayloadOriginalChanged"),
    )
  }
  @node_journal.attempt(() => {
    (value.current)()
    (ports.open_directory)(value.record.directory())
    (ports.sync_directory)()
  })
  .bind(directory => value.confirm_directory(directory))
  .bind(_ => {
    @node_journal.attempt(() => {
      (value.current)()
      (ports.open_writer)(
        @payload.PUBLICATION_PAYLOAD_ALLOCATION_FILE,
        value.record.max_bytes,
      )
    })
  })
}

///|
#export_name("clientVisitNodeStagedResultStorage")
pub fn client_visit_node_staged_result_storage(
  value : ClientNodeStagedResult,
  visit : (String, String, Bytes, Int64, Bytes) -> Bool,
) -> Bool {
  guard value.finished &&
    value.reservation is None &&
    value.allocation is Some({ revision, body, }) else {
    return false
  }
  visit(
    @payload.PUBLICATION_RESULT_STAGING_NAMESPACE,
    value.record.generation,
    value.stage_point().body,
    revision,
    body,
  )
}

///|
/// Give the existing recovery owner the same stage after the writer has
/// closed. An unconfirmed promotion is left to the existing cold observer.
#export_name("clientCancelNodeStagedResult")
pub fn client_cancel_node_staged_result(
  value : ClientNodeStagedResult,
  files : NodeEffectRetirementFiles,
  root : NodeEffectRetirementDirectory,
) -> Result[Unit, @node_journal.HostError] {
  let pending = node_publication_coded_error("PublicationStoreCleanupPending")
  let namespace_name = @payload.PUBLICATION_RESULT_STAGING_NAMESPACE
  let key = value.record.generation
  fn absent(rows : @node_journal.ReadRows) {
    rows.record_reader().observe(namespace_name, key) is Ok(None) &&
    value.reservation_at(rows) is None
  }
  let journal = value.store.journal
  let outcome = journal.write(
    (rows, _) => {
      (value.store.current)()
      let reader = rows.record_reader()
      if absent(node_content_write_as_read(rows)) {
        return
      }
      guard value.matches_stage(reader) &&
        reader.observe(@payload.PUBLICATION_PAYLOAD_NAMESPACE, key) is Ok(None) else {
        @node_journal.abort_write(pending)
        return
      }
      node_reclaim_unpromoted_result_staging(
        rows,
        value.record,
        value.stage_point(),
        files,
        root,
      )
      if !absent(node_content_write_as_read(rows)) {
        @node_journal.abort_write(pending)
      }
    },
    () => (),
  )
  let cancelled = match outcome {
    Ok(_) => Ok(())
    Err(cause) =>
      if journal.recover(cause, absent) is Ok(true) {
        Ok(())
      } else {
        Err(cause)
      }
  }
  cancelled.map(_ => {
    value.reservation = None
    value.allocation = None
  })
}

///|
#export_name("clientNodeStagedResultPending")
pub fn client_node_staged_result_pending(
  value : ClientNodeStagedResult,
) -> Bool {
  value.reservation is Some(_)
}

///|
extern "js" fn staged_result_async(
  start : () -> @js_async.Promise[Unit],
) -> @js_async.Promise[Unit] = "async start => start()"

///|
extern "js" fn staged_result_after(
  pending : @js_async.Promise[Bool],
  next : (Bool) -> @js_async.Promise[Unit],
) -> @js_async.Promise[Unit] = "(pending, next) => pending.then(next)"

///|
extern "js" fn staged_result_done() -> @js_async.Promise[Unit] = "() => Promise.resolve()"

///|
extern "js" fn staged_result_throw(
  cause : @node_journal.HostError,
) -> @js_async.Promise[Unit] = "cause => { throw cause; }"

///|
/// Own the export/append/finish order. The host ports provide the same
/// charged advance and cancellation observations as the original export.
#export_name("clientDriveNodeStagedResult")
pub fn client_drive_node_staged_result(
  value : ClientNodeStagedResult,
  next : () -> @js_async.Promise[Bool],
  write : (Bytes) -> Unit,
) -> @js_async.Promise[Unit] {
  fn advance() {
    (value.current)()
    staged_result_after(next(), has_batch => {
      (value.current)()
      if has_batch {
        match value.append_batch(write) {
          Ok(true) => advance()
          Ok(false) =>
            staged_result_throw(
              node_publication_coded_error(
                "LocalPublicationPayloadOriginalChanged",
              ),
            )
          Err(cause) => staged_result_throw(cause)
        }
      } else {
        guard value.output.finish() is Ok(_) else {
          return staged_result_throw(
            node_publication_coded_error("InvalidDurableResultPayloadBatch"),
          )
        }
        match value.append_batch(write) {
          Ok(true) => {
            value.finished = true
            staged_result_done()
          }
          Ok(false) =>
            staged_result_throw(
              node_publication_coded_error(
                "LocalPublicationPayloadOriginalChanged",
              ),
            )
          Err(cause) => staged_result_throw(cause)
        }
      }
    })
  }
  staged_result_async(() => {
    guard !value.driving else {
      return staged_result_throw(
        node_publication_coded_error("LocalPublicationPayloadOriginalChanged"),
      )
    }
    value.driving = true
    advance()
  })
}

///|
fn ClientNodeStagedResult::append_batch(
  self : ClientNodeStagedResult,
  write : (Bytes) -> Unit,
) -> Result[Bool, @node_journal.HostError] {
  guard self.allocation is Some({ revision: 1L, .. }) && !self.finished else {
    return Err(
      node_publication_coded_error("LocalPublicationPayloadOriginalChanged"),
    )
  }
  self.output
  .transfer_mirrored_payload(
    () => 65536,
    chunk => {
      let needed = self.written + chunk.length().to_int64()
      self
      .reserve_through(needed)
      .bind(_ => {
        @node_journal.attempt(() => {
          (self.current)()
          write(chunk)
          (self.current)()
          self.written = needed
        })
      })
    },
    _ => (Ok(()) : Result[Unit, Unit]),
  )
  .map_err(issue => {
    match issue {
      Write(cause) => cause
      _ =>
        node_publication_coded_error("LocalPublicationPayloadOriginalChanged")
    }
  })
}

///|
fn ClientNodeStagedResult::promote(
  self : ClientNodeStagedResult,
  value : ClientNodeValuesResultPayload,
) -> Result[Unit, @node_journal.HostError] {
  let request = value.request
  let size = @payload.publication_payload_request_max_bytes(request)
  guard self.finished &&
    self.record.matches_payload(request) &&
    @payload.publication_payload_request_store_authority(request) ==
    self.store.authority &&
    size == self.written &&
    self.reservation is Some(reserved) &&
    size <= reserved &&
    self.allocation is Some({ revision: 1L, body: allocation, }) &&
    @payload.publication_payload_record_durable_json(value.record) is Ok(wire) else {
    return Err(
      node_publication_coded_error("LocalPublicationPayloadOriginalChanged"),
    )
  }
  let namespace_name = @payload.PUBLICATION_PAYLOAD_NAMESPACE
  let key = self.record.generation
  let intent = @utf8.encode(wire)
  let mut expected = None
  self
  .write(
    rows => {
      let read = node_content_write_as_read(rows)
      guard self.matches_stage(rows.record_reader()) &&
        self.reservation_at(read) == Some(reserved) &&
        node_read_publication_reservation(read, namespace_name, key, None, (
          bytes,
          objects,
        ) => Some({ bytes, objects, }))
        is None else {
        node_staged_result_changed()
        return
      }
      node_content_usage(rows, namespace_name, (
        present,
        used,
        objects,
        count,
        total,
      ) => {
        guard present &&
          used >= reserved &&
          count == objects &&
          count <= total &&
          @capacity_arithmetic.journal_reservation_totals_after(
            (count, used, objects),
            Some((reserved, 1L)),
            Some((size, 1L)),
          )
          is Ok((next_count, next_bytes, next_objects)) else {
          node_staged_result_changed()
          return
        }
        node_content_remove_reservation(
          rows,
          namespace_name,
          self.record.reservation(),
          reserved,
        )
        node_content_add_reservation(rows, namespace_name, key, size)
        if next_bytes != used {
          node_content_replace_usage(
            rows, namespace_name, used, objects, count, next_bytes, next_objects,
            next_count,
          )
        }
        rows.insert(namespace_name, key, intent)
        expected = Some((next_bytes, next_objects, next_count, total))
      })
    },
    rows => {
      self.matches_stage(rows.record_reader()) &&
      self.reservation_at(rows) is None &&
      node_read_publication_reservation(rows, namespace_name, key, None, (
        bytes,
        objects,
      ) => Some({ bytes, objects, }))
      is Some({ bytes, objects: 1L, }) &&
      bytes == size &&
      rows.matches_exact(namespace_name, key, 0L, intent) &&
      node_staged_result_capacity_matches(rows, expected)
    },
  )
  .map(_ => {
    value.allocation_record = Some((1, allocation))
    self.reservation = None
  })
}

///|
/// Convert the staging reservation to the already admitted material without
/// another object charge. The final sparse publication still verifies the
/// signed binding and the original file through its existing gates.
#export_name("clientPromoteNodeStagedResult")
pub fn client_promote_node_staged_result(
  value : ClientNodeStagedResult,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  max_depth : Int32,
  accept : (String, Bytes, Int32, Int32, String, String, String) -> Bool,
) -> Result[ClientNodeValuesResultPayload, @node_journal.HostError] {
  let changed = node_publication_coded_error(
    "LocalPublicationPayloadOriginalChanged",
  )
  guard value.finished &&
    (value.original_completed)() &&
    @publication.publication_contract_identity(definition) == value.record.run &&
    @publication.publication_contract_name(definition) == "run_definition" &&
    @publication.publication_contract_name(invocation) == "run_invocation" &&
    @publication.publication_contract_name(retention) ==
    "result_retention_policy" &&
    value.output.prepare_payload_request(
      value.record.attempt,
      value.store.authority,
      value.record.generation,
      value.record.max_bytes,
    )
    is Ok(request) &&
    value.output.staged_payload_digest(request, value.written, max_depth)
    is Ok(digest) else {
    return Err(changed)
  }
  guard prepare_node_publication_payload(
      request,
      digest,
      observed => {
        observed == digest &&
        value.output.staged_payload_digest(request, value.written, max_depth)
        is Ok(current) &&
        current == digest
      },
      () => Err(ForeignOriginal),
      Some((record, bytes, nodes, depth) => {
        value.output
        .issue_sealed_durable_binding(
          definition, invocation, retention, record, bytes, nodes, depth,
        )
        .map_err(issue => Request(issue))
      }),
      accept,
      result_staging=Some(value.record),
    )
    is Ok(prepared) else {
    return Err(changed)
  }
  value
  .promote(prepared)
  .map(_ => {
    // The original writer already accepted the finished canonical stream.
    prepared.replay = Staged
    prepared
  })
}
