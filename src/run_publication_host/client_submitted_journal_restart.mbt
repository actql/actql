///|
const CLIENT_SUBMISSION_RETIREMENT_NAMESPACE : String = "client_submitted_intent_retirement"

///|
const CLIENT_SUBMISSION_RESTART_NAMESPACE : String = "client_submission_restarts"

///|
/// The checked count and its existing physical CAS coordinate. The absence
/// of this record contributes zero to the same inventory equation.
fn client_submitted_journal_counter(
  row : ClientJournalPhysicalRow?,
  key : String,
  issued : Int32,
) -> Result[Int32, ClientJournalDecodingIssue] {
  match row {
    None => Ok(0)
    Some(original) => {
      guard original.key == key && original.revision >= 0L else {
        return Err(CustodyLost)
      }
      guard client_journal_issuance_count(original.body, issued) is Ok(retired) &&
        retired > 0 &&
        original.revision == (retired - 1).to_int64() else {
        return Err(CustodyLost)
      }
      Ok(retired)
    }
  }
}

///|
/// Existing restart evidence remains charged after its fresh Submission is
/// retired. Keep this tally independent of the live-intent usage record.
fn client_submitted_journal_restart_usage(
  row : ClientJournalPhysicalRow?,
  issued : Int32,
  max_records : Int32,
) -> Result[(Int32, Int64), ClientJournalDecodingIssue] {
  guard row is Some(original) else { return Ok((0, 0L)) }
  guard original.key == "issued" &&
    original.body.length() <= max_records.to_string().length() + 20 else {
    return Err(CustodyLost)
  }
  let text = @utf8.decode(original.body) catch { _ => return Err(CustodyLost) }
  guard text.split_once(":") is Some((prefix, _)) &&
    client_journal_issuance_count(@utf8.encode(prefix.to_owned()), issued)
    is Ok(count) &&
    count > 0 &&
    original.revision == (count - 1).to_int64() &&
    client_submitted_journal_usage(
      { ..original, key: "retained", },
      count,
      max_records,
    )
    is Ok(bytes) &&
    bytes > 0L else {
    return Err(CustodyLost)
  }
  Ok((count, bytes))
}

///|
/// A durable observation of an explicit restart decision. The reference
/// records carry the preexisting public epoch attestations, never their key.
pub struct ClientSubmittedJournalRestart {
  previous : ClientSubmissionReferenceRecord
  fresh : ClientSubmissionReferenceRecord
  actor : String
  intent_cid : String
  acknowledgement : String
}

///|
pub fn prepare_client_submitted_journal_restart(
  previous : ClientSubmissionReferenceRecord,
  fresh : ClientSubmissionReferenceRecord,
  actor : String,
  intent_cid : String,
  acknowledgement : String,
) -> Result[ClientSubmittedJournalRestart, ClientJournalEncodingIssue] {
  guard previous.request_id != fresh.request_id &&
    previous.epoch.authority_scope_cid == fresh.epoch.authority_scope_cid &&
    valid_client_request_cid(intent_cid) &&
    client_restart_acknowledged(Some(acknowledgement), !actor.is_empty()) else {
    return Err(Encoding)
  }
  Ok({ previous, fresh, actor, intent_cid, acknowledgement, })
}

