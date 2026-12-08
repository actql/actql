///|
/// Retain the response for exactly the rows owned by one physical send.
pub fn[E] ClientEffectClosedOriginal::prepare_dispatch_batch_response(
  self : Self,
  dispatches : FixedArray[@effect.EffectLedgerEntry],
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientJournalPhysicalWritePlan?, ClientEffectDispatchWriteIssue[E]] {
  let checkpoint = self.checkpoint
  let changed = DispatchOriginalChanged
  let capacity = DispatchPlanRefused(EffectDispatchCapacity)
  guard self.current is Some((row, (run, _, _))) && self.companion else {
    return Err(changed)
  }
  guard dispatches is [first, ..] else { return Err(changed) }
  if dispatches.length() > CLIENT_EFFECT_DISPATCH_RUN_ROWS {
    return Err(capacity)
  }
  let targets : Map[String, @effect.EffectLedgerEntry] = Map([])
  for entry in dispatches {
    guard entry.state is @effect.Dispatching &&
      entry.canonical_request_cid == first.canonical_request_cid &&
      !targets.contains(entry.cid) else {
      return Err(changed)
    }
    targets[entry.cid] = entry
  }
  if body.length() > CLIENT_EFFECT_SAVED_RESPONSE_BYTES {
    return Err(capacity)
  }
  guard @effect.prepare_effect_response_record_metadata(
      credential_use_cid,
      status_code,
      body,
      CLIENT_EFFECT_SAVED_RESPONSE_BYTES.to_int64(),
    )
    is Some(metadata) else {
    return Err(changed)
  }
  let wire = metadata.wire()
  let digest = @sha.hex(wire)
  let body_key = client_effect_http_response_key(row.key, metadata)
  let output = StringBuilder()
  let pending : Array[String] = []
  let mut matched = 0
  let mut invalid = false
  let mut raw_matched = false
  let (prior, base, _) = match
    read_effect_dispatch_witness(
      run,
      checkpoint,
      row.key,
      (table, key, bound) => {
        read(table, key, bound).bind(value => {
          if table == "client_effect_response_bytes" &&
            key == body_key &&
            value is Some(original) {
            raw_matched = original.body == body
          }
          Ok(value)
        })
      },
      visit=Some((entry, old) => {
        match targets.get(entry.cid) {
          None => if old is Some(fragment) { output.write_string(fragment) }
          Some(original) => {
            matched += 1
            invalid = invalid || original.wire != entry.wire
            let expected = client_effect_response_witness_fragment(
              entry.cid,
              digest,
            )
            match old {
              None => pending.push(entry.cid)
              Some(fragment) => invalid = invalid || fragment != expected
            }
            output.write_string(expected)
          }
        }
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard !invalid && matched == targets.length() else { return Err(changed) }
  if pending.is_empty() {
    return if raw_matched { Ok(None) } else { Err(changed) }
  }
  if pending.length() != matched {
    return Err(changed)
  }
  let suffix = output.to_string()
  let extent = base.length() + suffix.length()
  if extent.to_int64() > CLIENT_EFFECT_LEDGER_WITNESS_BYTES ||
    before_encode(
      extent + body.length() + wire.length() * pending.length(),
      4 * pending.length() + 12,
      4,
    )
    is Err(_) {
    return Err(capacity)
  }
  let mutations : Array[ClientJournalPhysicalMutation] = [
    {
      target: { namespace_name: "client_runs", key: row.key, },
      expected_revision: Some(row.revision),
      body: row.body,
    },
    {
      target: { namespace_name: "client_effect_response_bytes", key: body_key, },
      expected_revision: None,
      body,
    },
  ]
  for dispatch in pending {
    mutations.push({
      target: { namespace_name: "client_effect_response_meta", key: dispatch, },
      expected_revision: None,
      body: wire,
    })
  }
  Ok(
    Some({
      guards: [],
      mutations: FixedArray::from_array(mutations),
      exact_replacement: Some({
        original: { namespace_name: "client_effect_custody", row: prior, },
        revision: prior.revision + pending.length().to_int64(),
        body: @utf8.encode(base + suffix),
      }),
    }),
  )
}
