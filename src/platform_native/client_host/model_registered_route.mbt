///|
/// Only DATA from the verified adapter and the frozen installation crosses
/// this boundary. A binding is a reference, never a resolved credential.
#derive(Eq)
pub(all) enum RegisteredSdkOptionValue {
  Flag(Bool)
  Number(Double)
  Text(String)
  Unsupported
}

///|
pub(all) struct RegisteredSdkOption {
  value : RegisteredSdkOptionValue
  count : Double
  allowed : (Int32) -> RegisteredSdkOptionValue
}

///|
pub(all) struct RegisteredSdkRouteBinding {
  reference : String
  header : String
  declared_reference : String
  declared_header : String
  declared_endpoint : String
}

///|
pub(all) enum RegisteredSdkRouteIssue {
  InvalidRoute
  UnsupportedOption
  CredentialMismatch
}

///|
fn registered_sdk_option_name(name : String, allow_dash~ : Bool) -> Bool {
  guard name.length() > 0 && name.length() <= 64 else { return false }
  for i in 0..<name.length() {
    let c = name.code_unit_at(i).to_int()
    let letter = (65 <= c && c <= 90) || (97 <= c && c <= 122)
    guard letter ||
      (i > 0 && (c == 95 || (allow_dash && c == 45) || (48 <= c && c <= 57))) else {
      return false
    }
  }
  true
}

///|
fn RegisteredSdkOption::accepted(self : Self) -> Bool {
  guard self.count >= 1.0 && self.count <= 32.0 else { return false }
  match self.value {
    Unsupported => return false
    Number(n) => {
      guard n >= -9007199254740991.0 &&
        n <= 9007199254740991.0 &&
        n.trunc() == n &&
        !(n == 0.0 && 1.0 / n < 0.0) else {
        return false
      }
    }
    Text(s) => if s.length() > 256 { return false }
    Flag(_) => ()
  }
  for i in 0..<self.count.to_int() {
    if (self.allowed)(i) == self.value {
      return true
    }
  }
  false
}

///|
pub fn validate_registered_sdk_route(
  sdk_provider : String,
  model_id : String,
  api_mode : String,
  endpoint : String,
  option_namespace : String,
  count : Int32,
  key : (Int32) -> String,
  option : (Int32) -> RegisteredSdkOption,
  binding : () -> RegisteredSdkRouteBinding?,
) -> Result[Unit, RegisteredSdkRouteIssue] {
  guard sdk_provider.length() > 0 &&
    sdk_provider.length() <= 256 &&
    model_id.length() > 0 &&
    model_id.length() <= 256 &&
    api_mode.length() > 0 &&
    api_mode.length() <= 256 &&
    endpoint.length() <= 2048 &&
    registered_sdk_option_name(option_namespace, allow_dash=true) &&
    count >= 0 &&
    count <= 32 else {
    return Err(InvalidRoute)
  }
  for i in 0..<count {
    guard registered_sdk_option_name(key(i), allow_dash=false) else {
      return Err(InvalidRoute)
    }
    guard option(i).accepted() else { return Err(UnsupportedOption) }
  }
  if binding() is Some(pair) {
    guard pair.reference == pair.declared_reference &&
      pair.header == pair.declared_header &&
      endpoint == pair.declared_endpoint else {
      return Err(CredentialMismatch)
    }
  }
  Ok(())
}
