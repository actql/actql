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

///|
/// Physical adapters take a single snapshot of the initial options and lend
/// the actual callbacks separately. A non-numeric limit reaches
/// this boundary as an invalid number after the ordinary default is applied.
pub(all) struct InstalledHttpHostOpening {
  directory : String
  maximum : Double
  workspaceType : String
  authenticateType : String
  loopbackType : String
}

///|
pub fn InstalledHttpHostOpening::accepts(self : Self) -> Bool {
  accepts_installed_http_request(self.directory, self.maximum) &&
  self.workspaceType == "string" &&
  self.authenticateType == "function" &&
  self.loopbackType == "boolean"
}

///|
/// Project only types from the captured options. The physical current Account
/// and the original authorization checks are supplied by the installed Host.
pub(all) struct InstalledHttpAuthorizationOpening {
  principalType : String
  connectionType : String
  realizationType : String
  currentAccountType : String
  decideType : String
}

///|
pub fn InstalledHttpAuthorizationOpening::accepts(self : Self) -> Bool {
  self.principalType == "string" &&
  self.connectionType == "string" &&
  self.realizationType == "string" &&
  self.currentAccountType == "function" &&
  (self.decideType == "undefined" || self.decideType == "function")
}
