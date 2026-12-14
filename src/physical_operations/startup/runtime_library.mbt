///|
pub fn runtime_http_library_name(platform : String, model : Bool) -> String {
  match (platform, model) {
    ("darwin-arm64", false) => "libcurl.4.dylib"
    ("darwin-arm64", true) => "libcurl-model.4.dylib"
    ("linux-x64-gnu", false) => "libcurl.so.4"
    ("linux-x64-gnu", true) => "libcurl-model.so.4"
    _ => ""
  }
}

///|
pub fn runtime_system_dependency(
  platform : String,
  name : String,
  http : Bool,
) -> Bool {
  match platform {
    "darwin-arm64" =>
      match name {
        "/usr/lib/libSystem.B.dylib" | "/usr/lib/libz.1.dylib" => true
        "/System/Library/Frameworks/LDAP.framework/Versions/A/LDAP"
        | "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation"
        | "/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices"
        | "/System/Library/Frameworks/SystemConfiguration.framework/Versions/A/SystemConfiguration" =>
          http
        _ => false
      }
    "linux-x64-gnu" =>
      match name {
        "libc.so.6"
        | "libm.so.6"
        | "libdl.so.2"
        | "libpthread.so.0"
        | "librt.so.1"
        | "ld-linux-x86-64.so.2" => true
        "libz.so.1" | "libgcc_s.so.1" => http
        _ => false
      }
    _ => false
  }
}
