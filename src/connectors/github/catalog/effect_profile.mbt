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
#derive(Eq)
pub(all) struct CommentProfileWrite {
  resource : String
  sources : Array[CommentProfileField]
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
