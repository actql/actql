///|
// This error preserves the original scope failure separately from a reply
// issued by SQLite. A transaction scope return can retain a raw observation.
priv enum NativeLocalJournalPhysicalIssue {
  PhysicalSqlite(@sqlite.NativeSqliteIssue)
  PhysicalStampUnavailable(@sqlite.NativeSqliteIssue)
  PhysicalScope(
    NativeLocalAdoptionIssue,
    @sqlite.NativeSqliteTransactionObservation?,
  )
  PhysicalEntropy(@crypto.NativeSignatureIssue)
  PhysicalClockUnavailable
}

///|
fn NativeLocalJournalPhysicalIssue::sqlite_issue(
  self : NativeLocalJournalPhysicalIssue,
) -> @sqlite.NativeSqliteIssue {
  match self {
    PhysicalSqlite(issue) | PhysicalStampUnavailable(issue) => issue
    PhysicalEntropy(@crypto.InvalidInput) => @sqlite.InvalidLimit
    PhysicalScope(_, _) | PhysicalEntropy(_) | PhysicalClockUnavailable =>
      @sqlite.Busy
  }
}

///|
fn[T] NativeLocalJournalReadQueries::physical_result(
  self : NativeLocalJournalReadQueries,
  result : Result[T, @sqlite.NativeSqliteIssue],
) -> Result[T, NativeLocalJournalPhysicalIssue] {
  match (result, self.failure) {
    (Err(_), Some(issue)) => Err(PhysicalScope(issue, None))
    (Err(issue), None) => Err(PhysicalSqlite(issue))
    (Ok(value), _) => Ok(value)
  }
}

///|
fn[T] NativeLocalJournalReadQueries::physical_sql(
  self : NativeLocalJournalReadQueries,
  operation : () -> Result[T, @sqlite.NativeSqliteIssue],
) -> Result[T, NativeLocalJournalPhysicalIssue] {
  self.physical_result(self.query(operation).bind(value => value))
}

///|
fn NativeLocalJournalReadQueries::physical_read_stamp(
  self : NativeLocalJournalReadQueries,
) -> Result[
  @host.ClientJournalPhysicalReadStamp,
  NativeLocalJournalPhysicalIssue,
] {
  guard self.stamp_original is Some((host, actual)) else {
    return Err(PhysicalScope(OriginalResourceScopePending, None))
  }
  self.physical_read_stamp_original(host, actual)
}

