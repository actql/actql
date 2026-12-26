///|
fn sample(
  row : @host.ClientJournalPhysicalRow,
) -> @host.ClientRelationSampleAdoption? {
  let prefix = @host.CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES
  guard row.body.length() >= prefix &&
    @host.decode_client_relation_sample_adoption_header(
      row.body[:prefix],
      row.body.length().to_int64(),
    )
    is Some(original) else {
    return None
  }
  Some(original.adoption)
}

///|
fn State::index_sample(
  self : State,
  key : String,
  prior : @host.ClientJournalPhysicalRow?,
  next : @host.ClientJournalPhysicalRow?,
) -> Result[State, @sqlite.NativeSqliteIssue] {
  let mut ordinals = self.samples
  if prior is Some(row) {
    guard sample(row) is Some(original) &&
      ordinals.get(original.journal_receipt_ordinal) == Some(key) else {
      return Err(Collision)
    }
    ordinals = ordinals.remove(original.journal_receipt_ordinal)
  }
  if next is Some(row) {
    // The physical key selects a request. The Host checks the definition
    // in the adoption against the start retained under that request.
    guard key.split_once("/") is Some((scope, reference)) &&
      valid_scope_cid(scope) &&
      sample(row) is Some(value) &&
      reference == value.sample_ref_cid[:] &&
      !ordinals.contains(value.journal_receipt_ordinal) else {
      return Err(Collision)
    }
    ordinals = ordinals.insert(value.journal_receipt_ordinal, key)
  }
  Ok({ ..self, samples: ordinals, })
}

///|
fn Connection::append_position(
  self : Connection,
  run : String,
  generation : String,
) -> Result[(Int64, Int64), @sqlite.NativeSqliteIssue] {
  self
  .write()
  .bind(state => {
    let high = state.samples.rev_keys().next().unwrap_or(0L)
    let mut current = 0L
    let namespace_name = @host.CLIENT_RELATION_SAMPLE_ADOPTIONS
    let prefix = run + "/"
    for key, row in state.range(namespace_name, after=prefix) {
      if key.namespace_name != namespace_name || !row.key.has_prefix(prefix) {
        break
      }
      guard sample(row) is Some(original) &&
        original.source_generation_cid != generation else {
        return Err(Collision)
      }
      current = Int64::max(current, original.run_receipt_ordinal)
    }
    Ok((high, current))
  })
}

///|
fn Connection::port_keys(
  self : Connection,
  run : String,
  port : String,
) -> Result[Array[String], @sqlite.NativeSqliteIssue] {
  self
  .read(scoped=true)
  .bind(state => {
    let matches = []
    let namespace_name = @host.CLIENT_RELATION_SAMPLE_ADOPTIONS
    let prefix = run + "/"
    for key, row in state.range(namespace_name, after=prefix) {
      if key.namespace_name != namespace_name || !row.key.has_prefix(prefix) {
        break
      }
      guard sample(row) is Some(original) else { return Err(Collision) }
      if original.output_port_id == port {
        matches.push(row.key)
        if matches.length() == 2 {
          break
        }
      }
    }
    Ok(matches)
  })
}
