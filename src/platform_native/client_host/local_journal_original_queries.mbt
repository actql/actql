///|
// Private routing state, not another physical Owner. The same original pair
// and DB remain with the capture/failure. Remember the first scope failure so
// a conservative internal SQL refusal cannot replace its actual cause.
priv struct NativeLocalJournalReadQueries {
  original : NativeLocalJournalOriginalResources
  database : @sqlite.Database
  crypto : @crypto.Library?
  stamp_original : (NativeLocalHostConnection, @filesystem.NativeFileGeneration)?
  mut failure : NativeLocalAdoptionIssue?
  invalidate_snapshot : (String?) -> Unit
}

///|
fn[T] NativeLocalJournalOriginalResources::query_while_read(
  self : NativeLocalJournalOriginalResources,
  query : () -> T,
) -> Result[T, NativeLocalAdoptionIssue] {
  if self.interrupted || !(self.active_phase is Some(@arena.HostRead)) {
    return Err(OriginalResourceScopePending)
  }
  // Leave only the actual original Read scope; its material aliases and loan
  // remain retained. A missing leave ACK cannot authorize another entry.
  match self.host.leave_local_host_phase(self.pair) {
    Err(issue) => {
      self.interrupted = true
      return Err(OriginalResourceLeave(None, issue))
    }
    Ok(_) => self.active_phase = None
  }
  let value = match self.stage(@arena.HostSqlite, fn() { Ok(query()) }) {
    Ok(value) => value
    Err(issue) => {
      self.interrupted = true
      return Err(issue)
    }
  }
  match
    self.host.require_local_host_consuming_read_current(self.pair, self.read) {
    Err(issue) => {
      self.interrupted = true
      return Err(OriginalResources(issue))
    }
    Ok(_) => ()
  }
  match self.host.enter_local_host_phase(self.pair, @arena.HostRead) {
    Err(issue) => {
      self.interrupted = true
      Err(OriginalResources(issue))
    }
    Ok(_) => {
      self.active_phase = Some(@arena.HostRead)
      Ok(value)
    }
  }
}

///|
#borrow(database, receiver)
extern "C" fn journal_database_matches_store_receiver_ffi(
  database : @sqlite.Database,
  receiver : NativeLocalStoreOperationReceiver,
) -> Bool = "actql_native_sqlite_database_matches_store_receiver"

///|
fn[T] NativeLocalJournalReadQueries::query(
  self : NativeLocalJournalReadQueries,
  query : () -> T,
) -> Result[T, @sqlite.NativeSqliteIssue] {
  if self.failure is Some(_) {
    return Err(@sqlite.Busy)
  }
  if self.original.store_operation is Some(receiver) &&
    receiver.phase == StoreRouteRead &&
    journal_database_matches_store_receiver_ffi(self.database, receiver) {
    // The SAME bound Database brackets every SQL call below. Applying the
    // unbound manual exchange as well would enter the original pair twice.
    return Ok(query())
  }
  match self.original.query_while_read(query) {
    Ok(value) => Ok(value)
    Err(issue) => {
      self.failure = Some(issue)
      // The private audit immediately returns its recorded original scope
      // issue. This internal refusal never becomes a public replacement cause.
      Err(@sqlite.Busy)
    }
  }
}

///|
// This physical selection observes extent metadata in the original SQL
// scope. It does not borrow body backing or admit any Journal state.
fn NativeLocalJournalReadQueries::physical_header(
  self : NativeLocalJournalReadQueries,
  target : @host.ClientJournalPhysicalReadTarget,
) -> Result[@host.ClientJournalPhysicalHeader?, @sqlite.NativeSqliteIssue] {
  let observed = match target {
    @host.ReadKey(target) =>
      self
      .query(() => {
        self.database.observe_body_extent(target.namespace_name, target.key)
      })
      .bind(result => result)
      .map(header => (target.key, header))
    @host.ReadAfter(target) =>
      self
      .query(() => {
        self.database.observe_scan_body_extent(
          target.namespace_name,
          target.key,
        )
      })
      .bind(result => result)
  }
  match observed {
    Ok((key, header)) =>
      Ok(
        Some({ key, revision: header.revision, body_bytes: header.body_bytes, }),
      )
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(issue)
  }
}

