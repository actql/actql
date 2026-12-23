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
/// Admit the authored mapping and check the exact current Account original.
/// The caller still owns selecting and checking the two configuration paths.
pub fn read_installed_comment_profile(
  cursor : @decode.Cursor,
  current_account : Bytes,
) -> InstalledCommentProfile? {
  guard @decode.closed_object(cursor, [
      "version", "connectorId", "accountConfigurationWire", "siteProfilePath", "publicationPath",
      "writes",
    ])
    is Ok(object) &&
    installed_repository_text(object, "version") ==
    Some(installed_comment_profile_version) &&
    installed_repository_text(object, "connectorId") is Some(connector_id) &&
    !connector_id.is_empty() &&
    installed_repository_text(object, "accountConfigurationWire")
    is Some(account) &&
    !account.is_empty() &&
    @utf8.encode(account) == current_account &&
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
fn selected_installed_comment_site(
  profile : @decode.Cursor,
  site : @decode.Cursor,
  account : Bytes,
) -> (InstalledSiteIdentity, InstalledCommentProfile)? {
  guard read_installed_site(
      site,
      origin => @credential.valid_origin(origin) && !origin.contains("\\"),
      path => path.has_prefix("/"),
    )
    is Ok(site) &&
    read_installed_comment_profile(profile, account) is Some(profile) else {
    return None
  }
  Some((site, profile))
}

///|
pub fn admit_installed_comment_originals(
  cursor : @decode.Cursor,
  account : Bytes,
) -> @connector.InstalledHttpEffectOriginals? {
  read_installed_comment_profile(cursor, account).map(profile => {
    site_path: profile.site_path,
    publication_path: profile.publication_path,
    credential_authority: (site, published) => {
      guard read_installed_site(
          site,
          origin => @credential.valid_origin(origin) && !origin.contains("\\"),
          path => path.has_prefix("/"),
        )
        is Ok(identity) &&
        read_installed_repository_publication(
          published,
          identity.origin,
          identity.owner,
          identity.repo,
          profile.connector_id,
        )
        is Ok(_) else {
        return None
      }
      Some(identity.authority)
    },
  })
}

///|
pub fn admit_installed_comment_target(
  input : @connector.InstalledHttpEffectTargetInput,
) -> @connector.InstalledHttpEffectTarget? {
  guard selected_installed_comment_site(
      input.profile,
      input.site,
      input.account,
    )
    is Some((site, profile)) &&
    site.authority == input.authority &&
    site.connection == input.connection &&
    site.origin == input.origin else {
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
let installed_comment_source_views : String =
  #|{"views":[{"resource":"issues","resource_kind":"issue","schema_wire":"{\"assignees\":{\"items\":{\"nullable\":false,\"type\":\"string\"},\"nullable\":false,\"type\":\"array\"},\"author\":{\"nullable\":true,\"type\":\"string\"},\"body\":{\"nullable\":true,\"type\":\"string\"},\"closed_at\":{\"nullable\":true,\"type\":\"timestamp\"},\"comments\":{\"nullable\":false,\"type\":\"int64\"},\"created_at\":{\"nullable\":false,\"type\":\"timestamp\"},\"labels\":{\"items\":{\"nullable\":false,\"type\":\"string\"},\"nullable\":false,\"type\":\"array\"},\"milestone\":{\"nullable\":true,\"type\":\"string\"},\"node_id\":{\"nullable\":false,\"type\":\"string\"},\"number\":{\"nullable\":false,\"type\":\"int64\"},\"state\":{\"nullable\":false,\"type\":\"string\"},\"state_reason\":{\"nullable\":true,\"type\":\"string\"},\"title\":{\"nullable\":false,\"type\":\"string\"},\"updated_at\":{\"nullable\":false,\"type\":\"timestamp\"},\"url\":{\"nullable\":false,\"type\":\"string\"}}","schema_cid":"sha256:bbce51eb615b419c132df425237ba0f49098a26d571f076f197ce4a7d1bbc305","facts_wire":"{\"relation_keys\":{\"candidate_keys\":[[\"number\"]]}}"},{"resource":"pull_requests","resource_kind":"pull_request","schema_wire":"{\"assignees\":{\"items\":{\"nullable\":false,\"type\":\"string\"},\"nullable\":false,\"type\":\"array\"},\"author\":{\"nullable\":true,\"type\":\"string\"},\"base\":{\"nullable\":false,\"type\":\"string\"},\"body\":{\"nullable\":true,\"type\":\"string\"},\"closed_at\":{\"nullable\":true,\"type\":\"timestamp\"},\"comments\":{\"nullable\":false,\"type\":\"int64\"},\"created_at\":{\"nullable\":false,\"type\":\"timestamp\"},\"draft\":{\"nullable\":false,\"type\":\"boolean\"},\"head\":{\"nullable\":false,\"type\":\"string\"},\"labels\":{\"items\":{\"nullable\":false,\"type\":\"string\"},\"nullable\":false,\"type\":\"array\"},\"mergeable\":{\"nullable\":true,\"type\":\"boolean\"},\"merged_at\":{\"nullable\":true,\"type\":\"timestamp\"},\"merged_by\":{\"nullable\":true,\"type\":\"string\"},\"milestone\":{\"nullable\":true,\"type\":\"string\"},\"node_id\":{\"nullable\":false,\"type\":\"string\"},\"number\":{\"nullable\":false,\"type\":\"int64\"},\"review_decision\":{\"nullable\":true,\"type\":\"string\"},\"state\":{\"nullable\":false,\"type\":\"string\"},\"state_reason\":{\"nullable\":true,\"type\":\"string\"},\"title\":{\"nullable\":false,\"type\":\"string\"},\"updated_at\":{\"nullable\":false,\"type\":\"timestamp\"},\"url\":{\"nullable\":false,\"type\":\"string\"}}","schema_cid":"sha256:afb9da49bcc595d03f19bffd27337770220bfd52e23f74ab0067afd51fcefb58","facts_wire":"{\"relation_keys\":{\"candidate_keys\":[[\"number\"]]}}"},{"resource":"issue_comments","resource_kind":"issue_comment","schema_wire":"{\"author\":{\"nullable\":true,\"type\":\"string\"},\"body\":{\"nullable\":false,\"type\":\"string\"},\"created_at\":{\"nullable\":false,\"type\":\"timestamp\"},\"id\":{\"nullable\":false,\"type\":\"int64\"},\"subject_number\":{\"nullable\":false,\"type\":\"int64\"},\"updated_at\":{\"nullable\":false,\"type\":\"timestamp\"}}","schema_cid":"sha256:c4f1cc24e379c13a82087f4c637dfd6abd8fe0ba5ac153f0fa626e805f1c38ce","facts_wire":"{\"relation_keys\":{\"candidate_keys\":[[\"id\"]]}}"}]}

///|
let installed_comment_writes : String =
  #|{"writes":[{"resource":"issue_comments","resource_kind":"issue_comment","primary_identity":"id","fields":[{"name":"id","type":"string","nullable":false},{"name":"subject_id","type":"string","nullable":false},{"name":"body","type":"string","nullable":false}],"create":{"fields":["subject_id","body"],"required":["subject_id","body"],"permission":"github:issues:comment:create","approval":"required"}}]}

///|
pub fn installed_comment_declaration(
  profile : @decode.Cursor,
  site : @decode.Cursor,
  publication : @decode.Cursor,
  account : Bytes,
  visible : (String, String) -> Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  (@rows.RowDeclaration, Array[@rows.RowMapping])?,
  @connector.InstalledHttpEffectDeclarationIssue,
] {
  guard selected_installed_comment_site(profile, site, account)
    is Some((site, profile)) &&
    read_installed_repository_publication(
      publication,
      site.origin,
      site.owner,
      site.repo,
      profile.connector_id,
    )
    is Ok(publication) else {
    return Err(InvalidConfiguration)
  }
  let writes = profile.writes.filter(write => {
    visible(site.connection, write.resource)
  })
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
          return Err(@connector.ConfigurationCapacity)
        }
        Ok(())
      },
      _ => @connector.InvalidConfiguration,
    ) {
    Ok(declaration) => declaration
    Err(issue) => return Err(issue)
  }
  let mappings = Array(capacity=writes.length())
  for write in writes {
    let sources : Array[@rows.RowMappingSource] = write.sources.map(source => {
      target: source.target,
      field: source.field,
      null_behavior: source.null_behavior,
    })
    guard @rows.prepare_row_mapping(
        declaration,
        installed_comment_writes,
        write.resource,
        sources,
      )
      is Ok(mapping) else {
      return Err(InvalidConfiguration)
    }
    mappings.push(mapping)
  }
  Ok(Some((declaration, mappings)))
}
