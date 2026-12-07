///|
pub let installed_comment_profile_version : String = "actql-installed-github-effect/0.1"

///|
pub let max_comment_profile_writes : Int32 = 16

///|
pub let max_comment_profile_fields : Int32 = 16

///|
#derive(Eq)
pub(all) struct CommentProfileField {
  target : String
  field : String
  null_behavior : String
}

///|
pub fn CommentProfileField::field_names() -> Array[String] {
  ["field", "null_behavior", "target"]
}

///|
#derive(Eq)
pub(all) struct CommentProfileWrite {
  resource : String
  sources : Array[CommentProfileField]
}

///|
pub fn CommentProfileWrite::field_names() -> Array[String] {
  ["resource", "sources"]
}

///|
#derive(Eq, Debug)
pub(all) enum CommentProfileIssue {
  InvalidProfile
  InvalidText
}

///|
fn normalize_profile_text(
  value : String,
) -> String raise CommentProfileTextFailure {
  match @text.normalize_nfc(value) {
    Ok(normalized) => normalized
    Err(_) => raise InvalidText
  }
}

///|
priv suberror CommentProfileTextFailure {
  InvalidText
}

///|
fn normalized_profile_write(
  write : CommentProfileWrite,
) -> CommentProfileWrite raise CommentProfileTextFailure {
  {
    resource: normalize_profile_text(write.resource),
    sources: write.sources.map(source => {
      target: normalize_profile_text(source.target),
      field: normalize_profile_text(source.field),
      null_behavior: normalize_profile_text(source.null_behavior),
    }),
  }
}

///|
/// Validate the installed comment mapping declaration without changing the
/// original strings or ordering handed to the mapping constructor.
pub fn check_comment_profile_writes(
  writes : Array[CommentProfileWrite],
) -> Result[Unit, CommentProfileIssue] {
  if writes.is_empty() || writes.length() > max_comment_profile_writes {
    return Err(InvalidProfile)
  }
  for write in writes {
    if write.resource.is_empty() ||
      write.sources.is_empty() ||
      write.sources.length() > max_comment_profile_fields {
      return Err(InvalidProfile)
    }
    for source in write.sources {
      if source.target.is_empty() ||
        source.field.is_empty() ||
        source.null_behavior.is_empty() {
        return Err(InvalidProfile)
      }
    }
  }
  let normalized = try writes.map(normalized_profile_write) catch {
    _ => return Err(InvalidText)
  } noraise {
    normalized => normalized
  }
  for index, write in normalized {
    if normalized[:index].contains(write) {
      return Err(InvalidProfile)
    }
  }
  Ok(())
}

///|
pub(all) struct CommentEffectProfile {
  version : String
  connector_id : String
  account_configuration_wire : String
  site_profile_path : String
  publication_path : String
  writes : Array[CommentProfileWrite]
}

///|
pub fn CommentEffectProfile::field_names() -> Array[String] {
  [
    "accountConfigurationWire", "connectorId", "publicationPath", "siteProfilePath",
    "version", "writes",
  ]
}

///|
/// Both hosts ask their own path implementation about the original path.
/// Reject the header before traversing any mapping entries.
pub fn valid_comment_profile_header(
  version : String,
  connector_id : String,
  account_configuration_wire : String,
  site_profile_path : String,
  publication_path : String,
  is_absolute : (String) -> Bool,
) -> Bool {
  version == installed_comment_profile_version &&
  !connector_id.is_empty() &&
  !account_configuration_wire.is_empty() &&
  !site_profile_path.is_empty() &&
  !publication_path.is_empty() &&
  is_absolute(site_profile_path) &&
  is_absolute(publication_path)
}

///|
fn comment_profile_string(
  record : @decode.ObjectView,
  name : String,
) -> String? {
  @decode.required(record, name).bind(@decode.text).to_option()
}

///|
/// Check the declared count before constructing a detached cursor array or any
/// mapping values. The enclosing Host already holds the bounded original.
fn[T] read_comment_profile_array(
  record : @decode.ObjectView,
  name : String,
  maximum : Int32,
  element : (@decode.Cursor) -> T?,
) -> Array[T]? {
  guard @decode.lookup(record, name) is Some(cursor) &&
    @decode.array_length(cursor) is Some(count) &&
    count > 0 &&
    count <= maximum else {
    return None
  }
  let values = []
  for index in 0..<count {
    guard @decode.element_at(cursor, index).bind(element) is Some(value) else {
      return None
    }
    values.push(value)
  }
  Some(values)
}

///|
fn read_comment_profile_field(cursor : @decode.Cursor) -> CommentProfileField? {
  let names = CommentProfileField::field_names()
  guard @decode.object_length(cursor) == Some(names.length()) &&
    @decode.closed_object(cursor, names) is Ok(record) &&
    comment_profile_string(record, "field") is Some(field) &&
    comment_profile_string(record, "null_behavior") is Some(null_behavior) &&
    comment_profile_string(record, "target") is Some(target) else {
    return None
  }
  Some({ target, field, null_behavior, })
}

///|
fn read_comment_profile_write(cursor : @decode.Cursor) -> CommentProfileWrite? {
  let names = CommentProfileWrite::field_names()
  guard @decode.object_length(cursor) == Some(names.length()) &&
    @decode.closed_object(cursor, names) is Ok(record) &&
    comment_profile_string(record, "resource") is Some(resource) &&
    read_comment_profile_array(
      record, "sources", max_comment_profile_fields, read_comment_profile_field,
    )
    is Some(sources) else {
    return None
  }
  Some({ resource, sources, })
}

///|
/// Decode the already bounded installer input without rewriting the spelling or
/// order of the mapping. This is profile data only, before opening a Site.
pub fn admit_comment_effect_profile(
  cursor : @decode.Cursor,
  is_absolute : (String) -> Bool,
) -> Result[CommentEffectProfile, CommentProfileIssue] {
  let names = CommentEffectProfile::field_names()
  guard @decode.object_length(cursor) == Some(names.length()) &&
    @decode.closed_object(cursor, names) is Ok(record) &&
    comment_profile_string(record, "version") is Some(version) &&
    comment_profile_string(record, "connectorId") is Some(connector_id) &&
    comment_profile_string(record, "accountConfigurationWire")
    is Some(account_configuration_wire) &&
    comment_profile_string(record, "siteProfilePath") is Some(site_profile_path) &&
    comment_profile_string(record, "publicationPath") is Some(publication_path) &&
    valid_comment_profile_header(
      version, connector_id, account_configuration_wire, site_profile_path, publication_path,
      is_absolute,
    ) &&
    read_comment_profile_array(
      record, "writes", max_comment_profile_writes, read_comment_profile_write,
    )
    is Some(writes) else {
    return Err(InvalidProfile)
  }
  check_comment_profile_writes(writes).map(_ => {
    version,
    connector_id,
    account_configuration_wire,
    site_profile_path,
    publication_path,
    writes,
  })
}