///|
// The caller pays the exact body geometry before this read. Native still
// checks the first ordered key, revision, BLOB type and extent before copying.
fn NativeLocalJournalReadQueries::physical_exact_body(
  self : NativeLocalJournalReadQueries,
  target : @host.ClientJournalPhysicalReadTarget,
  header : @host.ClientJournalPhysicalHeader,
) -> Result[@host.ClientJournalPhysicalRow, @sqlite.NativeSqliteIssue] {
  let extent : @sqlite.NativeJournalHeader = {
    revision: header.revision,
    body_bytes: header.body_bytes,
  }
  match target {
    @host.ReadKey(target) => {
      if target.key != header.key {
        return Err(@sqlite.Collision)
      }
      self
      .query(() => {
        self.database.read_exact_body_extent(
          target.namespace_name,
          target.key,
          extent,
        )
      })
      .bind(result => result)
      .map(value => {
        key: target.key,
        revision: value.revision,
        body: value.body,
      })
    }
    @host.ReadAfter(target) =>
      self
      .query(() => {
        self.database.scan_exact_body_extent(
          target.namespace_name,
          target.key,
          header.key,
          extent,
        )
      })
      .bind(result => result)
      .map(value => {
        key: value.key,
        revision: value.revision,
        body: value.body,
      })
  }
}

///|
fn NativeLocalJournalReadQueries::physical_read_row(
  self : NativeLocalJournalReadQueries,
  target : @host.ClientJournalPhysicalReadTarget,
) -> Result[@host.ClientJournalPhysicalRow?, @sqlite.NativeSqliteIssue] {
  let observed : Result[
    @host.ClientJournalPhysicalRow,
    @sqlite.NativeSqliteIssue,
  ] = match target {
    @host.ReadKey(target) =>
      self
      .query(() => self.database.read(target.namespace_name, target.key))
      .bind(result => result)
      .map(value => {
        key: target.key,
        revision: value.revision,
        body: value.body,
      })
    @host.ReadAfter(target) =>
      self
      .query(() => self.database.scan_after(target.namespace_name, target.key))
      .bind(result => result)
      .map(value => {
        key: value.key,
        revision: value.revision,
        body: value.body,
      })
  }
  match observed {
    Ok(row) => Ok(Some(row))
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(issue)
  }
}

///|
fn require_physical_journal_header(
  selected : Result[
    @host.ClientJournalPhysicalHeader?,
    @sqlite.NativeSqliteIssue,
  ],
) -> Result[@host.ClientJournalPhysicalHeader, @sqlite.NativeSqliteIssue] {
  match selected {
    Ok(Some(header)) => Ok(header)
    Ok(None) => Err(@sqlite.NotFound)
    Err(issue) => Err(issue)
  }
}

///|
fn require_physical_journal_row(
  selected : Result[@host.ClientJournalPhysicalRow?, @sqlite.NativeSqliteIssue],
) -> Result[@host.ClientJournalPhysicalRow, @sqlite.NativeSqliteIssue] {
  match selected {
    Ok(Some(row)) => Ok(row)
    Ok(None) => Err(@sqlite.NotFound)
    Err(issue) => Err(issue)
  }
}

///|
fn NativeLocalJournalReadQueries::fund_retained_row(
  self : NativeLocalJournalReadQueries,
  target : @host.ClientJournalPhysicalReadTarget,
  header : @host.ClientJournalPhysicalHeader,
  _bound : Unit,
) -> Result[Unit, NativeLocalJournalPhysicalIssue] {
  let namespace_name = match target {
    @host.ReadKey(key) | @host.ReadAfter(key) => key.namespace_name
  }
  // These two retained body kinds have their own existing physical extent.
  if namespace_name == "client_task_run_materials" &&
    header.body_bytes > 131072L {
    return Err(PhysicalSqlite(@sqlite.BodyTooLarge))
  }
  if namespace_name == effect_ledger_entry_table &&
    (
      header.body_bytes <= 0L ||
      header.body_bytes >
      native_client_effect_ledger_limits().max_wire_bytes.to_int64()
    ) {
    return Err(PhysicalSqlite(@sqlite.BodyTooLarge))
  }
  self
  .prepare_submitted_copy(header.body_bytes)
  .map_err(_ => PhysicalSqlite(@sqlite.Busy))
}

