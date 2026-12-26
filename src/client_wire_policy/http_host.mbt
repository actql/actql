///|
pub(all) enum InstalledHttpFields {
  Host
  Authorization
}

///|
pub fn InstalledHttpFields::accepts(
  self : Self,
  names : FixedArray[String],
) -> Bool {
  for name in names {
    match (self, name) {
      (
        Host,
        "directory"
        | "workspaceId"
        | "authenticate"
        | "authorization"
        | "resolveSourceSecret"
        | "resolveEffectSecret"
        | "loopbackHttp"
        | "maxRequestBytes"
        | "observation"
        | "verifyRequestValuePolicy"
        | "inferEvidence"
        | "hostCapacityPolicy"
        | "llm"
        | "modelSdkRegistrations",
      ) => continue
      (
        Authorization,
        "principal"
        | "connection"
        | "realization"
        | "currentAccount"
        | "observe"
        | "decide",
      ) => continue
      _ => return false
    }
  }
  true
}

///|
pub fn default_http_request_bytes() -> Int32 {
  65536
}

///|
/// The installed Host must be able to represent the encoded body in a single
/// allocation. Per-request resource admission still precedes allocation.
pub fn accepts_installed_http_request(
  directory : String,
  maximum : Double,
) -> Bool {
  !directory.is_empty() && valid_positive_limit(maximum, 2147483518)
}
