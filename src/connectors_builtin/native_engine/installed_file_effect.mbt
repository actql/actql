///|
/// The admitted File Source registration and revision select the data codec
/// for all its writable mappings. The HTTP operation table is independent.
pub fn registered_file_effect_codec(
  registration : String,
  revision : String,
) -> @installed_effect.InstalledFileEffectCodec? {
  let codec = @file_effect.file_effect_codec
  guard registration == codec.registration && revision == codec.revision else {
    return None
  }
  Some(codec)
}