///|
fn NativeLocalJournalReadQueries::fund_bounded_row(
  self : NativeLocalJournalReadQueries,
  _target : @host.ClientJournalPhysicalReadTarget,
  header : @host.ClientJournalPhysicalHeader,
  maximum : Int64,
) -> Result[Unit, NativeLocalJournalPhysicalIssue] {
  if header.body_bytes <= 0L || header.body_bytes > maximum {
    return Err(PhysicalSqlite(@sqlite.BodyTooLarge))
  }
  let (block_header, _, _, _, _) = @bootstrap.native_managed_value_layout()
  let bytes = block_header + header.body_bytes + 1L
  if block_header <= 0L ||
    self.prepare_metadata_construction(bytes, 2L * bytes, bytes) is Err(_) {
    return Err(PhysicalSqlite(@sqlite.Busy))
  }
  Ok(())
}

///|
fn[Bound] NativeLocalJournalReadQueries::funded_row(
  self : NativeLocalJournalReadQueries,
  target : @host.ClientJournalPhysicalReadTarget,
  bound : Bound,
  fund : (
    NativeLocalJournalReadQueries,
    @host.ClientJournalPhysicalReadTarget,
    @host.ClientJournalPhysicalHeader,
    Bound,
  ) -> Result[Unit, NativeLocalJournalPhysicalIssue],
) -> Result[@host.ClientJournalPhysicalRow, @sqlite.NativeSqliteIssue] {
  require_physical_journal_row(
    @host.read_client_journal_funded_row(
      native_local_journal_physical_port, self, target, bound, fund,
    ).map_err(issue => issue.sqlite_issue()),
  )
}

///|
fn NativeLocalJournalReadQueries::access(
  self : NativeLocalJournalReadQueries,
) -> NativeClientJournalReadAccess {
  {
    database: self.database,
    before_submitted_decode: Some(stage => self.prepare_submitted_decode(stage)),
    before_run_decode: Some(stage => self.prepare_run_decode(stage)),
    before_metadata_construction: Some((r, e, raw) => {
      self.prepare_metadata_construction(r, e, raw)
    }),
    read_evidence_schema: () => {
      (native_local_journal_physical_port.read_schema)(
        self,
        @host.ReadEvidenceSchema,
      ).map_err(issue => issue.sqlite_issue())
    },
    run_definition_schema: () => {
      (native_local_journal_physical_port.read_schema)(
        self,
        @host.RunDefinitionSchema,
      ).map_err(issue => issue.sqlite_issue())
    },
    run_definition_key: definition_cid => {
      (native_local_journal_physical_port.find_run_definition_key)(
        self, definition_cid,
      ).map_err(issue => issue.sqlite_issue())
    },
    fenced: () => {
      (native_local_journal_physical_port.transaction_fenced)(self).unwrap_or(
        true,
      )
    },
    fence: () => {
      (self.invalidate_snapshot)(None)
      // This only marks the original connection unusable. It executes no SQL
      // and does not need to reenter a Read whose return may have failed.
      (native_local_journal_physical_port.fence_transactions)(self)
    },
    read: (table_name, key) => {
      let target = @host.ReadKey({ namespace_name: table_name, key, })
      if table_name == "client_submitted_intents" ||
        table_name == "client_runs" ||
        table_name == "client_task_run_materials" ||
        table_name == effect_ledger_entry_table {
        return self
          .funded_row(
            target,
            (),
            NativeLocalJournalReadQueries::fund_retained_row,
          )
          .map(row => { revision: row.revision, body: row.body, })
      }
      require_physical_journal_row(
        (native_local_journal_physical_port.read_row)(self, target).map_err(issue => {
          issue.sqlite_issue()
        }),
      ).map(row => { revision: row.revision, body: row.body, })
    },
    read_bounded: (table_name, key, maximum) => {
      let target = @host.ReadKey({ namespace_name: table_name, key, })
      self
      .funded_row(
        target,
        maximum,
        NativeLocalJournalReadQueries::fund_bounded_row,
      )
      .map(row => { revision: row.revision, body: row.body, })
    },
    observe_scan_body_extent: (table_name, cursor) => {
      let target = @host.ReadAfter({ namespace_name: table_name, key: cursor, })
      require_physical_journal_header(
        (native_local_journal_physical_port.observe_header)(self, target).map_err(issue => {
            issue.sqlite_issue()
          },
        ),
      ).map(header => {
        (
          header.key,
          { revision: header.revision, body_bytes: header.body_bytes, },
        )
      })
    },
    scan: (table_name, cursor) => {
      let target = @host.ReadAfter({ namespace_name: table_name, key: cursor, })
      if table_name == "client_submitted_intents" || table_name == "client_runs" {
        return self
          .funded_row(
            target,
            (),
            NativeLocalJournalReadQueries::fund_retained_row,
          )
          .map(row => { key: row.key, revision: row.revision, body: row.body, })
      }
      require_physical_journal_row(
        (native_local_journal_physical_port.read_row)(self, target).map_err(issue => {
          issue.sqlite_issue()
        }),
      ).map(row => { key: row.key, revision: row.revision, body: row.body, })
    },
    schema: () => {
      (native_local_journal_physical_port.read_schema)(
        self,
        @host.SubmittedNameSchema,
      ).unwrap_or(-1)
    },
    _observed_census: () => {
      self.query(() => submission_name_census_ffi(self.database)).unwrap_or(-1L)
    },
    transaction: operation => {
      let step = operation.sqlite_step()
      match self.observe_original_sqlite_step(step) {
        Ok(observation) => operation.check_observation(observation)
        Err(PhysicalScope(issue, physical)) =>
          Err(ScopeStep(step, issue, physical))
        Err(_) => Err(ScopeStep(step, OriginalResourceScopePending, None))
      }
    },
  }
}

