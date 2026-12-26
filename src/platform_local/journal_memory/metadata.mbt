///|
/// Maintain the same lookup keys as the combined catalog. These are physical
/// locators only. The caller authenticates the selected Run and its scope.
fn parse_object(wire : String) -> Map[String, Json]? {
  let value = @json.parse(wire) catch { _ => return None }
  guard value is Object(fields) else { return None }
  Some(fields)
}

///|
fn json_row(row : @host.ClientJournalPhysicalRow) -> Map[String, Json]? {
  let text = @utf8.decode(row.body[:]) catch { _ => return None }
  parse_object(text)
}

///|
fn definition_id(row : @host.ClientJournalPhysicalRow) -> String? {
  guard json_row(row) is Some(run) &&
    run.get("run_definition") is Some(String(wire)) &&
    parse_object(wire) is Some(definition) &&
    definition.get("run_definition_cid") is Some(String(cid)) else {
    return None
  }
  Some(cid)
}

///|
fn State::find_definition(
  self : State,
  cid : String,
) -> Result[String?, @sqlite.NativeSqliteIssue] {
  guard !cid.is_empty() &&
    @utf8.encode(cid).length() <= 512 &&
    !cid.contains("\u0000") else {
    return Err(InvalidName)
  }
  let found = self.definitions.get(cid)
  if found is Some(key) && (key.is_empty() || @utf8.encode(key).length() > 512) {
    return Err(InvalidName)
  }
  Ok(found)
}

///|
fn State::index_change(
  self : State,
  key : @host.ClientJournalPhysicalKey,
  prior : @host.ClientJournalPhysicalRow?,
  next : @host.ClientJournalPhysicalRow?,
) -> Result[State, @sqlite.NativeSqliteIssue] {
  match key.namespace_name {
    "client_runs" => {
      let mut definitions = self.definitions
      if prior is Some(row) {
        guard definition_id(row) is Some(cid) &&
          definitions.get(cid) == Some(key.key) else {
          return Err(Collision)
        }
        definitions = definitions.remove(cid)
      }
      if next is Some(row) {
        guard definition_id(row) is Some(cid) && !definitions.contains(cid) else {
          return Err(Collision)
        }
        definitions = definitions.insert(cid, key.key)
      }
      let state = { ..self, definitions, }
      if next is None {
        let why = row_key("client_effect_run_explanation", key.key)
        if state.rows.get(why) is Some(original) {
          return Ok({
            ..state,
            rows: state.rows.remove(why),
            body_bytes: state.body_bytes - original.body.length().to_int64(),
          })
        }
      }
      Ok(state)
    }
    @batch.SUBMISSION_NAMES_NAMESPACE if prior is None || next is None =>
      self.retain_name(if next is None { -1 } else { 1 })
    "client_local_read_evidence" => self.index_evidence(prior, next)
    @host.CLIENT_RELATION_SAMPLE_ADOPTIONS =>
      self.index_sample(key.key, prior, next)
    _ => Ok(self)
  }
}

///|
/// The retained name counter changes in the same Write as insertion or
/// removal, including its revision and exact decimal representation.
fn State::retain_name(
  self : State,
  delta : Int32,
) -> Result[State, @sqlite.NativeSqliteIssue] {
  let key = row_key("client_submission_name_custody", "retained")
  guard self.rows.get(key) is Some(row) && row.revision < 9223372036854775807L else {
    return Err(Collision)
  }
  let before = self.names
  let after = before + delta
  guard after >= 0 &&
    after <= 1024 &&
    row.body == @utf8.encode(before.to_string()) else {
    return Err(Collision)
  }
  let body = @utf8.encode(after.to_string())
  let next = { ..row, body, revision: row.revision + 1L, }
  Ok({
    ..self,
    names: after,
    rows: self.rows.insert(key, next),
    body_bytes: self.body_bytes + (body.length() - row.body.length()).to_int64(),
  })
}

