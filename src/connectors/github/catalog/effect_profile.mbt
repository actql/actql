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

///|
pub struct InstalledCommentProfile {
  connector_id : String
  site_path : String
  publication_path : String
  priv writes : Array[CommentProfileWrite]
}

///|
fn original_comment_profile_field(
  cursor : @decode.Cursor,
) -> CommentProfileField? {
  guard @decode.closed_object(cursor, ["target", "field", "null_behavior"])
    is Ok(object) &&
    installed_repository_text(object, "target") is Some(target) &&
    installed_repository_text(object, "field") is Some(field) &&
    installed_repository_text(object, "null_behavior") is Some(null_behavior) else {
    return None
  }
  Some({ target, field, null_behavior, })
}

///|
fn original_comment_profile_write(
  cursor : @decode.Cursor,
) -> CommentProfileWrite? {
  guard @decode.closed_object(cursor, ["resource", "sources"]) is Ok(object) &&
    installed_repository_text(object, "resource") is Some(resource) &&
    @decode.required(object, "sources").bind(@decode.elements) is Ok(elements) &&
    elements.length() <= max_comment_profile_fields else {
    return None
  }
  let sources = []
  for element in elements {
    guard original_comment_profile_field(element) is Some(source) else {
      return None
    }
    sources.push(source)
  }
  Some({ resource, sources, })
}

///|
fn read_comment_profile(cursor : @decode.Cursor) -> InstalledCommentProfile? {
  guard @decode.closed_object(cursor, [
      "version", "connectorId", "accountConfigurationWire", "siteProfilePath", "publicationPath",
      "writes",
    ])
    is Ok(object) &&
    installed_repository_text(object, "version") ==
    Some(installed_comment_profile_version) &&
    installed_repository_text(object, "connectorId") is Some(connector_id) &&
    !connector_id.is_empty() &&
    installed_repository_text(object, "siteProfilePath") is Some(site_path) &&
    installed_repository_text(object, "publicationPath")
    is Some(publication_path) &&
    @decode.required(object, "writes").bind(@decode.elements) is Ok(elements) &&
    elements.length() <= max_comment_profile_writes else {
    return None
  }
  let writes = []
  for element in elements {
    guard original_comment_profile_write(element) is Some(write) else {
      return None
    }
    writes.push(write)
  }
  guard check_comment_profile_writes(writes) is Ok(_) else { return None }
  Some({ connector_id, site_path, publication_path, writes, })
}

///|
/// Match the authored fields against the row mapping of an already checked
/// CREATE contract. Profiles for the same repository can own different Mappings.
pub fn InstalledCommentProfile::owns_create_mapping(
  self : Self,
  resource : String,
  mapping : @decode.Cursor,
) -> Bool {
  guard @decode.lookup_original_field(mapping, "target_ref").bind(value => {
      @decode.text(value).to_option()
    }) ==
    Some("connector://" + self.connector_id + "/" + resource) &&
    @decode.lookup_original_field(mapping, "row_mapping") is Some(row) &&
    @decode.object_length(row) is Some(count) else {
    return false
  }
  self.writes.any(write => {
    if write.resource != resource || write.sources.length() != count {
      return false
    }
    let normalized = normalized_profile_write(write) catch { _ => return false }
    for index in 0..<count {
      guard @decode.field_at(row, index) is Some((target, source)) &&
        installed_repository_field_text(source, "field") is Some(field) &&
        installed_repository_field_text(source, "null_behavior")
        is Some(null_behavior) &&
        normalized.sources.contains({ target, field, null_behavior, }) else {
        return false
      }
    }
    true
  })
}

///|
pub fn admit_installed_comment_originals(
  cursor : @decode.Cursor,
) -> @installed_effect.InstalledHttpEffectOriginals? {
  read_comment_profile(cursor).map(profile => {
    site_path: profile.site_path,
    publication_path: profile.publication_path,
    publication_matches: (site, published) => {
      guard installed_comment_repository(site) is Some((owner, repo)) else {
        return false
      }
      read_installed_repository_publication(
        published,
        site.origin,
        owner,
        repo,
        profile.connector_id,
      )
      is Ok(_)
    },
  })
}

