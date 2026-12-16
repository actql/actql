///|
/// The existing Result staging record binds a generation to one Run and
/// publication attempt. A decoded record does not authorize filesystem work.
pub struct PublicationResultStagingRecord {
  run : String
  attempt : String
  generation : String
  index_key : String
  max_bytes : Int64
}

///|
pub const PUBLICATION_RESULT_STAGING_NAMESPACE : String = "publication_result_staging"

///|
pub fn PublicationResultStagingRecord::prepare(
  run : String,
  attempt : String,
  generation : String,
  index_key : String,
  max_bytes : Int64,
) -> Result[Self, PublicationPayloadIssue] {
  guard valid_sha256_cid(run) &&
    valid_sha256_cid(attempt) &&
    valid_sha256_cid(generation) &&
    index_key.length() == 64 &&
    valid_sha256_cid("sha256:" + index_key) &&
    max_bytes > 0L else {
    return Err(StateCollision)
  }
  Ok({ run, attempt, generation, index_key, max_bytes, })
}

///|
pub fn PublicationResultStagingRecord::directory(self : Self) -> String {
  "alloc-" + self.generation[7:].to_owned() + "-1"
}

///|
pub fn PublicationResultStagingRecord::reservation(self : Self) -> String {
  "stage-" + self.generation[7:].to_owned()
}

///|
/// Admit the existing allocation body for this exact stage before a payload
/// request exists. The encoded ownership, if present, still needs a lock and
/// a matching physical directory before it authorizes reclamation.
pub fn PublicationResultStagingRecord::allocation_ownership(
  self : Self,
  body : Bytes,
) -> Result[PublicationPayloadOwnership?, PublicationPayloadIssue] {
  let name = self.directory()
  let prefix = name[:name.length() - 1].to_owned()
  guard admit_publication_payload_allocation_with_prefix(prefix, body)
    is Ok(value) &&
    value.name == name &&
    encode_publication_payload_allocation(name, value.ownership) == body else {
    return Err(StateCollision)
  }
  Ok(value.ownership)
}

///|
/// Size the existing reservation before appending to the private writer.
/// `available` includes this reservation and excludes other Store occupants.
pub fn PublicationResultStagingRecord::reserve_append(
  self : Self,
  previous : Int64,
  needed : Int64,
  available : Int64,
) -> Int64? {
  guard previous >= 0L &&
    previous <= needed &&
    needed <= self.max_bytes &&
    needed <= available else {
    return None
  }
  // Limit the doubling before adding, including at the Int64 ceiling.
  let doubled = previous + Int64::min(previous, self.max_bytes - previous)
  Some(Int64::min(available, Int64::max(needed, doubled)))
}

///|
pub fn PublicationResultStagingRecord::matches_payload(
  self : Self,
  request : PublicationPayloadRequest,
) -> Bool {
  self.generation == publication_payload_material_identity(request) &&
  self.attempt == publication_payload_request_attempt(request) &&
  publication_payload_request_max_bytes(request) <= self.max_bytes
}

///|
fn PublicationResultStagingRecord::pending_wire(self : Self) -> String {
  self.run +
  "|" +
  self.attempt +
  "|" +
  self.index_key +
  "|" +
  self.max_bytes.to_string() +
  "|" +
  self.directory() +
  "/" +
  PUBLICATION_PAYLOAD_ALLOCATION_FILE
}

///|
pub fn PublicationResultStagingRecord::encode(self : Self) -> Bytes {
  @utf8.encode(self.pending_wire())
}

///|
pub fn PublicationResultStagingRecord::encode_committed(
  self : Self,
  index_cid : String,
  object_name : String,
  size : Int64,
  physical_digest : String,
) -> Bytes {
  @utf8.encode(
    self.pending_wire() +
    "|" +
    index_cid +
    "|" +
    object_name +
    "|" +
    size.to_string() +
    "|" +
    physical_digest,
  )
}

///|
/// The committed suffix is checked against the published index and physical
/// original during recovery. Admission here checks the original prefix.
pub fn PublicationResultStagingRecord::decode(
  generation : String,
  revision : Int64,
  body : Bytes,
) -> Result[Self, PublicationPayloadIssue] {
  let wire = @utf8.decode_lossy(body)
  let fields = wire.split("|").collect()
  guard (revision == 0L && fields.length() == 5) ||
    (revision == 1L && fields.length() == 9) else {
    return Err(StateCollision)
  }
  let ceiling = fields[3].to_owned()
  guard @scalar.read_decimal_int64(ceiling) is Ok(max_bytes) else {
    return Err(StateCollision)
  }
  guard PublicationResultStagingRecord::prepare(
      fields[0].to_owned(),
      fields[1].to_owned(),
      generation,
      fields[2].to_owned(),
      max_bytes,
    )
    is Ok(record) else {
    return Err(StateCollision)
  }
  if revision == 0L {
    guard record.encode() == body else { return Err(StateCollision) }
  } else {
    let prefix = StringBuilder()
    for index in 0..<5 {
      if index > 0 {
        prefix.write_char('|')
      }
      prefix.write_string(fields[index].to_owned())
    }
    guard prefix.to_string() == record.pending_wire() else {
      return Err(StateCollision)
    }
  }
  Ok(record)
}