///|
fn NativeLocalJournalReadQueries::physical_read_stamp_original(
  self : NativeLocalJournalReadQueries,
  host : NativeLocalHostConnection,
  actual : @filesystem.NativeFileGeneration,
) -> Result[
  @host.ClientJournalPhysicalReadStamp,
  NativeLocalJournalPhysicalIssue,
] {
  guard !host.closed &&
    physical_equal(host.database, self.database) &&
    self.failure is None &&
    !self.original.interrupted &&
    self.original.active_phase is Some(@arena.HostRead) else {
    return Err(PhysicalScope(OriginalResourceScopePending, None))
  }
  if actual.device != host.ownership.device ||
    actual.inode != host.ownership.inode {
    return Err(PhysicalScope(CustodyLost, None))
  }
  let retained = if host.journal_stamp is None {
    @execution.preparation_representation_cost({
      record_headers: 4L,
      reference_slots: 9L,
      scalar_words: 6L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).unwrap()
  } else {
    0L
  }
  // Scope, Result and stamp controls share this Read with the original rows.
  // Charge the connection only on its first admitted physical Read.
  let peak = @execution.preparation_representation_cost({
    record_headers: 13L,
    reference_slots: 23L,
    scalar_words: 15L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  let (header, _, _, _, word) = @bootstrap.native_managed_value_layout()
  if header <= 0L ||
    word <= 0L ||
    self.prepare_metadata_construction(retained, peak, header + 2L * word)
    is Err(_) {
    return self.physical_result(Err(@sqlite.CapacityExceeded))
  }
  let (raw, write_attempt) = match
    self.physical_sql(() => self.database.read_data_version()) {
    Err(PhysicalSqlite(issue)) if issue is @sqlite.Physical(_) =>
      return Err(PhysicalStampUnavailable(issue))
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard @host.client_journal_physical_data_version(raw) is Some(version) else {
    return Err(
      PhysicalStampUnavailable(
        @sqlite.Physical("SQLite data version unavailable"),
      ),
    )
  }
  let owner = match host.journal_stamp {
    Some(original) => {
      if original.journal_write_attempt != write_attempt ||
        write_attempt == 9223372036854775807L {
        original.generation.invalidate()
        original.manifest = None
        original.journal_write_attempt = write_attempt
      }
      original
    }
    None => {
      let connection = @host.bind_client_journal_physical_connection({
        device: host.ownership.device,
        inode: host.ownership.inode,
      })
      let original = {
        connection,
        generation: @host.bind_client_journal_fact_generation(connection),
        journal_write_attempt: write_attempt,
        manifest: None,
      }
      host.journal_stamp = Some(original)
      original
    }
  }
  match
    owner.connection.observe_read_stamp(
      { device: actual.device, inode: actual.inode, },
      version,
    ) {
    Some(stamp) => Ok(stamp)
    None => Err(PhysicalScope(CustodyLost, None))
  }
}

///|
fn native_sqlite_journal_step(
  step : @host.ClientJournalPhysicalTransactionStep,
) -> @sqlite.NativeSqliteTransactionStep {
  match step {
    @host.BeginDeferred => @sqlite.BeginDeferred
    @host.BeginImmediate => @sqlite.BeginImmediate
    @host.Commit => @sqlite.Commit
    @host.Rollback => @sqlite.Rollback
  }
}

///|
fn native_journal_physical_reply(
  reply : @sqlite.NativeSqliteTransactionReply,
) -> @host.ClientJournalPhysicalTransactionReply {
  match reply {
    @sqlite.SqlNotIssued => StepNotIssued
    @sqlite.SqlRejected(code) => StepRejected(code.primary, code.extended)
    @sqlite.SqlReplyLost => StepReplyLost
    @sqlite.SqlConfirmed => StepConfirmed
  }
}

///|
fn native_journal_physical_state(
  observation : @sqlite.NativeSqliteTransactionObservation,
) -> Result[
  @host.ClientJournalPhysicalTransactionState,
  NativeLocalJournalPhysicalIssue,
]? {
  observation.state.map(state => {
    state
    .map(value => {
      match value {
        @sqlite.ActiveSqliteTransaction => @host.ActiveTransaction
        @sqlite.NoActiveSqliteTransaction => @host.NoActiveTransaction
      }
    })
    .map_err(issue => PhysicalSqlite(issue))
  })
}

///|
fn NativeLocalJournalReadQueries::observe_original_sqlite_step(
  self : NativeLocalJournalReadQueries,
  step : @sqlite.NativeSqliteTransactionStep,
  read_cleanup~ : Bool = false,
) -> Result[
  @sqlite.NativeSqliteTransactionObservation,
  NativeLocalJournalPhysicalIssue,
] {
  let mut physical = None
  match
    self.query(
      () => {
        let observed = self.database.observe_transaction_step(step)
        physical = Some(observed)
        observed
      },
      rollback=read_cleanup && step is @sqlite.Rollback,
    ) {
    Ok(observed) => Ok(observed)
    Err(_) =>
      Err(
        PhysicalScope(
          self.failure.unwrap_or(OriginalResourceScopePending),
          physical,
        ),
      )
  }
}

///|
fn native_journal_physical_step_observation(
  observed : Result[
    @sqlite.NativeSqliteTransactionObservation,
    NativeLocalJournalPhysicalIssue,
  ],
) -> @host.ClientJournalPhysicalTransactionObservation[
  NativeLocalJournalPhysicalIssue,
] {
  match observed {
    Ok(value) =>
      {
        result: value.result.map_err(failure => {
          reply: native_journal_physical_reply(failure.reply),
          cause: PhysicalSqlite(failure.issue),
        }),
        state: native_journal_physical_state(value),
      }
    Err(cause) => {
      let (reply, state) = match cause {
        PhysicalScope(_, Some(value)) => {
          let reply = match value.result {
            Ok(_) => @host.StepConfirmed
            Err(failure) => native_journal_physical_reply(failure.reply)
          }
          (reply, native_journal_physical_state(value))
        }
        _ => (@host.StepNotIssued, None)
      }
      { result: Err({ reply, cause, }), state, }
    }
  }
}

///|
fn NativeLocalJournalReadQueries::physical_live_read(
  self : NativeLocalJournalReadQueries,
) -> Result[Unit, NativeLocalJournalPhysicalIssue] {
  guard self.failure is None &&
    !self.original.interrupted &&
    self.original.active_phase is Some(@arena.HostRead) else {
    return Err(
      PhysicalScope(self.failure.unwrap_or(OriginalResourceScopePending), None),
    )
  }
  self.original.host
  .require_local_host_consuming_read_current(
    self.original.pair,
    self.original.read,
  )
  .map_err(issue => PhysicalScope(OriginalResources(issue), None))
}

///|
extern "C" fn native_journal_monotonic_milliseconds() -> Int64 = "actql_native_client_journal_monotonic_milliseconds"

///|
fn native_journal_physical_clock(
  source : @host.ClientJournalPhysicalClock,
) -> Result[Int64, NativeLocalJournalPhysicalIssue] {
  let value = match source {
    @host.UnixMilliseconds => @env.now().reinterpret_as_int64()
    @host.MonotonicMilliseconds => native_journal_monotonic_milliseconds()
  }
  if value < 0L {
    Err(PhysicalClockUnavailable)
  } else {
    Ok(value)
  }
}

///|
fn native_journal_physical_random(
  crypto : @crypto.Library,
  count : Int32,
) -> Result[Bytes, NativeLocalJournalPhysicalIssue] {
  crypto.random_bytes(count).map_err(issue => PhysicalEntropy(issue))
}

///|
fn native_batch_guards(
  exact : FixedArray[@host.ClientJournalPhysicalExactRow],
) -> Array[@sqlite.NativeJournalBatchGuard] {
  Array::makei(exact.length(), index => {
    let item = exact[index]
    {
      namespace_name: item.namespace_name,
      key: item.row.key,
      revision: item.row.revision,
      body: item.row.body,
    }
  })
}

///|
fn NativeLocalJournalReadQueries::physical_body_batch(
  self : NativeLocalJournalReadQueries,
  batch : @host.ClientJournalPhysicalBodyBatch,
) -> Result[
  @host.ClientJournalPhysicalBodyBatchResult[NativeLocalJournalPhysicalIssue],
  NativeLocalJournalPhysicalIssue,
] {
  let (base_bytes, slot_bytes) = @host.client_journal_physical_body_response_layout()
  let targets : Array[@sqlite.NativeJournalBatchTarget] = Array::makei(
    batch.targets.length(),
    index => {
      let item = batch.targets[index]
      {
        namespace_name: item.key.namespace_name,
        key: item.key.key,
        max_body_bytes: item.max_body_bytes,
      }
    },
  )
  self
  .physical_sql(() => {
    self.database.read_original_journal_batch(
      targets,
      native_batch_guards(batch.exact),
      batch.max_response_bytes,
      base_bytes,
      slot_bytes,
    )
  })
  .map(value => {
    match value {
      @sqlite.NativeJournalBatchResponseTooSmall(required) =>
        @host.ResponseTooSmall(required)
      @sqlite.NativeJournalBatchExactRowsChanged => @host.ExactRowsChanged
      @sqlite.NativeJournalBatchRows(rows) =>
        @host.BodyRows(
          FixedArray::makei(rows.length(), index => {
            rows[index]
            .map(value => {
              value.map(original => {
                let selected : @host.ClientJournalPhysicalRow = {
                  key: targets[index].key,
                  revision: original.revision,
                  body: original.body,
                }
                selected
              })
            })
            .map_err(issue => PhysicalSqlite(issue))
          }),
        )
    }
  })
}

///|
fn NativeLocalJournalReadQueries::physical_match_exact_rows(
  self : NativeLocalJournalReadQueries,
  guards : FixedArray[@host.ClientJournalPhysicalExactRow],
) -> Result[Bool, NativeLocalJournalPhysicalIssue] {
  let (base_bytes, slot_bytes) = @host.client_journal_physical_body_response_layout()
  self
  .physical_sql(() => {
    self.database.read_original_journal_batch(
      [],
      native_batch_guards(guards),
      base_bytes,
      base_bytes,
      slot_bytes,
    )
  })
  .bind(value => {
    match value {
      @sqlite.NativeJournalBatchExactRowsChanged => Ok(false)
      @sqlite.NativeJournalBatchRows(rows) if rows.is_empty() => Ok(true)
      _ =>
        Err(
          PhysicalSqlite(
            @sqlite.Physical("invalid original journal guard response"),
          ),
        )
    }
  })
}

///|
// Keep one module table. Each entry borrows the already selected query route
// and its exact connection. This table performs no invalidation, admission or
// transaction decision. The caller funds bounded copies and applies outcomes.
let native_local_journal_physical_port : @host.ClientJournalPhysicalPort[
  NativeLocalJournalReadQueries,
  @host.ClientJournalPhysicalReadStamp,
  NativeLocalJournalPhysicalIssue,
] = {
  observe_read_stamp: NativeLocalJournalReadQueries::physical_read_stamp,
  read_row: (store, target) => {
    store.physical_result(store.physical_read_row(target))
  },
  observe_header: (store, target) => {
    store.physical_result(store.physical_header(target))
  },
  read_exact_body: (store, target, header) => {
    store.physical_result(store.physical_exact_body(target, header))
  },
  read_body_batch: Some(NativeLocalJournalReadQueries::physical_body_batch),
  match_exact_rows: Some(
    NativeLocalJournalReadQueries::physical_match_exact_rows,
  ),
  insert: (store, key, body) => {
    store.physical_sql(() => {
      if key.namespace_name is ("client_submitted_intents" | "client_runs") {
        store.database.insert_with_body_extent(
          key.namespace_name,
          key.key,
          body,
          body.length().to_int64(),
        )
      } else {
        store.database.insert(key.namespace_name, key.key, body)
      }
    })
  },
  compare_exchange: (store, key, revision, body) => {
    store.physical_sql(() => {
      if key.namespace_name is ("client_submitted_intents" | "client_runs") {
        store.database.compare_exchange_with_body_extent(
          key.namespace_name,
          key.key,
          revision,
          body,
          body.length().to_int64(),
        )
      } else {
        store.database.compare_exchange(
          key.namespace_name,
          key.key,
          revision,
          body,
        )
      }
    })
  },
  remove_exact: (store, key, revision, body) => {
    store.physical_sql(() => {
      store.database.remove_exact(key.namespace_name, key.key, revision, body)
    })
  },
  capacity_usage: (store, table) => {
    store.physical_sql(() => {
      store.database
      .capacity_usage(table)
      .map(value => {
        reserved_bytes: value.reserved_bytes,
        reserved_objects: value.reserved_objects,
      })
    })
  },
  read_capacity: (store, key) => {
    store.physical_sql(() => {
      store.database
      .read_capacity(key.namespace_name, key.key)
      .map(value => {
        reserved_bytes: value.reserved_bytes,
        reserved_objects: value.reserved_objects,
      })
    })
  },
  reserve_capacity: (store, key, amount, maximum) => {
    store.physical_sql(() => {
      store.database.reserve_capacity_in_transaction(
        key.namespace_name,
        key.key,
        amount.reserved_bytes,
        amount.reserved_objects,
        maximum.reserved_bytes,
        maximum.reserved_objects,
      )
    })
  },
  release_exact_capacity: (store, key, amount) => {
    store.physical_sql(() => {
      store.database.release_capacity_in_transaction(
        key.namespace_name,
        key.key,
        amount.reserved_bytes,
        amount.reserved_objects,
      )
    })
  },
  grow_capacity: (store, scope, key, previous, amount, maximum) => {
    store.physical_sql(() => {
      let old : @sqlite.NativeCapacityUsage = {
        reserved_bytes: previous.reserved_bytes,
        reserved_objects: previous.reserved_objects,
      }
      match scope {
        @host.PerKey =>
          store.database.grow_key_capacity_in_transaction(
            key.namespace_name,
            key.key,
            old,
            amount.reserved_bytes,
            amount.reserved_objects,
            maximum.reserved_bytes,
            maximum.reserved_objects,
          )
        @host.SharedNamespace =>
          grow_journal_capacity_in_transaction(
            store.database,
            key.namespace_name,
            key.key,
            old,
            amount.reserved_bytes,
            amount.reserved_objects,
            maximum.reserved_bytes,
            maximum.reserved_objects,
          )
      }
    })
  },
  transaction_step: (store, step) => {
    native_journal_physical_step_observation(
      store.observe_original_sqlite_step(native_sqlite_journal_step(step)),
    )
  },
  transaction_fenced: store => {
    store.physical_result(
      store.query(() => store.database.transaction_fenced()),
    )
  },
  fence_transactions: store => store.database.fence_transactions(),
  find_run_definition_key: (store, definition) => {
    store.physical_sql(() => {
      store.database.client_run_definition_key(definition)
    })
  },
  observe_evidence_usage: (store, wire, maximum) => {
    store.physical_sql(() => {
      store.database
      .client_read_evidence_usage(wire, maximum.rows, maximum.body_bytes)
      .map(value => {
        let (rows, body_bytes) = value
        { rows, body_bytes, }
      })
    })
  },
  read_schema: (store, schema) => {
    store.physical_sql(() => {
      match schema {
        @host.SubmittedNameSchema => {
          let state = submission_name_schema_ffi(store.database)
          if state < 0 {
            Err(@sqlite.Collision)
          } else {
            Ok(state)
          }
        }
        @host.RunDefinitionSchema =>
          store.database.client_run_definition_schema()
        @host.ReadEvidenceSchema => store.database.client_read_evidence_schema()
      }
    })
  },
  install_schema: (store, schema, maximum) => {
    store.physical_sql(() => {
      match schema {
        @host.SubmittedNameSchema =>
          if submission_name_install_ffi(store.database) {
            Ok(())
          } else {
            Err(@sqlite.Collision)
          }
        @host.RunDefinitionSchema =>
          store.database.install_client_run_definition_schema(maximum)
        @host.ReadEvidenceSchema =>
          store.database.install_client_read_evidence_schema(maximum)
      }
    })
  },
  clock: (store, clock) => {
    store.physical_live_read().bind(_ => native_journal_physical_clock(clock))
  },
  random_bytes: (store, count) => {
    store
    .physical_live_read()
    .bind(_ => {
      match store.crypto {
        Some(crypto) => native_journal_physical_random(crypto, count)
        None => Err(PhysicalEntropy(@crypto.InvalidInput))
      }
    })
  },
}

///|
fn native_journal_sqlite_capacity(
  value : @host.ClientJournalPhysicalCapacity,
) -> @sqlite.NativeCapacityUsage {
  {
    reserved_bytes: value.reserved_bytes,
    reserved_objects: value.reserved_objects,
  }
}
