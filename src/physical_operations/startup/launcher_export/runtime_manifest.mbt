///|
/// The launcher has already bound the file bytes to its admitted digest.
/// This only checks their bounded descriptor and dependency closure.
#export_name("nativeLocalRuntimeManifestRefusal")
pub fn native_local_runtime_manifest_refusal(
  wire : String,
  source_sha : String,
  platform : String,
) -> String? {
  if wire.length() > 65536 ||
    !@startup.runtime_hex(source_sha, 40) ||
    @startup.runtime_http_library_name(platform, false) == "" {
    return Some("InvalidManifest")
  }
  try {
    let root = @startup.decode_runtime_manifest_envelope(
      @utf8.encode(wire),
      source_sha,
      platform,
    )
    ignore(@startup.native_runtime_manifest_members(root, platform))
    None
  } catch {
    @startup.RuntimeHttpMemberRole => Some("RuntimeHttpMemberRole")
    _ => Some("InvalidManifest")
  }
}