///|
fn[T] NativeLocalJournalOriginalResources::audit_read_stage(
  self : NativeLocalJournalOriginalResources,
  database : @sqlite.Database,
  crypto : @crypto.Library,
  audit : (NativeClientJournalReadAccess) -> Result[T, NativeLocalAdoptionIssue],
  stamp_original? : (
    NativeLocalHostConnection,
    @filesystem.NativeFileGeneration,
  )? = None,
) -> Result[T, NativeLocalAdoptionIssue] {
  self.stage(@arena.HostRead, fn() {
    let queries : NativeLocalJournalReadQueries = {
      original: self,
      database,
      crypto: Some(crypto),
      stamp_original,
      failure: None,
      invalidate_snapshot: _ => (),
    }
    let result = audit(queries.access())
    match (queries.failure, result) {
      (_, Err(Journal(JournalStepFailed(_, _) | Epoch(JournalStepFailed(_, _))))
      ) => result
      (Some(original), _) => Err(original)
      (None, value) => value
    }
  })
}

///|
// Only the original trusted initializer receives this private routing view.
// Each physical SQL call leaves and reenters the same retained Read, just like
// the startup audit. A failed exchange remains with the original capture.
fn NativeLocalJournalReadQueries::bootstrap_access(
  self : NativeLocalJournalReadQueries,
) -> NativeClientJournalBootstrapAccess {
  {
    reads: self.access(),
    install_read_evidence_schema: max_rows => {
      (self.invalidate_snapshot)(Some("client_local_read_evidence"))
      (native_local_journal_physical_port.install_schema)(
        self,
        @host.ReadEvidenceSchema,
        max_rows,
      ).map_err(issue => issue.sqlite_issue())
    },
    install_run_definition_schema: max_rows => {
      (native_local_journal_physical_port.install_schema)(
        self,
        @host.RunDefinitionSchema,
        max_rows,
      ).map_err(issue => issue.sqlite_issue())
    },
    insert: (table_name, key, body) => {
      (self.invalidate_snapshot)(Some(table_name))
      match self.query(() => self.database.insert(table_name, key, body)) {
        Ok(value) => value.map(_ => ())
        Err(issue) => Err(issue)
      }
    },
    capacity: table_name => {
      (native_local_journal_physical_port.capacity_usage)(self, table_name)
      .map(native_journal_sqlite_capacity)
      .map_err(issue => issue.sqlite_issue())
    },
    install_names: () => {
      (native_local_journal_physical_port.install_schema)(
        self,
        @host.SubmittedNameSchema,
        0L,
      )
      is Ok(_)
    },
  }
}

