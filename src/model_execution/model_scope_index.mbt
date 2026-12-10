///|
pub const MODEL_SCOPE_INDEX_MAX_BYTES : Int32 = MODEL_SCOPE_INDEX_MAX_ITEMS *
  MODEL_SCOPE_INDEX_ITEM_BYTES

///|
const MODEL_SCOPE_INDEX_MAX_ITEMS : Int32 = 100

///|
pub const MODEL_SCOPE_INDEX_CID_BYTES : Int32 = 71

///|
const MODEL_SCOPE_INDEX_ITEM_BYTES : Int32 = MODEL_SCOPE_INDEX_CID_BYTES * 2

///|
pub(all) struct ModelScopeIndexLocation {
  scope_cid : String
  input_cid : String
}

///|
/// The index contains ordered pairs of the scope CID and the encrypted input
/// CID. It gives discovery an address without retaining a second snapshot.
pub fn read_model_scope_index(
  revision : Int64,
  body : Bytes,
) -> Array[ModelScopeIndexLocation]? {
  let size = body.length()
  let count = size / MODEL_SCOPE_INDEX_ITEM_BYTES
  guard size > 0 &&
    size % MODEL_SCOPE_INDEX_ITEM_BYTES == 0 &&
    count <= MODEL_SCOPE_INDEX_MAX_ITEMS &&
    revision == (count - 1).to_int64() else {
    return None
  }
  let wire = @utf8.decode(body) catch { _ => return None }
  guard wire.length() == size else { return None }
  let items = Array(capacity=count)
  let mut previous = ""
  for index in 0..<count {
    let offset = index * MODEL_SCOPE_INDEX_ITEM_BYTES
    let middle = offset + MODEL_SCOPE_INDEX_CID_BYTES
    let scope_cid = wire[offset:middle].to_owned()
    let input_cid = wire[middle:offset + MODEL_SCOPE_INDEX_ITEM_BYTES].to_owned()
    guard @publication.valid_contract_cid(scope_cid) &&
      @publication.valid_contract_cid(input_cid) &&
      previous < scope_cid else {
      return None
    }
    items.push({ scope_cid, input_cid, })
    previous = scope_cid
  }
  Some(items)
}

///|
/// A repeated registration can only attest the same captured input. A new
/// scope adds its location to the same Run index, leaving prior cells intact.
pub fn prepare_model_scope_index_append(
  prior : (Int64, Bytes)?,
  location : ModelScopeIndexLocation,
  fund : (Int64) -> Bool,
) -> Result[Bytes?, ModelCallEntryJournalIssue] {
  guard @publication.valid_contract_cid(location.scope_cid) &&
    @publication.valid_contract_cid(location.input_cid) else {
    return Err(ForeignOriginal)
  }
  let items = match prior {
    Some((revision, body)) =>
      match read_model_scope_index(revision, body) {
        Some(value) => value
        None => return Err(ForeignOriginal)
      }
    None => []
  }
  for known in items {
    if known.scope_cid == location.scope_cid {
      return if known.input_cid == location.input_cid {
        Ok(None)
      } else {
        Err(ForeignOriginal)
      }
    }
  }
  let count = items.length() + 1
  guard count <= MODEL_SCOPE_INDEX_MAX_ITEMS &&
    fund((count * MODEL_SCOPE_INDEX_ITEM_BYTES).to_int64() * 3L + 512L) else {
    return Err(Limit)
  }
  items.push(location)
  items.sort_by((left, right) => left.scope_cid.compare(right.scope_cid))
  let writer = StringBuilder()
  for item in items {
    writer.write_string(item.scope_cid)
    writer.write_string(item.input_cid)
  }
  Ok(Some(@utf8.encode(writer.to_string())))
}
