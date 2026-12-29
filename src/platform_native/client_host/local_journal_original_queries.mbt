///|
// Private routing state, not another physical Owner. The same original pair
// and DB remain with the capture/failure. Remember the first scope failure so
// a conservative internal SQL refusal cannot replace its actual cause.
priv struct NativeLocalJournalReadQueries {
  original : NativeLocalJournalOriginalResources
  database : @sqlite.Database
  crypto : @crypto.Library?
  stamp_original : (NativeLocalHostConnection, @filesystem.NativeFileGeneration)?
  write_host : NativeLocalHostConnection?
  publication_read : @publication_store.NativePublicationReadEntry
  mut stamped_write : @host.ClientJournalStampedWrite?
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
fn journal_database_matches_store_receiver_ffi(
  database : @sqlite.Database,
  receiver : NativeLocalStoreOperationReceiver,
) -> Bool {
  legacy_journal_receiver_matches is Some(matches) &&
  matches(database, receiver)
}

///|
fn[T] NativeLocalJournalReadQueries::query(
  self : NativeLocalJournalReadQueries,
  query : () -> T,
  rollback~ : Bool = false,
) -> Result[T, @sqlite.NativeSqliteIssue] {
  if self.failure is Some(_) && !rollback {
    return Err(@sqlite.Busy)
  }
  if self.database.uses_pinned_local_journal() &&
    self.original.bound_journal_route(self.database) is Some(route) &&
    self.original.is_active_combined_read(route) {
    return Ok(query())
  }
  if !self.database.uses_pinned_local_journal() &&
    self.original.store_operation is Some(receiver) &&
    receiver.phase == StoreRouteRead &&
    journal_database_matches_store_receiver_ffi(self.database, receiver) {
    // The SAME bound Database brackets every SQL call below. Applying the
    // unbound manual exchange as well would enter the original pair twice.
    return Ok(query())
  }
  match self.original.query_while_read(query) {
    Ok(value) => Ok(value)
    Err(issue) => {
      if self.failure is None {
        self.failure = Some(issue)
      }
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
  if header.body_bytes < 0L || header.body_bytes > maximum {
    return Err(PhysicalSqlite(@sqlite.BodyTooLarge))
  }
  guard self.journal_body_copy_working(header.body_bytes, true)
    is Some((retained, execution, physical)) else {
    return Err(PhysicalSqlite(@sqlite.Busy))
  }
  if self.prepare_metadata_construction(retained, execution, physical) is Err(_) {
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
    try_metadata_construction: Some((r, e, raw) => {
      self.reserve_metadata_construction(r, e, raw, optional_limit=true)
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
    match_run_row: if self.database.uses_pinned_local_journal() {
      Some(row => self.match_funded_run_row(row))
    } else {
      None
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
    read_data_version: () => {
      self.query(() => self.database.read_data_version()).bind(value => value)
    },
    _observed_census: () => {
      self.query(() => self.database.submitted_name_census()).unwrap_or(-1L)
    },
    transaction: operation => self.transaction_with_stamped_write(operation),
  }
}

///|
fn[T] NativeLocalJournalOriginalResources::audit_read_stage(
  self : NativeLocalJournalOriginalResources,
  database : @sqlite.Database,
  crypto : @crypto.Library,
  audit : (NativeLocalJournalReadQueries) -> Result[T, NativeLocalAdoptionIssue],
  stamp_original~ : (
    NativeLocalHostConnection,
    @filesystem.NativeFileGeneration,
  )? = None,
) -> Result[T, NativeLocalAdoptionIssue] {
  self.stage(@arena.HostRead, fn() {
    // An audit already holds the actual Host Read, before the public
    // callback. Lend that interval so tag 0 only observes its lifetime.
    let auditing = match self.bound_journal_route(database) {
      Some(route) if self.store_operation is None &&
        route.receiver.capture.read_operation.try_enter() is Some(entered) => {
        let capture = route.receiver.capture
        capture.read_operation = entered
        Some(capture)
      }
      _ => None
    }
    defer (if auditing is Some(capture) {
      capture.read_operation = @host.client_journal_read_operation_idle()
    })
    let (_, finish) = match self.borrow_combined_journal_queries(database) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let queries : NativeLocalJournalReadQueries = {
      original: self,
      database,
      crypto: Some(crypto),
      stamp_original,
      write_host: None,
      publication_read: @publication_store.standalone_publication_read_entry(),
      stamped_write: None,
      failure: None,
      invalidate_snapshot: _ => (),
    }
    let result = audit(queries)
    let returned = finish()
    match (queries.failure, result, returned) {
      (
        _,
        Err(
          JournalStepFailed(_, _)
          | Journal(JournalStepFailed(_, _) | Epoch(JournalStepFailed(_, _))),
        ),
        _,
      ) => result
      (Some(original), _, _) => Err(original)
      (None, Err(_), _) => result
      (None, Ok(_), Err(issue)) => Err(issue)
      (None, Ok(_), Ok(_)) => result
    }
  })
}

///|
// Each position owns the Common guard and row, the native bind descriptor,
// and bounded key encoding. Original manifest and file bodies stay borrowed.
// The largest individual native key is at most the existing SQLite 512-byte
// key limit. No new material survives the scoped comparison.
fn NativeLocalJournalReadQueries::fund_journal_guards(
  self : NativeLocalJournalReadQueries,
  positions : Int32,
  additional_bindings~ : Int64 = 0L,
  largest_binding~ : Int64 = 0L,
  optional_limit~ : Bool = false,
) -> Result[Bool, NativeLocalJournalPhysicalIssue] {
  let count = positions.to_int64()
  guard @execution.preparation_representation_cost({
      record_headers: 12L + 6L * count,
      reference_slots: 32L + 12L * count,
      scalar_words: 16L + 6L * count,
      owned_utf16_units: 133L * count,
      owned_wire_bytes: 544L * count + additional_bindings,
    })
    is Some(execution) else {
    return Err(PhysicalSqlite(@sqlite.Busy))
  }
  self
  .reserve_metadata_construction(
    0L,
    execution,
    @resources.managed_byte_buffer_placement(Int64::max(512L, largest_binding)),
    optional_limit~,
  )
  .map_err(_ => PhysicalSqlite(@sqlite.Busy))
}

///|
fn NativeLocalJournalReadQueries::match_retained_configuration_rows(
  self : Self,
  rows : FixedArray[@host.ClientJournalPhysicalExactRow],
) -> Result[Bool, NativeLocalJournalPhysicalIssue] {
  // The selected file loans are already funded. SQLite keeps the transient
  // binding copies together for the duration of this exact-row comparison.
  let mut bindings = 0L
  let mut largest = 0L
  for row in rows {
    if row.row.body.length() > @host.CLIENT_RUN_JOURNAL_BODY_BYTES {
      let size = row.row.body.length().to_int64()
      bindings += Int64::max(
        size,
        @resources.managed_byte_buffer_placement(size),
      )
      largest = Int64::max(largest, size)
    }
  }
  if bindings > 0L {
    match
      self.fund_journal_guards(
        rows.length(),
        additional_bindings=bindings,
        largest_binding=largest,
      ) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  self.physical_match_exact_rows(rows)
}

///|
// The Run bytes are already held by this Read. Fund only the temporary
// SQLite binding and exact guard; a tight Read may use its regular copy path.
fn NativeLocalJournalReadQueries::match_funded_run_row(
  self : Self,
  row : @host.ClientJournalPhysicalRow,
) -> Result[Bool, @sqlite.NativeSqliteIssue] {
  let size = row.body.length().to_int64()
  self
  .fund_journal_guards(
    1,
    additional_bindings=Int64::max(
      size,
      @resources.managed_byte_buffer_placement(size),
    ),
    largest_binding=size,
    optional_limit=true,
  )
  .map_err(issue => issue.sqlite_issue())
  .bind(funded => {
    if funded {
      self
      .physical_match_exact_rows([{ namespace_name: "client_runs", row, }])
      .map_err(issue => issue.sqlite_issue())
    } else {
      Ok(false)
    }
  })
}

///|
fn NativeLocalJournalReadQueries::check_retained_configuration(
  self : NativeLocalJournalReadQueries,
  config : NativeLocalConfigurationSelection,
  manifest : Bytes?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  @host.check_client_journal_retained_configuration(
    Some(NativeLocalJournalReadQueries::match_retained_configuration_rows),
    self,
    config,
    manifest,
    config.files.length(),
    32,
    (selected, index) => {
      let original = selected.files[index]
      (original.name, original.body)
    },
    (queries, positions) => queries.fund_journal_guards(positions).map(_ => ()),
    PhysicalSqlite(@sqlite.Collision),
  ).map_err(_ => CustodyLost)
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
  initialize : (
    NativeLocalJournalReadQueries,
    NativeClientJournalBootstrapAccess,
  ) -> Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  self.stage(@arena.HostRead, fn() {
    let queries : NativeLocalJournalReadQueries = {
      original: self,
      database,
      crypto: Some(crypto),
      stamp_original: None,
      write_host: None,
      publication_read: @publication_store.standalone_publication_read_entry(),
      stamped_write: None,
      failure: None,
      invalidate_snapshot: _ => (),
    }
    let result = initialize(queries, queries.bootstrap_access())
    match (queries.failure, result) {
      (
        _,
        Err(
          JournalStepFailed(_, _)
          | Journal(JournalStepFailed(_, _) | Epoch(JournalStepFailed(_, _))),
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
    publication_read: self.publication_read,
    lookup_claim: (namespace_name, key) => {
      self
      .query(() => self.database.lookup_claim_ordinal(namespace_name, key))
      .bind(result => result)
    },
    construction: OriginalConstruction((bytes, nodes, depth) => {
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
      self.write_journal_row({ namespace_name: table, key, }, None, body)
    },
    matches_row: (namespace_name, row) => {
      self
      .fund_journal_guards(1)
      .bind(_ => self.physical_match_exact_rows([{ namespace_name, row, }]))
      .map_err(issue => issue.sqlite_issue())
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
      self.write_journal_row(
        { namespace_name: table, key, },
        Some(revision),
        body,
      )
    },
  }
}

///|
fn NativeLocalJournalReadQueries::write_journal_row(
  self : Self,
  target : @host.ClientJournalPhysicalKey,
  expected_revision : Int64?,
  body : Bytes,
) -> Result[Int64, @sqlite.NativeSqliteIssue] {
  (self.invalidate_snapshot)(Some(target.namespace_name))
  let result = match expected_revision {
    None => (native_local_journal_physical_port.insert)(self, target, body)
    Some(revision) =>
      (native_local_journal_physical_port.compare_exchange)(
        self, target, revision, body,
      )
  }
  result.map_err(issue => issue.sqlite_issue())
}

///|
priv enum NativeJournalStageIssue {
  JournalStageConflict(NativeClientRunJournalIssue)
  JournalStageFailed(NativeClientRunJournalIssue)
}

///|
enum NativeJournalCommitReceipt {
  JournalCommitAcknowledged
  JournalCommitUncertain(NativeClientRunJournalIssue)
  JournalCommitObserved(NativeClientRunJournalIssue)
}

///|
priv enum NativeJournalWriteProgress {
  BeforeJournalWrite
  EnteredJournalWrite
  JournalGuardsChanged
  FinishedJournalWrite(NativeJournalCommitReceipt)
}

///|
// Consume the Common plan in the original write transaction. SQLite compares
// the retained guards without copying their bodies back from the Journal.
fn NativeLocalJournalReadQueries::stage_journal_write_plan(
  self : Self,
  plan : @host.ClientJournalPhysicalWritePlan,
) -> Result[Unit, NativeJournalStageIssue] {
  plan.stage(
    guards => self.match_journal_plan_guards(guards),
    replacement => {
      (self.invalidate_snapshot)(Some(replacement.original.namespace_name))
      let result = self.physical_sql(() => {
        self.database.replace_pinned_journal_exact_record(
          replacement,
          body_extent=if replacement.original.namespace_name ==
            "client_submitted_intents" {
            Some(replacement.body.length().to_int64())
          } else {
            None
          },
        )
      })
      match result.map_err(issue => issue.sqlite_issue()) {
        Ok(_) => Ok(())
        Err(@sqlite.Collision) =>
          Err(JournalStageConflict(Physical(@sqlite.Collision)))
        Err(issue) => Err(JournalStageFailed(Physical(issue)))
      }
    },
    mutation => {
      match
        self.write_journal_row(
          mutation.target,
          mutation.expected_revision,
          mutation.body,
        ) {
        Ok(_) => Ok(true)
        Err(@sqlite.Collision) => Ok(false)
        Err(issue) => Err(JournalStageFailed(Physical(issue)))
      }
    },
    original => self.match_journal_plan_guards([original]).map(_ => true),
    JournalStageConflict(Physical(@sqlite.Collision)),
  )
}

///|
fn NativeLocalJournalReadQueries::match_journal_plan_guards(
  self : Self,
  guards : FixedArray[@host.ClientJournalPhysicalExactRow],
) -> Result[Unit, NativeJournalStageIssue] {
  if guards.is_empty() {
    return Ok(())
  }
  match
    self
    .fund_journal_guards(guards.length())
    .bind(_ => self.physical_match_exact_rows(guards)) {
    Ok(true) => Ok(())
    Ok(false) => Err(JournalStageConflict(CustodyLost))
    Err(issue) => Err(JournalStageFailed(Physical(issue.sqlite_issue())))
  }
}

///|
/// Resolve the original transaction after returning its enclosing Read.
pub fn[Issue, Cause] compare_exchange_native_journal_plan(
  with_read : (
    (NativeLocalJournalCapture) -> Result[
      NativeJournalCommitReceipt,
      NativeLocalAdoptionIssue,
    ],
  ) -> Result[NativeJournalCommitReceipt, Issue],
  plan : @host.ClientJournalPhysicalWritePlan,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
  commit_cause : (NativeClientRunJournalIssue) -> Cause,
  return_cause : (Issue) -> Cause?,
  delivery_reservation~ : (String, Int64)? = None,
  delivery_deletion~ : @host.LocalSDKDeliveryDeletionFence? = None,
) -> @host.ClientJournalCommitObservation[Unit, Unit, Cause, Issue] {
  let mut progress = BeforeJournalWrite
  let returned = with_read(capture => {
    capture.with_original_journal_queries((host, queries) => {
      let result = host.journal.transaction_with_commit_policy(
        () => {
          progress = EnteredJournalWrite
          current().bind(_ => {
            if delivery_reservation is Some((scope, maximum)) {
              match
                queries.reserve_saved_result_evidence(
                  plan, scope, maximum, delivery_deletion,
                ) {
                Ok(_) => ()
                Err(issue) => return Err(issue)
              }
            }
            match queries.stage_journal_write_plan(plan) {
              Ok(_) => current()
              Err(JournalStageConflict(issue)) => {
                progress = JournalGuardsChanged
                Err(issue)
              }
              Err(JournalStageFailed(issue)) => Err(issue)
            }
          })
        },
        reads=Some(queries.access()),
        return_refused_write=false,
        commit_successor=() => delivery_reservation.map(_ => plan),
      )
      let receipt = match result {
        Ok(_) => JournalCommitAcknowledged
        Err(JournalStepFailed(CommitSuccessorObserved(_), _) as issue) =>
          JournalCommitObserved(issue)
        Err(
          JournalStepFailed(
            SqlStep(@sqlite.Commit, _)
            | ScopeStep(@sqlite.Commit, _, _),
            _,
          ) as issue,
        ) => JournalCommitUncertain(issue)
        Err(issue) => return Err(Journal(issue))
      }
      progress = FinishedJournalWrite(receipt)
      Ok(receipt)
    })
  })
  match returned {
    Ok(JournalCommitAcknowledged) => Committed(None)
    Ok(JournalCommitUncertain(issue)) =>
      OutcomeUnknown(None, Some(commit_cause(issue)))
    Ok(JournalCommitObserved(issue)) =>
      OutcomeUnknown(Some(()), Some(commit_cause(issue)))
    Err(issue) =>
      match progress {
        BeforeJournalWrite => Unavailable(issue)
        EnteredJournalWrite => DefinitelyNotCommitted(issue)
        JournalGuardsChanged => Conflict(issue)
        FinishedJournalWrite(JournalCommitAcknowledged) =>
          OutcomeUnknown(None, return_cause(issue))
        FinishedJournalWrite(
          JournalCommitUncertain(failure)
          | JournalCommitObserved(failure),
        ) => OutcomeUnknown(None, Some(commit_cause(failure)))
      }
  }
}

///|
fn NativeLocalJournalReadQueries::confirm_ended_delivery_commit(
  self : Self,
  plan : @host.ClientJournalPhysicalWritePlan,
) -> Bool {
  guard plan.exact_replacement is None &&
    !plan.mutations.is_empty() &&
    self.fund_journal_guards(plan.mutations.length()) is Ok(_) else {
    return false
  }
  let successors = FixedArray::makei(plan.mutations.length(), index => {
    let change = plan.mutations[index]
    @host.ClientJournalPhysicalExactRow::{
      namespace_name: change.target.namespace_name,
      row: {
        key: change.target.key,
        revision: change.successor_revision(),
        body: change.body,
      },
    }
  })
  self.with_original_journal_snapshot(self.access(), () => {
    self
    .physical_match_exact_rows(successors)
    .map_err(issue => {
      match issue {
        PhysicalScope(scope, _) => scope
        _ => Physical(issue.sqlite_issue())
      }
    })
  })
  is Ok(true)
}

///|
fn NativeLocalJournalReadQueries::reserve_saved_result_evidence(
  self : Self,
  plan : @host.ClientJournalPhysicalWritePlan,
  scope : String,
  maximum : Int64,
  deletion : @host.LocalSDKDeliveryDeletionFence?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  for mutation in plan.mutations {
    if mutation.target.namespace_name !=
      @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE {
      continue
    }
    if deletion is Some(fence) {
      let available = fence.require_available(
        (target, limit) => {
          match
            self
            .query(() => {
              self.database.read_with_body_limit(
                target.namespace_name,
                target.key,
                limit.to_int64(),
              )
            })
            .bind(reply => reply) {
            Ok(row) =>
              Ok(
                Some({
                  key: target.key,
                  revision: row.revision,
                  body: row.body,
                }),
              )
            Err(@sqlite.NotFound) => Ok(None)
            Err(issue) => Err(NativeClientRunJournalIssue::Physical(issue))
          }
        },
        () => Ok(()),
        PublicationObservation(@publication_store.DeliveryAttemptUnresolved),
        CustodyLost,
      )
      if available is Err(issue) {
        return Err(issue)
      }
    }
    let operations = self.operation_access()
    let prepared = @host.prepare_client_publication_read_evidence_reservation(
      scope,
      maximum,
      mutation.body.length().to_int64(),
      (scope, limit) => {
        self
        .physical_sql(() => {
          self.database.publication_read_evidence_scope_usage(
            scope,
            limit.rows,
            limit.body_bytes,
          )
        })
        .map(usage => {
          let (rows, body_bytes) = usage
          @host.ClientJournalPhysicalInventory::{ rows, body_bytes, }
        })
        .map_err(issue => issue.sqlite_issue())
      },
    )
    let reservation = match prepared {
      Ok(Some(value)) => value
      Ok(None) | Err(@sqlite.CapacityExceeded) => return Err(CapacityExceeded)
      Err(issue) => return Err(Physical(issue))
    }
    return match
      (operations.reserve_capacity)(
        reservation.key.namespace_name,
        reservation.key.key,
        reservation.amount.reserved_bytes,
        reservation.amount.reserved_objects,
        reservation.maximum.reserved_bytes,
        reservation.maximum.reserved_objects,
      ) {
      Ok(fresh) if fresh == reservation.insert_required => Ok(())
      Ok(_) => Err(CustodyLost)
      Err(issue) => Err(Physical(issue))
    }
  }
  Ok(())
}

///|
// Use this inside the existing retained-row Read. SQLite and the original host
// route retain one separate observation per step. A failed physical return
// keeps the original retained transaction and cleanup responsibility.
fn[T] NativeLocalJournalReadQueries::with_stamped_journal_rows(
  self : NativeLocalJournalReadQueries,
  reads : NativeClientJournalReadAccess,
  read : (@host.ClientJournalPhysicalReadStamp) -> Result[
    T,
    NativeLocalAdoptionIssue,
  ],
) -> Result[T, NativeLocalAdoptionIssue] {
  self.with_original_journal_snapshot(reads, fn() {
    match (native_local_journal_physical_port.observe_read_stamp)(self) {
      Ok(stamp) => read(stamp)
      Err(PhysicalScope(issue, _)) => Err(issue)
      Err(issue) => Err(Physical(issue.sqlite_issue()))
    }
  })
}

///|
fn[T] NativeLocalJournalReadQueries::with_original_journal_snapshot(
  self : NativeLocalJournalReadQueries,
  reads : NativeClientJournalReadAccess,
  read : () -> Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  match
    client_journal_transaction_operation(
      self.database,
      JournalReadBegin,
      Some(reads),
    ) {
    Ok(_) => ()
    Err(failure) => {
      if failure.requires_reconciliation() {
        fence_client_journal_transactions(self.database, Some(reads))
      }
      return Err(JournalStepFailed(failure, None))
    }
  }
  let result = read()
  let stopped : Result[Unit, NativeClientJournalStepFailure] = match
    self.observe_original_sqlite_step(@sqlite.Rollback, read_cleanup=true) {
    Ok(observed) => JournalRollback.check_observation(observed)
    Err(PhysicalScope(issue, physical)) =>
      Err(ScopeStep(@sqlite.Rollback, issue, physical))
    Err(_) =>
      Err(ScopeStep(@sqlite.Rollback, OriginalResourceScopePending, None))
  }
  match stopped {
    Ok(_) => result
    Err(failure) => {
      fence_client_journal_transactions(self.database, Some(reads))
      let primary = match result {
        Ok(_) => None
        Err(issue) => Some(issue)
      }
      Err(JournalStepFailed(failure, primary))
    }
  }
}

///|
fn NativeLocalJournalReadQueries::check_configuration_manifest(
  self : NativeLocalJournalReadQueries,
  host : NativeLocalHostConnection,
  physical : @host.ClientJournalPhysicalReadStamp,
) -> Result[@host.ClientJournalPointFact?, NativeLocalAdoptionIssue] {
  guard host.journal_stamp is Some(owner) &&
    owner.generation.admit_read(physical) is Some(stamp) else {
    return Err(Fenced)
  }
  let selected = host.session.settings.manifest
  let limit = selected.length().to_int64()
  let key : @host.ClientJournalPhysicalKey = {
    namespace_name: "client_local_settings",
    key: "manifest",
  }
  if owner.manifest is Some(original) {
    match
      original.lookup(stamp, key, bytes => {
        if bytes == limit {
          Ok(())
        } else {
          Err(NativeLocalAdoptionIssue::CustodyLost)
        }
      }) {
      Ok(@host.PointObserved(Some(row))) if row.revision == 0L &&
        row.body == selected => return Ok(Some(original))
      Ok(@host.PointUnobserved) => ()
      Ok(@host.PointObserved(_)) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    owner.manifest = None
  }
  let target = @host.ReadKey(key)
  let row = match
    self.funded_row(
      target,
      limit,
      NativeLocalJournalReadQueries::fund_bounded_row,
    ) {
    Ok(row) if row.revision == 0L && row.body == selected => row
    _ => return Err(CustodyLost)
  }
  // The original row backing already belongs to this Read. Retain the small
  // Common wrapper only after the transaction and its original Read return.
  let controls = @execution.preparation_representation_cost({
    record_headers: 3L,
    reference_slots: 8L,
    scalar_words: 1L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  if self.prepare_metadata_construction(controls, controls, controls) is Err(_) {
    return Err(ConfigurationLimit)
  }
  let observed : Result[
    @host.ClientJournalPhysicalRow?,
    NativeLocalAdoptionIssue,
  ] = Ok(Some(row))
  Ok(@host.retain_client_journal_point_fact(stamp, target, observed))
}

///|
fn NativeLocalJournalReadQueries::transaction_with_stamped_write(
  self : NativeLocalJournalReadQueries,
  operation : NativeClientJournalTransactionOperation,
) -> Result[Unit, NativeClientJournalStepFailure] {
  let step = operation.sqlite_step()
  let observed = self.observe_original_sqlite_step(step)
  // A driver can surface a lost reply as a generic SQLite rejection. The
  // ended transaction and the exact durable successor supply the proof.
  let result = match observed {
    Ok(
      {
        result: Err(
          { reply: @sqlite.SqlReplyLost | @sqlite.SqlRejected(_), .. },
        ),
        state: Some(Ok(@sqlite.NoActiveSqliteTransaction)),
      } as reply,
    ) if operation is JournalCommitForDelivery(plan) &&
      self.confirm_ended_delivery_commit(plan) =>
      Err(CommitSuccessorObserved(reply))
    Ok(observation) => operation.check_observation(observation)
    Err(PhysicalScope(issue, physical)) => Err(ScopeStep(step, issue, physical))
    Err(_) => Err(ScopeStep(step, OriginalResourceScopePending, None))
  }
  guard self.write_host is Some(host) else { return result }
  match step {
    @sqlite.BeginImmediate => {
      guard result is Ok(_) else {
        if host.journal_stamp is Some(owner) {
          owner.generation.invalidate()
          owner.manifest = None
        }
        return result
      }
      match self.begin_stamped_write(host) {
        Ok(_) => result
        Err(issue) => {
          // BEGIN is already known to have entered the original transaction.
          // The caller owns its existing reconciliation and close.
          if host.journal_stamp is Some(owner) {
            owner.generation.invalidate()
            owner.manifest = None
          }
          let physical = match observed {
            Ok(value) => Some(value)
            Err(_) => None
          }
          Err(ScopeStep(step, issue, physical))
        }
      }
    }
    @sqlite.BeginDeferred => result
    @sqlite.Commit | @sqlite.Rollback => {
      if result is Err(CommitStillActive(_)) {
        // The same Write remains active until its original rollback returns.
        return result
      }
      if host.journal_stamp is Some(owner) {
        if self.stamped_write is Some(write) {
          self.stamped_write = None
          if result is Err(CommitSuccessorObserved(_)) {
            owner.generation.finish_observed_write(write)
          } else {
            let physical_step : @host.ClientJournalPhysicalTransactionStep = if step
              is @sqlite.Commit {
              @host.Commit
            } else {
              @host.Rollback
            }
            let disposition : @host.ClientJournalTransactionDisposition = if result
              is Ok(_) {
              @host.TransactionAcknowledged
            } else {
              @host.TransactionRequiresReconciliation
            }
            owner.generation.finish_write(write, physical_step, disposition)
            |> ignore
          }
        } else {
          owner.generation.invalidate()
        }
        if step is @sqlite.Commit || result is Err(_) {
          owner.manifest = None
        }
      }
      result
    }
  }
}

///|
fn NativeLocalJournalReadQueries::begin_stamped_write(
  self : NativeLocalJournalReadQueries,
  host : NativeLocalHostConnection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let file = match host.observe_database_file_original() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let stamp = match self.physical_read_stamp_original(host, file) {
    Ok(value) => value
    Err(PhysicalScope(issue, _)) => return Err(issue)
    Err(issue) => return Err(Physical(issue.sqlite_issue()))
  }
  guard host.journal_stamp is Some(owner) &&
    owner.generation.begin_write(stamp) is Some(write) else {
    return Err(Fenced)
  }
  self.stamped_write = Some(write)
  Ok(())
}

///|
fn NativeLocalJournalReadQueries::check_stamped_installation_rows(
  self : NativeLocalJournalReadQueries,
  reads : NativeClientJournalReadAccess,
  host : NativeLocalHostConnection,
  installation : @host.ClientLocalJournalInstallationOriginal,
) -> Result[@host.ClientJournalOriginalDataStamp?, NativeLocalAdoptionIssue] {
  self.with_original_journal_snapshot(reads, fn() {
    let stamp = match
      (native_local_journal_physical_port.observe_read_stamp)(self) {
      Ok(physical) => {
        guard host.journal_stamp is Some(owner) &&
          owner.generation.admit_read(physical) is Some(stamp) else {
          return Err(Fenced)
        }
        if stamp.installation_rows_current(installation) {
          return Ok(Some(stamp))
        }
        Some(stamp)
      }
      Err(PhysicalStampUnavailable(_)) => {
        // We still own the entered Read for the same live DB. This result
        // cannot cache any value; the exact checks below use this snapshot.
        if host.journal_stamp is Some(owner) {
          owner.generation.invalidate()
          owner.manifest = None
        }
        None
      }
      Err(PhysicalScope(issue, _)) => return Err(issue)
      Err(issue) => return Err(Physical(issue.sqlite_issue()))
    }
    let settings = host.session.settings
    match self.check_retained_configuration(settings, Some(settings.manifest)) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    match
      self.physical_sql(() => {
        self.database.match_local_journal_singleton(
          "client_local_adoption",
          "adoption",
          0L,
          host.adoption_row_body(),
        )
      }) {
      Ok(true) => Ok(stamp)
      Ok(false) => Err(CustodyLost)
      Err(PhysicalScope(issue, _)) => Err(issue)
      Err(issue) => Err(Physical(issue.sqlite_issue()))
    }
  })
}

///|
fn NativeLocalJournalReadQueries::read_canonical_adoption(
  self : NativeLocalJournalReadQueries,
  reads : NativeClientJournalReadAccess,
  selection : @host.ClientLocalJournalAdoptionSelection,
) -> Result[@sqlite.NativeJournalEntry, NativeLocalAdoptionIssue] {
  let exact = native_journal_adoption_row(selection)
  self.with_original_journal_snapshot(reads, fn() {
    // Do not reuse an external mark. This connection already began the
    // original Read; its next SQLite access samples main before any matches.
    match
      self.query(() => self.database.read_data_version()).bind(value => value) {
      Err(issue) => return Err(Physical(issue))
      Ok(_) => ()
    }
    match
      self
      .query(() => self.database.read_local_journal_catalog())
      .bind(value => value) {
      Err(issue) => return Err(Physical(issue))
      Ok(_) => ()
    }
    self.match_canonical_adoption(exact)
  })
}

///|
fn NativeLocalJournalReadQueries::match_canonical_adoption(
  self : NativeLocalJournalReadQueries,
  exact : @host.ClientJournalPhysicalExactRow,
) -> Result[@sqlite.NativeJournalEntry, NativeLocalAdoptionIssue] {
  let observation = self
    .query(() => {
      self.database.match_local_journal_singleton(
        exact.namespace_name,
        exact.row.key,
        exact.row.revision,
        exact.row.body,
      )
    })
    .bind(value => value)
  match observation {
    Err(issue) => Err(Physical(issue))
    Ok(false) => Err(CustodyLost)
    Ok(true) =>
      // The original Read observed complete equality in SQLite and owns
      // these exact bytes, including the namespace singleton check.
      Ok({
        key: exact.row.key,
        revision: exact.row.revision,
        body: exact.row.body,
      })
  }
}