///|
fn installed_comment_repository(
  site : @installed_effect.InstalledHttpEffectCreateSite,
) -> (String, String)? {
  guard site.fields.get("owner").bind(value => @decode.text(value).to_option())
    is Some(owner) &&
    site.fields.get("repo").bind(value => @decode.text(value).to_option())
    is Some(repo) &&
    repository_access_valid(owner, repo) else {
    return None
  }
  Some((owner, repo))
}

///|
pub fn admit_installed_comment_target(
  input : @installed_effect.InstalledHttpEffectTargetInput,
) -> @installed_effect.InstalledHttpEffectTarget? {
  guard installed_comment_repository(input.site) is Some(_) &&
    read_comment_profile(input.profile) is Some(profile) else {
    return None
  }
  Some({
    owns_mapping: mapping => {
      profile.owns_create_mapping(input.resource, mapping)
    },
    read_resource: comment_effect_read_resources(input.resource),
  })
}

///|
fn installed_repository_field_text(
  cursor : @decode.Cursor,
  field : String,
) -> String? {
  @decode.lookup_original_field(cursor, field).bind(value => {
    @decode.text(value).to_option()
  })
}

///|
pub fn installed_comment_declaration(
  profile : @decode.Cursor,
  site : @installed_effect.InstalledHttpEffectCreateSite,
  publication : @decode.Cursor,
  visible : (String) -> Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  (@rows.RowDeclaration, Array[@rows.RowMapping])?,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard read_comment_profile(profile) is Some(profile) &&
    installed_comment_repository(site) is Some((owner, repo)) &&
    read_installed_repository_publication(
      publication,
      site.origin,
      owner,
      repo,
      profile.connector_id,
    )
    is Ok(publication) else {
    return Err(InvalidConfiguration)
  }
  let writes = profile.writes.filter(write => visible(write.resource))
  if writes.is_empty() {
    return Ok(None)
  }
  let declaration = match
    @rows.restore_funded_relation_row_declaration(
      profile.connector_id,
      "github",
      "github/0.1",
      installed_comment_source_views,
      Some(publication.catalog_cid),
      units => {
        guard @execution.preparation_representation_cost(units) is Some(bytes) &&
          fund(bytes, bytes) else {
          return Err(@installed_effect.ConfigurationCapacity)
        }
        Ok(())
      },
      _ => @installed_effect.InvalidConfiguration,
    ) {
    Ok(declaration) => declaration
    Err(issue) => return Err(issue)
  }
  prepare_installed_comment_mappings(declaration, writes)
  .map(mappings => Some((declaration, mappings)))
  .map_err(_ => @installed_effect.InvalidConfiguration)
}

///|
fn prepare_installed_comment_mappings(
  declaration : @rows.RowDeclaration,
  writes : Array[CommentProfileWrite],
) -> Result[Array[@rows.RowMapping], @rows.RowMappingIssue] {
  let mappings = Array(capacity=writes.length())
  for write in writes {
    let sources : Array[@rows.RowMappingSource] = write.sources.map(source => {
      target: source.target,
      field: source.field,
      null_behavior: source.null_behavior,
    })
    match
      @rows.prepare_row_mapping(
        declaration,
        installed_comment_writes,
        write.resource,
        sources,
      ) {
      Ok(mapping) => mappings.push(mapping)
      Err(issue) => return Err(issue)
    }
  }
  Ok(mappings)
}

///|
pub fn publish_installed_comment_mappings(
  profile : @decode.Cursor,
  declaration : @rows.RowDeclaration,
) -> Result[Array[@rows.RowMapping], @rows.RowMappingIssue] {
  guard read_comment_profile(profile) is Some(profile) &&
    profile.connector_id == declaration.connector_id else {
    return Err(InvalidSpecification)
  }
  prepare_installed_comment_mappings(declaration, profile.writes)
}