///|
fn client_submitted_journal_restart_body(
  restart : ClientSubmittedJournalRestart,
) -> Result[Bytes, ClientJournalEncodingIssue] {
  let { previous, fresh, actor, intent_cid, acknowledgement, } = restart
  try {
    let writer = @encode.writer(CLIENT_SUBMITTED_JOURNAL_BODY_BYTES, 16, 2)
    @encode.begin_object(writer)
    @encode.key(writer, "acknowledgement")
    @encode.string_value(writer, acknowledgement)
    @encode.key(writer, "actor")
    @encode.string_value(writer, actor)
    @encode.key(writer, "fresh")
    @encode.string_value(writer, fresh.wire)
    @encode.key(writer, "intent_cid")
    @encode.string_value(writer, intent_cid)
    @encode.key(writer, "previous")
    @encode.string_value(writer, previous.wire)
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}

///|
fn decode_client_submitted_journal_restart(
  body : Bytes,
) -> Result[ClientSubmittedJournalRestart, ClientJournalDecodingIssue] {
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: CLIENT_SUBMITTED_JOURNAL_BODY_BYTES,
      max_nodes: 16,
      max_depth: 2,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: 16,
      max_depth: 2,
      max_string_bytes: CLIENT_SUBMISSION_REFERENCE_RECORD_BYTES,
      max_total_string_bytes: body.length(),
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "acknowledgement", "actor", "fresh", "intent_cid", "previous",
    ])
    is Ok(object) else {
    return Err(CustodyLost)
  }
  let text = key => {
    @decode.lookup(object, key).bind(value => @decode.text(value).to_option())
  }
  guard text("acknowledgement") is Some(acknowledgement) &&
    text("actor") is Some(actor) &&
    text("fresh") is Some(fresh_wire) &&
    text("intent_cid") is Some(intent_cid) &&
    text("previous") is Some(previous_wire) &&
    admit_client_submission_reference_record(fresh_wire) is Ok(fresh) &&
    admit_client_submission_reference_record(previous_wire) is Ok(previous) else {
    return Err(CustodyLost)
  }
  guard prepare_client_submitted_journal_restart(
      previous, fresh, actor, intent_cid, acknowledgement,
    )
    is Ok(restart) &&
    client_submitted_journal_restart_body(restart) is Ok(canonical) &&
    canonical == body else {
    return Err(CustodyLost)
  }
  Ok(restart)
}

///|
fn client_submitted_journal_restart_cid(body : Bytes) -> String {
  "sha256:" + @sha.hex(body)
}

///|
/// A stored link can be disclosed only with its exact original submission.
fn verify_client_submitted_journal_restart(
  record : ClientSubmittedJournalEncoding,
  row : ClientJournalPhysicalRow?,
) -> Result[ClientSubmittedJournalRestart?, ClientJournalDecodingIssue] {
  match (record.restart_cid, row) {
    (None, None) => Ok(None)
    (Some(cid), Some(original)) => {
      guard original.key == record.reference.request_id &&
        original.revision == 0L &&
        client_submitted_journal_restart_cid(original.body) == cid &&
        decode_client_submitted_journal_restart(original.body) is Ok(restart) &&
        restart.fresh.wire == record.reference.wire &&
        restart.intent_cid == client_submitted_intent_cid(record.intent) else {
        return Err(CustodyLost)
      }
      Ok(Some(restart))
    }
    _ => Err(CustodyLost)
  }
}

