///|
/// Facts supplied only by the trusted Host's existing adoption/current fence.
/// Observed means the original filesystem/settings/transaction checks finished;
/// it is not a caller grant. The row is the actual committed adoption row.
pub(all) enum ClientLocalAdoptionCurrentObservation[Store] {
  NotAdopted
  CommitUnknown
  Observed(
    Store,
    @authorization.AdmittedAccountConfiguration,
    Bytes,
    ClientJournalPhysicalRow,
    (UInt64, UInt64),
  )
}

///|
pub(all) enum ClientLocalAdoptedCurrentIssue[E] {
  Physical(E)
  NotAdopted
  CommitUnknown
  InvalidOriginal
  ForeignStore
  ChangedCurrent
  Scope(ClientLocalAuthorityScopeIssue)
}

///|
/// Read-only original custody and its trusted current port, not a new Owner.
/// The port must retain its original lock, Store and input/workspace loans.
/// No operation here adopts, writes, repairs, submits, dispatches or retries.
pub struct ClientLocalAdoptedHostMaterial[Store, E] {
  store : Store
  account : @authorization.AdmittedAccountConfiguration
  account_original : Bytes
  adoption : ClientJournalPhysicalRow
  adoption_cid : String
  generation : (UInt64, UInt64)
  current : () -> Result[ClientLocalAdoptionCurrentObservation[Store], E]
  mut scope_cache : (String, String, String)?
}

///|
fn client_local_original_adoption(
  row : ClientJournalPhysicalRow,
  generation : (UInt64, UInt64),
) -> Bool {
  let point = client_local_journal_adoption_point()
  if row.key != point.key.key ||
    row.revision != 0L ||
    row.body.length().to_int64() > point.max_body_bytes {
    return false
  }
  let cursor = match
    @source.parse_json_bytes_preserving(row.body, {
      max_input_bytes: 8192,
      max_nodes: 64,
      max_depth: 4,
    }) {
    Err(_) => return false
    Ok(value) =>
      match
        @decode.admit(value, {
          max_nodes: 64,
          max_depth: 4,
          max_string_bytes: 4096,
          max_total_string_bytes: 8192,
        }) {
        Ok(value) => value
        Err(_) => return false
      }
  }
  let keys = [
    "configuration_custody_cid", "device", "inode", "intent_cid", "version",
  ]
  let object = match @decode.closed_object(cursor, keys) {
    Ok(value) => value
    Err(_) => return false
  }
  let fields : Array[String] = []
  for key in keys {
    guard @decode.lookup(object, key) is Some(value) &&
      @decode.text(value) is Ok(text) else {
      return false
    }
    fields.push(text)
  }
  if fields[1] != generation.0.to_string() ||
    fields[2] != generation.1.to_string() ||
    fields[4] != CLIENT_LOCAL_JOURNAL_CUSTODY_VERSION {
    return false
  }
  // These links are existing Owner identities, not new permission identifiers.
  for cid in [fields[0], fields[3]] {
    if cid.length() != 71 || !cid.has_prefix("sha256:") {
      return false
    }
    for index in 7..<cid.length() {
      let code = cid[index]
      if !((code >= '0' && code <= '9') || (code >= 'a' && code <= 'f')) {
        return false
      }
    }
  }
  let writer = @encode.writer(8192, 64, 4) catch { _ => return false }
  try {
    @encode.begin_object(writer)
    for index in 0..<keys.length() {
      @encode.key(writer, keys[index])
      @encode.string_value(writer, fields[index])
    }
    @encode.end_object(writer)
    @utf8.encode(@encode.finish(writer)) == row.body
  } catch {
    _ => false
  }
}

///|
fn[Store, E] client_local_observed_current(
  current : () -> Result[ClientLocalAdoptionCurrentObservation[Store], E],
) -> Result[
  (
    Store,
    @authorization.AdmittedAccountConfiguration,
    Bytes,
    ClientJournalPhysicalRow,
    (UInt64, UInt64),
  ),
  ClientLocalAdoptedCurrentIssue[E],
] {
  match current() {
    Err(issue) => Err(Physical(issue))
    Ok(NotAdopted) => Err(NotAdopted)
    Ok(CommitUnknown) => Err(CommitUnknown)
    Ok(Observed(store, account, account_original, row, generation)) =>
      Ok((store, account, account_original, row, generation))
  }
}

///|
/// Bind already committed, genuine adoption through the trusted original port.
/// The supplier must use the existing Host fence and complete singleton adoption
/// inspection; JSON or a callback shape cannot authenticate a malicious supplier.
pub fn[Store, E] bind_client_local_adopted_host_material(
  store : Store,
  current : () -> Result[ClientLocalAdoptionCurrentObservation[Store], E],
) -> Result[
  ClientLocalAdoptedHostMaterial[Store, E],
  ClientLocalAdoptedCurrentIssue[E],
] {
  bind_client_local_adopted_material(store, current, (row, generation) => {
    if client_local_original_adoption(row, generation) {
      Some("sha256:" + @sha.hex(row.body))
    } else {
      None
    }
  })
}

