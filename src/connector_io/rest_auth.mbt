///|
pub struct RestAuth {
  name : String
  prefix : String
}

///|
pub fn rest_auth(name : String, prefix : String) -> RestAuth? {
  guard valid_header_name(name) &&
    prefix.length() <= CREDENTIAL_MAX_HEADER_VALUE_BYTES &&
    prefix.iter().all(character => character >= ' ' && character <= '~') else {
    return None
  }
  Some({ name, prefix, })
}

///|
pub fn rest_bearer_auth() -> RestAuth {
  { name: "authorization", prefix: "Bearer ", }
}

///|
pub fn RestAuth::header(self : Self) -> (String, String) {
  (self.name, self.prefix)
}
