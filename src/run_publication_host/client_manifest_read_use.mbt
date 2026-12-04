///|
pub(all) enum ClientManifestReadIssue {
  InvalidManifestReadGrant
  InvalidManifestReadAttempt
  ManifestReadUnfunded
  ManifestReadAttemptConflict
  InvalidManifestReadStore
  ManifestReadGrantUseLimit
}

///|
struct ClientManifestReadUse {
  prefix : String
  maximum_uses : Int64
  exact : FixedArray[ClientJournalPhysicalExactRow]
}

///|
/// Select the existing use record and fund both bodies before encoding them.
pub fn prepare_client_manifest_read_use(
  name : String,
  cid : String,
  grant_wire : String,
  attempt_id : String,
  maximum_uses : Int64,
  quote : (String) -> String,
  utf8_extent : (String) -> Int64,
  fund : (Int64) -> Bool,
) -> Result[ClientManifestReadUse, ClientManifestReadIssue] {
  guard name == "manifest_read_grant" &&
    @publication.valid_contract_cid(cid) &&
    maximum_uses >= 1L else {
    return Err(InvalidManifestReadGrant)
  }
  guard !attempt_id.is_empty() && attempt_id.length() <= 256 else {
    return Err(InvalidManifestReadAttempt)
  }
  let prefix = cid + "/"
  let digest = @sha.hex(@utf8.encode(attempt_id))
  let wire = "{\"manifestReadGrantCid\":\"" +
    cid +
    "\",\"attemptId\":" +
    quote(attempt_id) +
    "}"
  guard fund(utf8_extent(wire) + utf8_extent(grant_wire)) else {
    return Err(ManifestReadUnfunded)
  }
  let exact : FixedArray[ClientJournalPhysicalExactRow] = [
    {
      namespace_name: "publication_contract",
      row: { key: cid, revision: 0L, body: @utf8.encode(grant_wire), },
    },
    {
      namespace_name: "manifest_read_grant_use",
      row: { key: prefix + digest, revision: 0L, body: @utf8.encode(wire), },
    },
  ]
  Ok({ prefix, maximum_uses, exact, })
}

///|
pub fn ClientManifestReadUse::observed(
  self : Self,
  matches : (FixedArray[ClientJournalPhysicalExactRow]) -> Bool,
) -> Bool {
  matches(self.exact)
}

///|
pub fn ClientManifestReadUse::stage(
  self : Self,
  observe : (ClientJournalPhysicalReadTarget) -> ClientJournalPhysicalHeader?,
  matches : (FixedArray[ClientJournalPhysicalExactRow]) -> Bool,
  insert : (ClientJournalPhysicalMutation) -> Unit,
) -> Result[Unit, ClientManifestReadIssue] {
  let grant = self.exact[0]
  let usage = self.exact[1]
  let grant_key = { namespace_name: grant.namespace_name, key: grant.row.key, }
  let use_key = { namespace_name: usage.namespace_name, key: usage.row.key, }
  if observe(ReadKey(use_key)) is Some(_) {
    return if self.observed(matches) {
      Ok(())
    } else {
      Err(ManifestReadAttemptConflict)
    }
  }
  let original = observe(ReadKey(grant_key))
  if original is Some(_) && !matches([grant]) {
    return Err(ManifestReadAttemptConflict)
  }
  let mut after = self.prefix
  for used = 0L; ; used = used + 1L {
    guard observe(
        ReadAfter({ namespace_name: use_key.namespace_name, key: after, }),
      )
      is Some(next) &&
      next.key.has_prefix(self.prefix) else {
      break
    }
    guard next.revision == 0L &&
      @publication.valid_digest(next.key[self.prefix.length():].to_owned()) else {
      return Err(InvalidManifestReadStore)
    }
    guard used < self.maximum_uses - 1L else {
      return Err(ManifestReadGrantUseLimit)
    }
    after = next.key
  }
  if original is None {
    insert({ target: grant_key, expected_revision: None, body: grant.row.body, })
  }
  insert({ target: use_key, expected_revision: None, body: usage.row.body, })
  Ok(())
}
