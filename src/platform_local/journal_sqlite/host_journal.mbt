///|
fn pinned_sqlite_issue(
  issue : LocalJournalSqliteIssue,
) -> @host_sqlite.NativeSqliteIssue {
  match issue {
    ConnectionUnavailable => DatabaseClosed
    ProfileUnavailable => Physical("Local Journal SQLite profile unavailable")
    OriginalChanged | MutationRefused(@batch.MutationCollision) => Collision
    BodyTooLarge | MutationRefused(@batch.MutationBodyTooLarge) => BodyTooLarge
    CapacityExceeded => CapacityExceeded
    StatementRejected(code, _) if @batch.sqlite_contention(code) => Busy
    StatementRejected(_, detail) => Physical(@utf8.decode_lossy(detail[:]))
    MutationRefused(@batch.MutationBusy) => Busy
    MutationRefused(_) => Physical("Local Journal mutation refused")
    RowUnavailable => Physical("invalid stored journal row")
    WriteUnavailable => Physical("Local Journal Write unavailable")
  }
}

///|
/// The Local CLI and Node assembly explicitly install the file implementation.
/// A memory backend requires a different installation and an explicit choice.
pub fn registration() -> @journal.Registration {
  { name: "sqlite", connect: open_selected_connection, }
}

///|
let local_backend : Result[@journal.Backend, @host_sqlite.NativeSqliteIssue] = @journal.Registry::new([
      registration(),
    ],
  )
  .bind(registry => registry.select({ control: "sqlite", run: "sqlite", }))
  .map_err(_ => Physical("Local Journal backend unavailable"))

///|
/// The file owner has already selected or exclusively created this file.
pub fn open_host_journal(
  path : String,
  fresh : Bool,
  max_body_bytes : Int64,
) -> Result[@host_sqlite.Database, @host_sqlite.NativeSqliteIssue] {
  local_backend.bind(backend => backend.open(path, fresh, max_body_bytes))
}

///|
pub fn open_configured_https_host_journal(
  path : String,
  fresh : Bool,
  max_body_bytes : Int64,
) -> Result[@host_sqlite.Database, @host_sqlite.NativeSqliteIssue] {
  local_backend.bind(backend => {
    backend.open(
      path,
      fresh,
      max_body_bytes,
      max_database_bytes=@host.CONFIGURED_HTTPS_JOURNAL_STORAGE_BYTES,
    )
  })
}

///|
pub fn reopen_host_journal_for_adoption(
  path : String,
  max_body_bytes : Int64,
) -> Result[(@host_sqlite.Database, Bool), @host_sqlite.NativeSqliteIssue] {
  local_backend.bind(backend => {
    backend.reopen_for_adoption(path, max_body_bytes)
  })
}