///|
/// The combined opener already selected the singleton for its physical
/// generation. Keep the physical custody CID used by existing authority.
pub fn[Store, E] bind_client_local_combined_adopted_host_material(
  store : Store,
  current : () -> Result[ClientLocalAdoptionCurrentObservation[Store], E],
  original : (ClientLocalJournalAdoptionSelection, String),
  physical_generation : (UInt64, UInt64),
) -> Result[
  ClientLocalAdoptedHostMaterial[Store, E],
  ClientLocalAdoptedCurrentIssue[E],
] {
  bind_client_local_adopted_material(store, current, (row, generation) => {
    if generation == physical_generation &&
      confirm_client_local_journal_adoption(original.0, Some(row)) {
      Some(original.1)
    } else {
      None
    }
  })
}

///|
fn[Store, E] bind_client_local_adopted_material(
  store : Store,
  current : () -> Result[ClientLocalAdoptionCurrentObservation[Store], E],
  adoption_identity : (ClientJournalPhysicalRow, (UInt64, UInt64)) -> String?,
) -> Result[
  ClientLocalAdoptedHostMaterial[Store, E],
  ClientLocalAdoptedCurrentIssue[E],
] {
  let (observed, account, account_original, row, generation) = match
    client_local_observed_current(current) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !physical_equal(store, observed) {
    return Err(ForeignStore)
  }
  guard adoption_identity(row, generation) is Some(adoption_cid) else {
    return Err(InvalidOriginal)
  }
  // Preserve the actual source bytes as well as the configuration identity.
  // Configuration canonicalization cannot excuse replacement of its original.
  if account_original.length() > 1048576 {
    return Err(InvalidOriginal)
  }
  // Wire admission already validated these exact private original bytes.
  // Do not decode, admit or hash them again merely to bind Host material.
  // Typed Accounts and other spellings retain the existing full check.
  if !account.retains_original_bytes(account_original) {
    let account_wire = @utf8.decode(account_original) catch {
      _ => return Err(InvalidOriginal)
    }
    let original = match
      @authorization.admit_account_configuration_json(account_wire) {
      Ok(value) => value
      Err(_) => return Err(InvalidOriginal)
    }
    if original.configuration_cid() != account.configuration_cid() {
      return Err(InvalidOriginal)
    }
  }
  let material = {
    store,
    account,
    account_original,
    adoption: row,
    adoption_cid,
    generation,
    current,
    scope_cache: None,
  }
  Ok(material)
}

///|
/// Recheck the original port at each operation boundary. Admission validated
/// the immutable adoption and Account once; equality with those originals does
/// not require another parse/canonical-write/hash cycle. The port still owns
/// current file/policy/transaction checks and must refuse closed or stale use.
pub fn[Store, E] client_local_adopted_current_account(
  material : ClientLocalAdoptedHostMaterial[Store, E],
  store : Store,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  ClientLocalAdoptedCurrentIssue[E],
] {
  if !physical_equal(material.store, store) {
    return Err(ForeignStore)
  }
  let (observed, account, account_original, row, generation) = match
    client_local_observed_current(material.current) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !physical_equal(material.store, observed) {
    return Err(ForeignStore)
  }
  if account_original != material.account_original ||
    row.key != material.adoption.key ||
    row.body != material.adoption.body ||
    row.revision != material.adoption.revision ||
    generation != material.generation ||
    account.configuration_cid() != material.account.configuration_cid() {
    return Err(ChangedCurrent)
  }
  Ok(material.account)
}

///|
/// Derive the scope CID from the original adopted Account and custody. Reuse
/// an immutable CID only after this caller's own current observation.
pub fn[Store, E] client_local_adopted_authority_scope_cid(
  material : ClientLocalAdoptedHostMaterial[Store, E],
  store : Store,
  principal : String,
  connection : String,
  retain~ : Bool = true,
) -> Result[String, ClientLocalAdoptedCurrentIssue[E]] {
  let account = match client_local_adopted_current_account(material, store) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if material.scope_cache is Some((cached_principal, cached_connection, cid)) &&
    principal == cached_principal &&
    connection == cached_connection {
    return Ok(cid)
  }
  let body = match
    client_local_authority_scope_body(
      account,
      material.adoption_cid,
      principal,
      connection,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Scope(issue))
  }
  let cid = "sha256:" + @sha.hex(body)
  if retain {
    material.scope_cache = Some((principal, connection, cid))
  }
  Ok(cid)
}

///|
/// Evaluate the existing Account Owner independently of scope/adoption facts.
pub fn[Store, E] client_local_adopted_account_outcome(
  material : ClientLocalAdoptedHostMaterial[Store, E],
  store : Store,
  tuple : @authorization.AccessTuple,
) -> Result[@authorization.AccountOutcome, ClientLocalAdoptedCurrentIssue[E]] {
  let account = match client_local_adopted_current_account(material, store) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Account evaluation is pure; there is no await, callback or mutation between
  // this operation's current observation and its result. Never cache an Allow
  // across an external callback or dispatch boundary.
  Ok(@authorization.evaluate_account(account, tuple))
}

///|
/// Check the second read tuple through the original adopted Account. The
/// caller owns the checked Run, result membership and retained read purpose.
pub fn[Store, E] client_local_adopted_result_read_resource(
  material : ClientLocalAdoptedHostMaterial[Store, E],
  store : Store,
  named_tuple : @authorization.AccessTuple,
  installed_original_result : Bool,
) -> Result[String?, ClientLocalAdoptedCurrentIssue[E]] {
  client_local_adopted_current_account(material, store).map(account => {
    @authorization.local_result_read_authority_resource(
      account, named_tuple, installed_original_result,
    )
  })
}
