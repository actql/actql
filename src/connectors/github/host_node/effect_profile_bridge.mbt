///|
#external
pub type CommentProfileInput

///|
extern "js" fn CommentProfileInput::has_keys(
  self : Self,
  keys : FixedArray[String],
) -> Bool =
  #|(value, keys) => value !== null && typeof value === 'object' &&
  #|  !Array.isArray(value) && Object.keys(value).sort().join('\0') === keys.join('\0')

///|
extern "js" fn CommentProfileInput::property(self : Self, key : String) -> Self = "(value, key) => value[key]"

///|
extern "js" fn CommentProfileInput::string(self : Self) -> String = "value => typeof value === 'string' ? value : ''"

///|
extern "js" fn CommentProfileInput::array(
  self : Self,
  maximum : Int32,
) -> FixedArray[Self] = "(value, maximum) => Array.isArray(value) && value.length <= maximum ? value : []"

///|
extern "js" fn freeze_profile_field(
  target : String,
  field : String,
  null_behavior : String,
) -> CommentProfileInput = "(target, field, null_behavior) => Object.freeze({target, field, null_behavior})"

///|
extern "js" fn freeze_profile_write(
  resource : String,
  sources : FixedArray[CommentProfileInput],
) -> CommentProfileInput = "(resource, sources) => Object.freeze({resource, sources: Object.freeze(sources)})"

///|
extern "js" fn freeze_profile(
  version : String,
  connector_id : String,
  account_configuration_wire : String,
  site_profile_path : String,
  publication_path : String,
  writes : FixedArray[CommentProfileInput],
) -> CommentProfileInput =
  #|(version, connectorId, accountConfigurationWire, siteProfilePath, publicationPath, writes) =>
  #|  Object.freeze({version, connectorId, accountConfigurationWire, siteProfilePath, publicationPath, writes: Object.freeze(writes)})

///|
extern "js" fn invalid_profile(code : String) -> CommentProfileInput =
  #|code => { throw Object.assign(new Error(code), {code}); }

///|
fn read_profile_field(
  input : CommentProfileInput,
) -> @catalog.CommentProfileField? {
  guard input.has_keys(["field", "null_behavior", "target"]) else {
    return None
  }
  Some({
    target: input.property("target").string(),
    field: input.property("field").string(),
    null_behavior: input.property("null_behavior").string(),
  })
}

///|
fn read_profile_write(
  input : CommentProfileInput,
) -> @catalog.CommentProfileWrite? {
  guard input.has_keys(["resource", "sources"]) else { return None }
  let sources = []
  for
    field in input
    .property("sources")
    .array(@catalog.max_comment_profile_fields) {
    guard read_profile_field(field) is Some(field) else { return None }
    sources.push(field)
  }
  Some({ resource: input.property("resource").string(), sources, })
}

///|
#export_name("installedHttpEffectCheckProfile")
pub fn installed_http_effect_check_profile(
  input : CommentProfileInput,
  is_absolute : (String) -> Bool,
) -> CommentProfileInput {
  let invalid = "InvalidInstalledEffectProfile"
  guard input.has_keys([
    "accountConfigurationWire", "connectorId", "publicationPath", "siteProfilePath",
    "version", "writes",
  ]) else {
    return invalid_profile(invalid)
  }
  let connector_id = input.property("connectorId").string()
  let account = input.property("accountConfigurationWire").string()
  let site = input.property("siteProfilePath").string()
  let publication = input.property("publicationPath").string()
  let version = @catalog.installed_comment_profile_version
  guard input.property("version").string() == version &&
    !connector_id.is_empty() &&
    !account.is_empty() &&
    is_absolute(site) &&
    is_absolute(publication) else {
    return invalid_profile(invalid)
  }
  let writes = []
  for
    input in input.property("writes").array(@catalog.max_comment_profile_writes) {
    guard read_profile_write(input) is Some(write) else {
      return invalid_profile(invalid)
    }
    writes.push(write)
  }
  match @catalog.check_comment_profile_writes(writes) {
    Err(InvalidProfile) => invalid_profile(invalid)
    Err(InvalidText) => invalid_profile("InvalidCanonicalText")
    Ok(_) =>
      freeze_profile(
        version,
        connector_id,
        account,
        site,
        publication,
        FixedArray::from_array(
          writes.map(write => {
            freeze_profile_write(
              write.resource,
              FixedArray::from_array(
                write.sources.map(field => {
                  freeze_profile_field(
                    field.target,
                    field.field,
                    field.null_behavior,
                  )
                }),
              ),
            )
          }),
        ),
      )
  }
}

///|
extern "js" fn effect_identity_parts(
  profile : CommentProfileInput,
  read : (String, CommentProfileInput) -> @js_async.Promise[CommentProfileInput],
) -> @js_async.Promise[FixedArray[CommentProfileInput]] =
  #|async (profile, read) => [
  #|  {...profile, accountConfigurationWire: JSON.parse(profile.accountConfigurationWire)},
  #|  await read(profile.siteProfilePath, {maxBytes: 1024 * 1024}),
  #|  await read(profile.publicationPath, {maxBytes: 1024 * 1024}),
  #|]

///|
#export_name("installedHttpEffectIdentityParts")
pub fn installed_http_effect_identity_parts(
  profile : CommentProfileInput,
  read : (String, CommentProfileInput) -> @js_async.Promise[CommentProfileInput],
) -> @js_async.Promise[FixedArray[CommentProfileInput]] {
  effect_identity_parts(profile, read)
}
