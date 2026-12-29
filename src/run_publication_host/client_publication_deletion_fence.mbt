///|
/// Coordinate selected from the admitted Publication Request. Both the
/// deletion writer and delivery reader use the same physical key and body.
struct LocalSDKDeliveryDeletionFence {
  target : ClientJournalPhysicalKey
  run_cid : String
}

///|
#derive(Eq, Debug)
pub(all) enum LocalSDKDeliveryDeletionObservation {
  Absent
  Started
  Retired
}

///|
pub(all) enum LocalSDKDeliveryDeletionIssue[E] {
  Store(E)
  ChangedOriginal
}

///|
pub fn local_sdk_delivery_deletion_fence_coordinates(
  namespace_id : String,
  authority_scope_cid : String,
  run_cid : String,
) -> Result[
  LocalSDKDeliveryDeletionFence,
  @publication.PublicationPublisherIssue,
] {
  let key = match
    @publication.publication_index_scope_storage_key(
      namespace_id, authority_scope_cid, run_cid, 65536, 4096, 64,
    ) {
    Ok(key) => key
    Err(_) =>
      return Err(@publication.PublicationPublisherIssue::ReferenceMismatch)
  }
  Ok({ target: { namespace_name: "metadata_deletion_fences", key, }, run_cid, })
}

///|
pub fn LocalSDKDeliveryDeletionFence::target(
  self : Self,
) -> ClientJournalPhysicalKey {
  self.target
}

///|
/// Canonical storage bytes for the already existing key, Run CID and retired
/// fact. Both identities are admitted ASCII; the entire body is bounded.
pub fn LocalSDKDeliveryDeletionFence::body(
  self : Self,
  retired : Bool,
) -> Bytes {
  @utf8.encode(
    "{\"metadata_key\":\"" +
    self.target.key +
    "\",\"retired\":" +
    (if retired { "1" } else { "0" }) +
    ",\"run_cid\":\"" +
    self.run_cid +
    "\"}",
  )
}

///|
/// Called inside the original Store Read that selects the delivery metadata,
/// after current Result read authorization. Failure, authenticated absence,
/// and an exact deletion declaration have separate outcomes. Both admitted
/// marker states stop delivery before any saved receipt or payload is exposed.
pub fn[E] LocalSDKDeliveryDeletionFence::observe(
  self : Self,
  read : (ClientJournalPhysicalKey, Int32) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  current : () -> Result[Unit, E],
) -> Result[
  LocalSDKDeliveryDeletionObservation,
  LocalSDKDeliveryDeletionIssue[E],
] {
  match current() {
    Err(issue) => return Err(Store(issue))
    Ok(_) => ()
  }
  let starting = self.body(false)
  let observed : LocalSDKDeliveryDeletionObservation = match
    read(self.target, starting.length()) {
    Err(issue) => return Err(Store(issue))
    Ok(None) => Absent
    Ok(Some(row)) => {
      if row.key != self.target.key {
        return Err(ChangedOriginal)
      }
      if row.revision == 0L && row.body == starting {
        Started
      } else if row.revision == 1L && row.body == self.body(true) {
        Retired
      } else {
        return Err(ChangedOriginal)
      }
    }
  }
  current().map(_ => observed).map_err(issue => Store(issue))
}

///|
/// Require availability inside the authorized operation's original Store
/// scope. An admitted deletion and an invalid marker both refuse delivery.
pub fn[E] LocalSDKDeliveryDeletionFence::require_available(
  self : Self,
  read : (ClientJournalPhysicalKey, Int32) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  current : () -> Result[Unit, E],
  unavailable : E,
  changed : E,
  retired~ : E? = None,
) -> Result[Unit, E] {
  match self.observe(read, current) {
    Ok(Absent) => Ok(())
    Ok(Started) => Err(unavailable)
    Ok(Retired) => Err(retired.unwrap_or(unavailable))
    Err(ChangedOriginal) => Err(changed)
    Err(Store(issue)) => Err(issue)
  }
}

///|
/// An absence belongs to a returned Read of this exact physical Store. A
/// Write may borrow the matching absence without lending another Read fact.
pub fn[E] LocalSDKDeliveryDeletionFence::require_available_with_original_read(
  self : Self,
  read : (ClientJournalPhysicalKey, Int32) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  current : () -> Result[Unit, E],
  unavailable : E,
  changed : E,
  active~ : (Int64, ClientJournalOriginalDataStamp, Int64)? = None,
  predecessor~ : (Int64, ClientJournalOriginalDataStamp, Int64)? = None,
  prior~ : ClientJournalReadPoint? = None,
) -> Result[ClientJournalReadPoint?, E] {
  let entered = match active {
    Some(read) => Some(read)
    None => predecessor
  }
  let reused = if entered is Some((reader, stamp, returned)) &&
    prior is Some(point) {
    let observed : Result[ClientJournalPointFactLookup, E] = point.lookup(
      stamp,
      reader,
      returned,
      self.target,
      _ => Ok(()),
    )
    observed is Ok(PointObserved(None))
  } else {
    false
  }
  self
  .require_available(
    (key, limit) => if reused { Ok(None) } else { read(key, limit) },
    current,
    unavailable,
    changed,
  )
  .map(_ => {
    match active {
      Some((reader, stamp, _)) => {
        let absent : Result[ClientJournalPhysicalRow?, E] = Ok(None)
        retain_client_journal_read_point(
          stamp,
          reader,
          ReadKey(self.target),
          absent,
        )
      }
      None => if reused { prior } else { None }
    }
  })
}
