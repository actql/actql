///|
/// A missing row and a failure to observe the Journal have different public
/// meanings. The lookup caller owns authorization and the physical read.
pub(all) enum ClientRequestLookupObservation[Record] {
  StoreUnavailable
  NotFound
  Found(Record)
}

///|
pub fn[Record] observe_client_request_lookup(
  read_succeeded : Bool,
  record : Record?,
) -> ClientRequestLookupObservation[Record] {
  if !read_succeeded {
    return StoreUnavailable
  }
  match record {
    None => NotFound
    Some(original) => Found(original)
  }
}

///|
pub fn client_request_lookup_label_valid(value : String) -> Bool {
  value.length() > 0 &&
  value.length() <= 256 &&
  value.iter().all(character => character >= '\u{20}' && character != '\u{7f}')
}
