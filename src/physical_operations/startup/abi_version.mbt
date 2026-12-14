///|
priv struct AbiVersion {
  major : StringView
  minor : StringView
  patch : StringView?
}

///|
fn abi_version_digits(text : StringView) -> Bool {
  !text.is_empty() && text.iter().all(digit => digit >= '0' && digit <= '9')
}

///|
fn abi_version(text : String, ignore_patch : Bool) -> AbiVersion? {
  let parts = text.split(".")
  guard parts.next() is Some(major) && parts.next() is Some(minor) else {
    return None
  }
  if !abi_version_digits(major) || !abi_version_digits(minor) {
    return None
  }
  if ignore_patch {
    return Some({ major, minor, patch: None, })
  }
  let patch = parts.next()
  if parts.next() is Some(_) ||
    (patch is Some(value) && !abi_version_digits(value)) {
    return None
  }
  Some({ major, minor, patch, })
}

///|
pub fn valid_abi_version(text : String) -> Bool {
  abi_version(text, false) is Some(_)
}

///|
pub fn launcher_platform_name(
  os : String,
  arch : String,
  glibc : String,
) -> String {
  match node_files_platform_name(os, arch) {
    Some("darwin-arm64" as name) => name
    Some("linux-x64-gnu" as name) if valid_abi_version(glibc) => name
    _ => ""
  }
}

///|
priv struct AbiVersionNumbers {
  major : Double
  minor : Double
  patch : Double
}

///|
fn AbiVersion::numbers(
  self : AbiVersion,
  decimal : (String) -> Double,
) -> AbiVersionNumbers {
  {
    major: decimal(self.major.to_owned()),
    minor: decimal(self.minor.to_owned()),
    patch: self.patch.map(part => decimal(part.to_owned())).unwrap_or(0.0),
  }
}

///|
fn abi_version_at_least(
  actual : AbiVersionNumbers,
  required : AbiVersionNumbers,
) -> Bool {
  let major = actual.major - required.major
  if major != 0.0 {
    return !(major < 0.0)
  }
  let minor = actual.minor - required.minor
  if minor != 0.0 {
    return !(minor < 0.0)
  }
  !(actual.patch - required.patch < 0.0)
}

///|
pub fn first_unsupported_library_abi(
  actual : String,
  library_count : Int32,
  required_at : (Int32) -> String,
  decimal : (String) -> Double,
) -> Int32 {
  let observed = abi_version(actual, false).map(version => {
    version.numbers(decimal)
  })
  for index in 0..<library_count {
    let required = abi_version(required_at(index), false)
    if !(observed is Some(current) &&
      required is Some(minimum) &&
      abi_version_at_least(current, minimum.numbers(decimal))) {
      return index
    }
  }
  -1
}

///|
pub fn library_abi_key(platform : String) -> String {
  if platform == "darwin-arm64" {
    "minimumMacOS"
  } else {
    "minimumGlibc"
  }
}

///|
pub fn installed_executable_abi_available(
  platform : String,
  actual : String,
  required : String,
  decimal : (String) -> Double,
) -> Bool {
  if platform == "darwin-arm64" {
    return first_unsupported_library_abi(actual, 1, _ => required, decimal) ==
      -1
  }
  guard platform == "linux-x64-gnu" &&
    abi_version(actual, true) is Some(observed) &&
    abi_version(required, false) is Some(minimum) &&
    minimum.patch is None else {
    return false
  }
  let major = decimal(observed.major.to_owned())
  let minimum_major = decimal(minimum.major.to_owned())
  !(major < minimum_major ||
  (
    major == minimum_major &&
    decimal(observed.minor.to_owned()) < decimal(minimum.minor.to_owned())
  ))
}
