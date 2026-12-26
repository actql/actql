///|
#derive(Eq, Hash)
priv struct ObservationKey {
  namespace_name : String
  authority : String
  definition : String
}

///|
fn observation_key(key : @sqlite.NativeJournalObservationKey) -> ObservationKey {
  {
    namespace_name: key.namespace_id,
    authority: key.authority_scope_cid,
    definition: key.definition_cid,
  }
}

///|
/// Select through the same Run definition index as point lookup. A matching
/// locator alone never grants observation or authorizes a new submission.
fn Connection::observation_wire(
  self : Connection,
  key : @sqlite.NativeJournalObservationKey,
  request : Bool,
) -> Result[String?, @sqlite.NativeSqliteIssue] {
  self
  .read()
  .bind(state => {
    guard state.definitions.get(key.definition_cid) is Some(owner) else {
      return Ok(None)
    }
    guard state.rows.get(row_key("client_runs", owner)) is Some(row) &&
      json_row(row) is Some(run) &&
      run.get("run_definition") is Some(String(wire)) &&
      parse_object(wire) is Some(definition) else {
      return Err(Collision)
    }
    guard definition.get("scope_id") is Some(String(scope)) &&
      scope == key.namespace_id else {
      return Ok(None)
    }
    if request {
      guard run.get("request") is Some(String(value)) &&
        @utf8.encode(value).length() <= 4096 else {
        return Ok(None)
      }
      Ok(Some(value))
    } else if @utf8.encode(wire).length() <= 65536 {
      Ok(Some(wire))
    } else {
      Ok(None)
    }
  })
}

///|
fn Connection::observation(
  self : Connection,
) -> @sqlite.NativeJournalObservationPorts {
  {
    format_current: () => self.read() is Ok(_),
    request_wire: key => self.observation_wire(key, true),
    definition_wire: key => self.observation_wire(key, false),
    read: key => {
      self.write().map(state => state.observations.get(observation_key(key)))
    },
    insert: (key, budget, maximum) => {
      self
      .write()
      .bind(state => {
        let original = observation_key(key)
        if state.observations.length() >= maximum ||
          state.observations.contains(original) {
          return Ok(false)
        }
        guard budget.request_id.length() <= 256 &&
          budget.scope.length() <= 64 &&
          budget.revision.length() <= 64 &&
          budget.context.unwrap_or("").length() <= 256 else {
          return Err(InvalidLimit)
        }
        let initial = { ..budget, records: 0L, bytes: 0L, owner_fact: None, }
        self.transaction = Some({
          ..state,
          observations: state.observations.insert(original, initial),
        })
        Ok(true)
      })
    },
    charge: (key, bytes, fact) => {
      self
      .write()
      .bind(state => {
        let original = observation_key(key)
        guard state.observations.get(original) is Some(prior) else {
          return Ok(false)
        }
        guard bytes >= 0L &&
          bytes <= 9223372036854775807L - prior.bytes &&
          prior.records < 9223372036854775807L &&
          fact.unwrap_or("").length() <= 64 else {
          return Err(CapacityExceeded)
        }
        let next = {
          ..prior,
          records: prior.records + 1L,
          bytes: prior.bytes + bytes,
          owner_fact: if fact is None {
            prior.owner_fact
          } else {
            fact
          },
        }
        self.transaction = Some({
          ..state,
          observations: state.observations.insert(original, next),
        })
        Ok(true)
      })
    },
  }
}
