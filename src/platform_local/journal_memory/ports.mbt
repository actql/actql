///|
fn Connection::ports(self : Connection) -> @sqlite.NativeLocalJournalConnection {
  {
    durability: Volatile,
    close: () => self.close(),
    catalog_initialize: () => self.initialize_catalog(),
    catalog_read: () => {
      self.read().map(state => state.reservations.length().to_int64())
    },
    data_version: () => {
      self
      .check_open()
      .map(_ => self.transaction.unwrap_or(self.store.current).version)
    },
    match_exact_rows: guards => {
      self.read().map(state => guards.all(original => state.matches(original)))
    },
    transaction_active: () => {
      self.check_open().map(_ => self.transaction is Some(_))
    },
    write_active: () => self.check_open().map(_ => self.writable),
    transaction_step: step => self.step(step),
    observe_header: target => {
      self.read().map(state => state.lookup(target).map(header))
    },
    read_row: (target, limit, recovery) => {
      self.read_row(target, limit, recovery)
    },
    read_exact_body: (target, observed) => self.exact_body(target, observed),
    mutate_record: (mutation, key, body, limit) => {
      self.mutate(mutation, key, body, limit)
    },
    replace_exact_record: (change, limit) => {
      let { namespace_name, row, } = change.original
      self
      .mutate(
        ReplaceRecord(row.revision),
        { namespace_name, key: row.key, },
        change.body,
        limit,
        exact=change,
      )
      .map(_ => ())
    },
    read_capacity: key => {
      self.read().map(state => state.reservations.get(key).map(capacity))
    },
    has_reservation_in_range: (name, lower, upper) => {
      self
      .read()
      .map(state => {
        let lower = @utf8.encode(lower)
        let upper = @utf8.encode(upper)
        for key, _ in state.reservations {
          if key.namespace_name == name {
            let bytes = @utf8.encode(key.key)
            if bytes.lexical_compare(lower) >= 0 &&
              bytes.lexical_compare(upper) < 0 {
              return true
            }
          }
        }
        false
      })
    },
    capacity_usage: name => {
      self
      .read()
      .map(state => {
        let (_, bytes, objects) = state.usage(name)
        capacity((bytes, objects))
      })
    },
    reserve_capacity: (key, value, maximum) => self.reserve(key, value, maximum),
    release_capacity: (key, value) => self.release(key, value),
    grow_capacity: (scope, key, previous, increase, maximum) => {
      self.grow(scope, key, previous, increase, maximum)
    },
    read_body_batch: request => self.batch(request),
    sample_append_position: (run, generation) => {
      self.append_position(run, generation)
    },
    sample_port_keys: (run, port) => self.port_keys(run, port),
    find_run_definition_key: cid => {
      self.read(scoped=true).bind(state => state.find_definition(cid))
    },
    observe_evidence_usage: (publication, key, maximum) => {
      self.evidence_usage(publication, key, maximum)
    },
    observe_schema: schema => {
      self.read().bind(state => state.observe_schema(schema))
    },
    submitted_name_census: () => {
      self.read(scoped=true).map(state => state.names.to_int64())
    },
    lookup_claim_ordinal: key => self.read().map(state => state.claims.get(key)),
    claim_ordinal: (key, maximum) => self.claim(key, maximum),
    database_usage: () => {
      self
      .read()
      .map(state => {
        record_count: state.rows.length().to_int64(),
        body_bytes: state.body_bytes,
        reservation_count: state.reservations.length().to_int64(),
      })
    },
    observation: self.observation(),
  }
}