///|
/// Read the immutable restart link only for a Submission carrying its CID.
pub fn[E] read_client_submitted_journal_restart(
  record : ClientSubmittedJournalEncoding,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[ClientSubmittedJournalRestart?, E] {
  guard record.restart_cid is Some(_) else { return Ok(None) }
  read(
    CLIENT_SUBMISSION_RESTART_NAMESPACE,
    record.reference.request_id,
    CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
  ).bind(row => {
    verify_client_submitted_journal_restart(record, row).map_err(_ =>
      custody_lost)
  })
}

///|
/// The public restart acknowledgement excludes the Host-authenticated actor.
pub fn ClientSubmittedJournalRestart::public_history(
  self : Self,
) -> (String, String) {
  (self.previous.wire, self.acknowledgement)
}

///|
/// The retirement operation belongs to the Host. A public restart
/// acknowledgement does not supply this exact revision or authorize removal.
priv struct ClientSubmittedJournalRetirement {
  original : ClientJournalPhysicalRow
  freed_bytes : Int64
  counter : ClientJournalPhysicalMutation
  usage : ClientJournalPhysicalMutation
  archive : ClientJournalPhysicalMutation?
}

///|
fn[E] prepare_client_submitted_journal_retirement(
  reference : ClientSubmissionReferenceRecord,
  expected_revision : Int64,
  validity : SubmissionEpochValidity,
  issued : ClientJournalPhysicalRow,
  usage : ClientJournalPhysicalRow,
  retired : ClientJournalPhysicalRow?,
  max_records : Int32,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
) -> Result[ClientSubmittedJournalRetirement?, E] {
  if validity != @request_scope.Expired || expected_revision < 0L {
    return Err(custody_lost)
  }
  let previous = match
    read(
      "client_submitted_intents",
      reference.request_id,
      CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
    ) {
    Ok(None) => return Ok(None)
    Ok(Some(row)) => row
    Err(issue) => return Err(issue)
  }
  guard previous.key == reference.request_id &&
    previous.revision == expected_revision &&
    decode_client_submitted_journal_row(
      previous.body,
      before_construction=Some(fund),
    )
    is Ok(record) &&
    record.reference.wire == reference.wire &&
    record.run_admission is None &&
    record.preparation_problem is Some(_) else {
    return Err(custody_lost)
  }
  match client_restart_prior_run_absent(reference, read, custody_lost) {
    Ok(true) => ()
    Ok(false) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  guard client_journal_issuance_count(issued.body, max_records) is Ok(total) &&
    client_submitted_journal_counter(retired, "retired", total) is Ok(count) &&
    count < total &&
    client_submitted_journal_usage(usage, total - count, max_records)
    is Ok(bytes) &&
    usage.revision == issued.revision else {
    return Err(custody_lost)
  }
  let archive = match record.restart_cid {
    None => None
    Some(_) => {
      let original = match
        read(
          CLIENT_SUBMISSION_RESTART_NAMESPACE,
          previous.key,
          CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
        ) {
        Ok(Some(row)) => row
        Ok(None) => return Err(custody_lost)
        Err(issue) => return Err(issue)
      }
      guard verify_client_submitted_journal_restart(record, Some(original))
        is Ok(Some(_)) else {
        return Err(custody_lost)
      }
      Some({
        target: {
          namespace_name: CLIENT_SUBMISSION_RESTART_NAMESPACE,
          key: previous.key,
        },
        expected_revision: Some(original.revision),
        body: original.body,
      })
    }
  }
  let freed_bytes = record.intent.wire_bytes.to_int64()
  guard bytes >= freed_bytes &&
    client_submitted_journal_usage_body(
      total - count - 1,
      bytes - freed_bytes,
      max_records,
    )
    is Ok(next_usage) else {
    return Err(custody_lost)
  }
  Ok(
    Some({
      original: previous,
      freed_bytes,
      counter: {
        target: {
          namespace_name: CLIENT_SUBMISSION_RETIREMENT_NAMESPACE,
          key: "retired",
        },
        expected_revision: retired.map(row => row.revision),
        body: @utf8.encode((count + 1).to_string()),
      },
      usage: {
        target: {
          namespace_name: "client_submitted_intent_usage",
          key: "retained",
        },
        expected_revision: Some(usage.revision),
        body: next_usage,
      },
      archive,
    }),
  )
}

///|
fn[E] client_restart_prior_run_absent(
  reference : ClientSubmissionReferenceRecord,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Bool, E] {
  guard @request_scope.prepare_logical_request_scope(
      reference.epoch.authority_scope_cid,
      reference.request_id,
      256,
    )
    is Ok(scope) else {
    return Err(custody_lost)
  }
  let key = @request_scope.logical_request_scope_cid(scope)
  read("client_runs", key, CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()).map(row => {
    row is None
  })
}

///|
pub fn[E] validate_client_submitted_journal_restart(
  value : ClientSubmittedJournalRestart,
  observed_at : Int64,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Bool, E] {
  guard submission_epoch_validity(
      value.previous.epoch.body,
      observed_at.to_double(),
    )
    is Ok(@request_scope.Expired) else {
    return Ok(false)
  }
  check_unresolved_client_submitted_restart(value, read, custody_lost)
}

///|
/// After the original Host verifies expiry, require absence of both the prior
/// Submission and any linked Run inside the same Write.
pub fn[E] check_unresolved_client_submitted_restart(
  value : ClientSubmittedJournalRestart,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Bool, E] {
  match
    read(
      "client_submitted_intents",
      value.previous.request_id,
      CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
    ) {
    Ok(None) =>
      client_restart_prior_run_absent(value.previous, read, custody_lost)
    Ok(Some(_)) => Ok(false)
    Err(issue) => Err(issue)
  }
}

///|
fn visit_client_submitted_journal_retirement(
  value : ClientSubmittedJournalRetirement,
  write : (String, String, Int64?, Bytes) -> Bool,
  remove : (String, String, Int64, Bytes) -> Bool,
  update_usage~ : Bool,
) -> Bool {
  let { original, counter, usage, archive, .. } = value
  for
    mutation in [
      Some(counter),
      archive,
      if update_usage {
        Some(usage)
      } else {
        None
      },
    ] {
    if mutation is Some(row) &&
      !write(
        row.target.namespace_name,
        row.target.key,
        row.expected_revision,
        row.body,
      ) {
      return false
    }
  }
  remove(
    "client_submitted_intents",
    original.key,
    original.revision,
    original.body,
  )
}

///|
/// Validate the durable tallies and the original restart markers in one
/// startup snapshot. The outer metadata view does not construct saved intent values.
pub fn validate_client_submitted_journal_restart_census(
  max_records : Int32,
  max_retained_bytes : Int64,
  keys : (String, String, Int32) -> FixedArray[String],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, Unit],
  exists : (String, String) -> Result[Bool, Unit],
) -> Bool {
  guard client_node_submission_preparing_point_bounds(max_records)
    is Some((_, issued_bound, usage_bound)) else {
    return false
  }
  let (_, issued_key, usage_key) = client_node_submission_preparing_points()
  guard read(issued_key.namespace_name, issued_key.key, issued_bound)
    is Ok(Some(issued)) &&
    read(usage_key.namespace_name, usage_key.key, usage_bound)
    is Ok(Some(usage)) &&
    read(CLIENT_SUBMISSION_RETIREMENT_NAMESPACE, "retired", issued_bound)
    is Ok(retired_row) &&
    read(CLIENT_SUBMISSION_RESTART_NAMESPACE, "issued", usage_bound)
    is Ok(restart_issued) &&
    client_journal_issuance_count(issued.body, max_records) is Ok(count) &&
    client_submitted_journal_counter(retired_row, "retired", count)
    is Ok(retired) &&
    client_submitted_journal_restart_usage(restart_issued, count, max_records)
    is Ok((restarts, restart_bytes)) &&
    client_submitted_journal_usage(usage, count - retired, max_records)
    is Ok(retained_bytes) &&
    usage.revision == issued.revision &&
    restart_bytes <= max_retained_bytes &&
    retained_bytes <= max_retained_bytes - restart_bytes else {
    return false
  }
  let retire_keys = keys(CLIENT_SUBMISSION_RETIREMENT_NAMESPACE, "", 2)
  if retire_keys.length() != (if retired_row is Some(_) { 1 } else { 0 }) ||
    (retire_keys.length() == 1 && retire_keys[0] != "retired") {
    return false
  }
  let live = count - retired
  let mut after = ""
  let mut seen = 0
  let linked : Map[String, String] = Map([])
  while true {
    let page = keys("client_submitted_intents", after, 16)
    if page.length() == 0 {
      break
    }
    for key in page {
      guard seen < live &&
        key > after &&
        read(
          "client_submitted_intents",
          key,
          CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Ok(Some(submission)) &&
        submission.key == key &&
        open_client_submitted_journal_row(
          submission.body,
          true,
          submission.body.length(),
        ).bind(client_submitted_journal_marker)
        is Ok(marker) else {
        return false
      }
      if marker is Some(cid) {
        if linked.length() >= restarts {
          return false
        }
        linked[key] = cid
      }
      seen += 1
      after = key
    }
  }
  if seen != live {
    return false
  }
  let mut after = ""
  let mut seen = 0
  let mut archived = 0
  let mut link_bytes = 0L
  while true {
    let page = keys(CLIENT_SUBMISSION_RESTART_NAMESPACE, after, 16)
    if page.length() == 0 {
      break
    }
    for key in page {
      if key <= after {
        return false
      }
      after = key
      if key == "issued" {
        continue
      }
      guard seen < restarts &&
        read(
          CLIENT_SUBMISSION_RESTART_NAMESPACE,
          key,
          CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Ok(Some(row)) &&
        row.key == key &&
        row.body.length().to_int64() <= restart_bytes - link_bytes &&
        decode_client_submitted_journal_restart(row.body) is Ok(binding) &&
        binding.fresh.request_id == key &&
        exists("client_submitted_intents", key) is Ok(present) else {
        return false
      }
      match (row.revision, present) {
        (0L, true) if linked.get(key) ==
          Some(client_submitted_journal_restart_cid(row.body)) => ()
        (1L, false) if archived < retired => archived += 1
        _ => return false
      }
      link_bytes += row.body.length().to_int64()
      seen += 1
    }
  }
  seen == restarts &&
  seen - archived == linked.length() &&
  link_bytes == restart_bytes
}

///|
/// Standalone Host maintenance uses the same original retirement transition
/// as a composite restart; the caller lends the actual synchronous Write.
pub fn[E] stage_client_node_submission_retirement(
  clock : ClientNodeSubmissionEpochClock,
  reference : ClientSubmissionReferenceRecord,
  expected_revision : Int64,
  authority : ClientJournalPhysicalRow,
  max_records : Int32,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  write : (String, String, Int64?, Bytes) -> Bool,
  remove : (String, String, Int64, Bytes) -> Bool,
  custody_lost : E,
) -> Result[Bool, E] {
  guard client_submission_epoch_token_wire(clock.epoch) == reference.epoch.wire &&
    client_node_submission_epoch_clock_custody_matches(clock, authority) &&
    client_node_submission_preparing_point_bounds(max_records)
    is Some((_, issued_bound, usage_bound)) else {
    return Err(custody_lost)
  }
  let (authority_key, issued_key, usage_key) = client_node_submission_preparing_points()
  guard read(issued_key.namespace_name, issued_key.key, issued_bound)
    is Ok(Some(issued)) &&
    read(usage_key.namespace_name, usage_key.key, usage_bound)
    is Ok(Some(usage)) &&
    read(CLIENT_SUBMISSION_RETIREMENT_NAMESPACE, "retired", issued_bound)
    is Ok(retired) &&
    usage.revision == issued.revision &&
    issued.revision < 9223372036854775807L else {
    return Err(custody_lost)
  }
  let plan = match
    prepare_client_submitted_journal_retirement(
      reference,
      expected_revision,
      clock.validity,
      issued,
      usage,
      retired,
      max_records,
      read,
      fund,
      custody_lost,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard client_node_submission_epoch_floor_body(clock, authority.revision)
    is Ok(floor) else {
    return Err(custody_lost)
  }
  if floor is Some(body) &&
    !write(
      authority_key.namespace_name,
      authority_key.key,
      Some(authority.revision),
      body,
    ) {
    return Err(custody_lost)
  }
  match plan {
    None => Ok(false)
    Some(plan) =>
      if write(
          issued_key.namespace_name,
          issued_key.key,
          Some(issued.revision),
          issued.body,
        ) &&
        visit_client_submitted_journal_retirement(
          plan,
          write,
          remove,
          update_usage=true,
        ) {
        Ok(true)
      } else {
        Err(custody_lost)
      }
  }
}
