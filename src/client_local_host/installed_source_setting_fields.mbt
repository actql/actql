///|
/// Structural and bounded value failures stay distinct for the installing caller.
pub(all) suberror InstalledSourceSettingsIssue {
  InvalidInstallation
  InvalidLimits
}

///|
pub fn installed_source_setting(
  object : @decode.ObjectView,
  name : String,
) -> @decode.Cursor raise InstalledSourceSettingsIssue {
  @decode.lookup(object, name).unwrap_or_else(() => raise InvalidInstallation)
}

///|
pub fn installed_source_object(
  object : @decode.ObjectView,
  name : String,
  keys : Array[String],
) -> @decode.ObjectView raise InstalledSourceSettingsIssue {
  @decode.closed_object(installed_source_setting(object, name), keys).unwrap_or_else(() => {
      raise InvalidInstallation
    },
  )
}

///|
pub fn installed_source_integer(
  object : @decode.ObjectView,
  name : String,
  maximum~ : Int64 = 2147483647L,
) -> Int64 raise InstalledSourceSettingsIssue {
  guard @decode.safe_integer(installed_source_setting(object, name))
    is Ok(value) &&
    value >= 0L &&
    value <= maximum else {
    raise InvalidLimits
  }
  value
}

///|
pub fn installed_source_count(
  object : @decode.ObjectView,
  name : String,
) -> Int32 raise InstalledSourceSettingsIssue {
  installed_source_integer(object, name).to_int()
}

///|
pub fn installed_source_bytes(
  object : @decode.ObjectView,
  name : String,
) -> Int64 raise InstalledSourceSettingsIssue {
  installed_source_integer(object, name, maximum=536870912L)
}

///|
pub fn installed_source_text(
  object : @decode.ObjectView,
  name : String,
) -> String raise InstalledSourceSettingsIssue {
  guard @decode.text(installed_source_setting(object, name)) is Ok(value) &&
    !value.is_empty() else {
    raise InvalidInstallation
  }
  value
}

///|
pub fn installed_source_cid(
  object : @decode.ObjectView,
  name : String,
) -> String raise InstalledSourceSettingsIssue {
  let value = installed_source_text(object, name)
  guard @connector.valid_content_cid(value) else { raise InvalidInstallation }
  value
}