///|
#derive(Eq, Hash)
priv enum EvidenceIndex {
  ByRequest(String)
  ByScope(String)
}

///|
fn State::index_evidence(
  self : State,
  prior : @host.ClientJournalPhysicalRow?,
  next : @host.ClientJournalPhysicalRow?,
) -> Result[State, @sqlite.NativeSqliteIssue] {
  let mut usage = self.evidence
  for entry in [(prior, -1L), (next, 1L)] {
    let (row, sign) = entry
    guard row is Some(row) else { continue }
    guard row.revision == 0L &&
      row.body.length().to_int64() <=
      @host.client_publication_read_evidence_limits().body_bytes &&
      json_row(row) is Some(fields) &&
      fields.length() == 4 &&
      fields.get("authorization_context") is Some(String(_)) &&
      fields.get("data_ceiling") is Some(String(_)) &&
      fields.get("egress_admission") is Some(String(_)) &&
      fields.get("request") is Some(String(request)) &&
      @utf8.encode(request).length() <= 4096 &&
      parse_object(request) is Some(original) else {
      return Err(Collision)
    }
    let keys : Array[EvidenceIndex] = [ByRequest(request)]
    if original.get("logical_request_scope_cid") is Some(String(cid)) {
      keys.push(ByScope(cid))
    }
    for index in keys {
      let old = usage.get(index).unwrap_or({ rows: 0L, body_bytes: 0L, })
      let size = old.body_bytes + sign * row.body.length().to_int64()
      let count = old.rows + sign
      usage = if count == 0L {
        usage.remove(index)
      } else {
        usage.insert(index, { rows: count, body_bytes: size, })
      }
    }
  }
  Ok({ ..self, evidence: usage, })
}

///|
fn valid_scope_cid(key : StringView) -> Bool {
  key.length() == 71 &&
  key.has_prefix("sha256:") &&
  key[7:].iter().all(c => ('0' <= c && c <= '9') || ('a' <= c && c <= 'f'))
}

///|
fn Connection::evidence_usage(
  self : Connection,
  publication : Bool,
  key : String,
  maximum : @host.ClientJournalPhysicalInventory,
) -> Result[@host.ClientJournalPhysicalInventory, @sqlite.NativeSqliteIssue] {
  let limit = @host.client_publication_read_evidence_limits()
  guard !key.is_empty() &&
    @utf8.encode(key).length() <= 4096 &&
    maximum.rows >= 0L &&
    maximum.rows <= limit.rows &&
    maximum.body_bytes >= 0L &&
    maximum.body_bytes <= limit.body_bytes else {
    return Err(InvalidLimit)
  }
  let index = if publication {
    guard self.writable && valid_scope_cid(key[:]) else {
      return Err(InvalidName)
    }
    EvidenceIndex::ByScope(key)
  } else {
    ByRequest(key)
  }
  self
  .read(scoped=true)
  .bind(state => {
    let cost = state.evidence
      .get(index)
      .unwrap_or({ rows: 0L, body_bytes: 0L, })
    guard cost.rows <= maximum.rows && cost.body_bytes <= maximum.body_bytes else {
      return Err(CapacityExceeded)
    }
    Ok(cost)
  })
}

///|
/// The indexes are part of the store. The custody namespace also has a
/// closed set of physical keys, checked when the Host admits its schema.
fn State::observe_schema(
  self : State,
  schema : @host.ClientJournalPhysicalSchema,
) -> Result[Int32, @sqlite.NativeSqliteIssue] {
  if schema is SubmittedNameSchema {
    let namespace_name = "client_submission_name_custody"
    for key, row in self.range(namespace_name) {
      if key.namespace_name != namespace_name {
        break
      }
      guard row.key == "issued" || row.key == "retained" else {
        return Err(Physical("Invalid submission name custody"))
      }
    }
  }
  Ok(1)
}