///|
// The first marker is admitted by the original Session before this private
// route is selected. Keep the original transaction/rollback and Unknown fence;
// a failed phase exchange never replays initialization or confirms a COMMIT.
fn[T] NativeLocalJournalOriginalResources::bootstrap_read_stage(
  self : NativeLocalJournalOriginalResources,
  database : @sqlite.Database,
  crypto : @crypto.Library,
  initialize : (NativeClientJournalBootstrapAccess) -> Result[
    T,
    NativeLocalAdoptionIssue,
  ],
) -> Result[T, NativeLocalAdoptionIssue] {
  self.stage(@arena.HostRead, fn() {
    let queries : NativeLocalJournalReadQueries = {
      original: self,
      database,
      crypto: Some(crypto),
      stamp_original: None,
      failure: None,
      invalidate_snapshot: _ => (),
    }
    let result = initialize(queries.bootstrap_access())
    match (queries.failure, result) {
      (
        _,
        Err(
          JournalStepFailed(_, _)
          | Journal(JournalStepFailed(_, _) | Epoch(JournalStepFailed(_, _)))
        ),
      ) => result
      (Some(original), _) => Err(original)
      (None, value) => value
    }
  })
}

///|
fn NativeLocalJournalReadQueries::operation_access(
  self : NativeLocalJournalReadQueries,
) -> NativeClientJournalOperationAccess {
  {
    reads: self.access(),
    before_construction: Some((bytes, nodes, depth) => {
      self.prepare_row_construction(bytes, nodes, depth)
    }),
    install_read_evidence_schema: max_rows => {
      (self.invalidate_snapshot)(Some("client_local_read_evidence"))
      (native_local_journal_physical_port.install_schema)(
        self,
        @host.ReadEvidenceSchema,
        max_rows,
      ).map_err(issue => issue.sqlite_issue())
    },
    install_run_definition_schema: max_rows => {
      (native_local_journal_physical_port.install_schema)(
        self,
        @host.RunDefinitionSchema,
        max_rows,
      ).map_err(issue => issue.sqlite_issue())
    },
    capacity_usage: table => {
      (native_local_journal_physical_port.capacity_usage)(self, table)
      .map(native_journal_sqlite_capacity)
      .map_err(issue => issue.sqlite_issue())
    },
    read_evidence_usage: (wire, max_rows, max_bytes) => {
      (native_local_journal_physical_port.observe_evidence_usage)(self, wire, {
        rows: max_rows,
        body_bytes: max_bytes,
      })
      .map(value => (value.rows, value.body_bytes))
      .map_err(issue => issue.sqlite_issue())
    },
    read_capacity: (table, key) => {
      (native_local_journal_physical_port.read_capacity)(self, {
        namespace_name: table,
        key,
      })
      .map(native_journal_sqlite_capacity)
      .map_err(issue => issue.sqlite_issue())
    },
    reserve_capacity: (table, key, bytes, objects, max_bytes, max_objects) => {
      (self.invalidate_snapshot)(Some(table))
      (native_local_journal_physical_port.reserve_capacity)(
        self,
        { namespace_name: table, key, },
        { reserved_bytes: bytes, reserved_objects: objects, },
        { reserved_bytes: max_bytes, reserved_objects: max_objects, },
      ).map_err(issue => issue.sqlite_issue())
    },
    grow_capacity: (
      key_scoped,
      table,
      key,
      previous,
      bytes,
      objects,
      max_bytes,
      max_objects,
    ) => {
      (self.invalidate_snapshot)(Some(table))
      let scope = if key_scoped { @host.PerKey } else { @host.SharedNamespace }
      (native_local_journal_physical_port.grow_capacity)(
        self,
        scope,
        { namespace_name: table, key, },
        {
          reserved_bytes: previous.reserved_bytes,
          reserved_objects: previous.reserved_objects,
        },
        { reserved_bytes: bytes, reserved_objects: objects, },
        { reserved_bytes: max_bytes, reserved_objects: max_objects, },
      ).map_err(issue => issue.sqlite_issue())
    },
    insert: (table, key, body) => {
      (self.invalidate_snapshot)(Some(table))
      (native_local_journal_physical_port.insert)(
        self,
        { namespace_name: table, key, },
        body,
      ).map_err(issue => issue.sqlite_issue())
    },
    remove_exact: (table, key, revision, body) => {
      (self.invalidate_snapshot)(Some(table))
      (native_local_journal_physical_port.remove_exact)(
        self,
        { namespace_name: table, key, },
        revision,
        body,
      ).map_err(issue => issue.sqlite_issue())
    },
    compare_exchange: (table, key, revision, body) => {
      (self.invalidate_snapshot)(Some(table))
      (native_local_journal_physical_port.compare_exchange)(
        self,
        { namespace_name: table, key, },
        revision,
        body,
      ).map_err(issue => issue.sqlite_issue())
    },
  }
}