///|
fn open_selected_connection(
  path : String,
  mode : @journal.OpenMode,
  max_database_bytes : Int64?,
) -> Result[
  (@host_sqlite.NativeLocalJournalConnection, Bool),
  @host_sqlite.NativeSqliteIssue,
] {
  LocalJournalSqlite::open_selected(
    path,
    mode is Fresh,
    @batch.NATIVE_BUSY_TIMEOUT_MS,
    max_database_bytes?,
    retry_initial=mode is RetryInitial,
  )
  .map_err(pinned_sqlite_issue)
  .map(value => {
    let (database, initialize) = value
    let connection : @host_sqlite.NativeLocalJournalConnection = {
      durability: Durable,
      close: () => database.close_checked().map_err(pinned_sqlite_issue),
      catalog_initialize: () => {
        database.initialize_combined_catalog().map_err(pinned_sqlite_issue)
      },
      catalog_read: () => {
        database.observe_combined_catalog().map_err(pinned_sqlite_issue)
      },
      data_version: () => {
        database.observe_data_version().map_err(pinned_sqlite_issue)
      },
      match_exact_rows: rows => {
        database.match_exact_rows(rows).map_err(pinned_sqlite_issue)
      },
      transaction_active: () => {
        database.transaction_active().map_err(pinned_sqlite_issue)
      },
      write_active: () => database.write_active().map_err(pinned_sqlite_issue),
      transaction_step: step => {
        let observed = database.transaction_step(step)
        {
          result: observed.result.map_err(failure => {
            reply: failure.reply,
            cause: pinned_sqlite_issue(failure.cause),
          }),
          state: observed.state.map(state => state.map_err(pinned_sqlite_issue)),
        }
      },
      observe_header: target => {
        database.observe_header(target).map_err(pinned_sqlite_issue)
      },
      read_row: (target, limit, use_recovery_index) => {
        database
        .read_row(target, limit, use_recovery_index~)
        .map_err(pinned_sqlite_issue)
      },
      read_exact_body: (target, original) => {
        database.read_exact_body(target, original).map_err(pinned_sqlite_issue)
      },
      mutate_record: (mutation, target, body, limit) => {
        database
        .mutate_record(mutation, target, body, limit, single_statement=true)
        .map_err(pinned_sqlite_issue)
      },
      replace_exact_record: (replacement, limit) => {
        database
        .replace_exact_record(replacement, limit)
        .map_err(pinned_sqlite_issue)
      },
      read_capacity: key => {
        database.read_capacity(key).map_err(pinned_sqlite_issue)
      },
      has_reservation_in_range: (namespace_name, lower, upper) => {
        database
        .has_reservation_in_range(namespace_name, lower, upper)
        .map_err(pinned_sqlite_issue)
      },
      capacity_usage: scope => {
        database.capacity_usage(scope).map_err(pinned_sqlite_issue)
      },
      reserve_capacity: (key, amount, maximum) => {
        database
        .reserve_capacity(
          key,
          amount,
          maximum,
          @batch.LOCAL_SQLITE_ORDINARY_RESERVATION_LIMIT.to_int64(),
        )
        .map_err(pinned_sqlite_issue)
      },
      release_capacity: (key, amount) => {
        database
        .release_exact_capacity(key, amount)
        .map_err(pinned_sqlite_issue)
      },
      grow_capacity: (scope, key, previous, amount, maximum) => {
        database
        .grow_capacity(
          scope,
          key,
          previous,
          amount,
          maximum,
          @batch.LOCAL_SQLITE_ORDINARY_RESERVATION_LIMIT.to_int64(),
        )
        .map_err(pinned_sqlite_issue)
      },
      read_body_batch: batch => {
        database
        .read_body_batch(batch)
        .map_err(pinned_sqlite_issue)
        .map(observed => {
          match observed {
            @host.BodyRows(rows) =>
              @host.BodyRows(rows.map(row => row.map_err(pinned_sqlite_issue)))
            @host.ResponseTooSmall(required) => @host.ResponseTooSmall(required)
            @host.ExactRowsChanged => @host.ExactRowsChanged
            @host.BodyWindowUnfunded => @host.BodyWindowUnfunded
          }
        })
      },
      sample_append_position: (run, cid) => {
        database.sample_append_position(run, cid).map_err(pinned_sqlite_issue)
      },
      sample_port_keys: (run, cid) => {
        database.sample_port_keys(run, cid).map_err(pinned_sqlite_issue)
      },
      find_run_definition_key: key => {
        database.find_run_definition_key(key).map_err(pinned_sqlite_issue)
      },
      observe_evidence_usage: (publication, key, maximum) => {
        let observed = if publication {
          database.observe_publication_evidence_usage(key, maximum)
        } else {
          database.observe_evidence_usage(key, maximum)
        }
        observed.map_err(pinned_sqlite_issue)
      },
      observe_schema: kind => {
        database.observe_schema(kind).map_err(pinned_sqlite_issue)
      },
      submitted_name_census: () => {
        database.submitted_name_census().map_err(pinned_sqlite_issue)
      },
      lookup_claim_ordinal: key => {
        database.lookup_claim_ordinal(key).map_err(pinned_sqlite_issue)
      },
      claim_ordinal: (key, maximum) => {
        database.claim_ordinal(key, maximum).map_err(pinned_sqlite_issue)
      },
      database_usage: () => {
        database
        .database_usage()
        .map_err(pinned_sqlite_issue)
        .map(amount => {
          record_count: amount.0,
          body_bytes: amount.1,
          reservation_count: amount.2,
        })
      },
      observation: {
        format_current: () => database.observation_format_current(),
        request_wire: key => {
          database
          .read_observation_original(@batch.READ_OBSERVATION_RUN_REQUEST, key)
          .map_err(pinned_sqlite_issue)
        },
        definition_wire: key => {
          database
          .read_observation_original(
            @batch.READ_OBSERVATION_RUN_DEFINITION,
            key,
          )
          .map_err(pinned_sqlite_issue)
        },
        read: key => {
          database.read_observation_budget(key).map_err(pinned_sqlite_issue)
        },
        insert: (key, budget, maximum) => {
          database
          .insert_observation_budget(key, budget, maximum)
          .map_err(pinned_sqlite_issue)
        },
        charge: (key, bytes, fact) => {
          database
          .charge_observation_budget(key, bytes, fact)
          .map_err(pinned_sqlite_issue)
        },
      },
    }
    (connection, initialize)
  })
}
