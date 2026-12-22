///|
fn local_operator_http_effect_registration(cursor : @decode.Cursor) -> String? {
  @decode.open_object(cursor)
  .bind(object => @decode.required(object, "version"))
  .bind(@decode.text)
  .to_option()
  .bind(@builtin.installed_effect_registration)
}

///|
fn local_sdk_https_effect_registration(cursor : @decode.Cursor) -> String? {
  match local_operator_http_effect_registration(cursor) {
    Some("github") => Some("github")
    Some("gcs") => Some("gcs")
    Some("salesforce") if @salesforce_host.salesforce_catalog_effect_profile(
        cursor,
      ) => Some("salesforce")
    _ => None
  }
}

///|
fn check_local_github_effect_originals(
  connector : String,
  site : NativeLocalSelectedFile,
  publication : NativeLocalSelectedFile,
  issuer : NativeLocalSelectedFile?,
  fund : (Int64, Int64) -> Bool,
  issuer_subject : (String, String)?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let site_cursor = match local_operator_http_effect_cursor(site.body, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @github.read_installed_site(
      site_cursor,
      origin => @credential.valid_origin(origin) && !origin.contains("\\"),
      path => path.has_prefix("/"),
    )
    is Ok(identity) else {
    return Err(CustodyLost)
  }
  let published = match
    local_operator_http_effect_cursor(publication.body, fund, max_nodes=1024) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @github.read_installed_repository_publication(
      published,
      identity.origin,
      identity.owner,
      identity.repo,
      connector,
    )
    is Ok(_) else {
    return Err(CustodyLost)
  }
  check_local_http_effect_issuer(
    issuer,
    identity.authority,
    fund,
    issuer_subject,
  )
}

///|
fn check_local_http_effect_issuer(
  issuer : NativeLocalSelectedFile?,
  authority : String,
  fund : (Int64, Int64) -> Bool,
  issuer_subject : (String, String)?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if issuer is Some(file) {
    let cursor = match
      local_operator_http_effect_cursor(
        file.body,
        fund,
        max_input_bytes=8192,
        max_nodes=32,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard decode_native_local_credential_issuer_selection(cursor)
      is Ok(selection) &&
      selection.issuer_authority == authority else {
      return Err(CustodyLost)
    }
    if issuer_subject is Some((principal, connection)) &&
      (selection.principal != principal || selection.connection != connection) {
      return Err(CustodyLost)
    }
  }
  Ok(())
}

///|
fn read_local_gcs_effect_originals(
  cursor : @decode.Cursor,
  source_path : String,
  account : Bytes,
  site : NativeLocalSelectedFile,
  publication : NativeLocalSelectedFile,
  issuer : NativeLocalSelectedFile?,
  fund : (Int64, Int64) -> Bool,
  issuer_subject : (String, String)?,
) -> Result[@gcs.GcsInstalledEffectOriginal, NativeLocalAdoptionIssue] {
  // The paths are projected from the same already selected directory and
  // file names. The validator cannot open a path or reselect another Site.
  let path_units = 2L * source_path.length().to_int64() +
    site.name.length().to_int64() +
    publication.name.length().to_int64() +
    2L
  let path_capacity = operator_metadata_price(
    operator_metadata_units(8L, 10L, 4L, 2L * path_units),
  ) catch {
    _ => return Err(ConfigurationLimit)
  }
  guard fund(path_capacity, path_capacity) else {
    return Err(ConfigurationLimit)
  }
  match
    @gcs.read_funded_installed_gcs_effect_original(
      cursor,
      account,
      (source_path + "/" + site.name, site.body, site.content_cid),
      (source_path + "/" + publication.name, publication.body),
      { max_bytes: 65536, max_nodes: 8192, max_depth: 64, max_members: 1024, },
      100000,
      fund,
    ) {
    Ok(original) =>
      check_local_http_effect_issuer(
        issuer,
        original.authority,
        fund,
        issuer_subject,
      ).map(_ => original)
    Err(ConstructionLimit) => Err(ConfigurationLimit)
    Err(_) => Err(CustodyLost)
  }
}

///|
fn NativeLocalConfigurationSelection::http_effect_file(
  self : Self,
  name : String,
) -> NativeLocalSelectedFile? {
  self.files.iter().find_first(file => file.name == name)
}

///|
fn NativeLocalHttpEffectFiles::select_originals(
  self : Self,
  settings : NativeLocalConfigurationSelection,
) -> (NativeLocalSelectedFile, NativeLocalSelectedFile, NativeLocalSelectedFile)? {
  guard settings.http_effect_file(self.profile) is Some(profile) &&
    settings.http_effect_file(self.site) is Some(site) &&
    settings.http_effect_file(self.publication) is Some(publication) else {
    return None
  }
  Some((profile, site, publication))
}

///|
fn NativeClientJournalReadAccess::http_effect_original_funding(
  self : Self,
) -> ((Int64, Int64) -> Bool)? {
  self.before_metadata_construction.map(prepare => {
    (retained, execution) => {
      let peak = Int64::max(retained, execution)
      let raw = if @resources.has_managed_allocator_placement() {
        peak
      } else {
        0L
      }
      prepare(retained, peak, raw) is Ok(_)
    }
  })
}

///|
/// One nested connector Source selected from the same signed inventory as
/// the Effect and its Site/publication. No filesystem access is supplied.
pub struct NativeLocalLinkedEffectSource {
  path : String
  profile : Bytes
  site_path : String
  publication_path : String
  priv selected : NativeLocalHttpEffectFiles
  priv registration : String
  priv issuer : NativeLocalCredentialIssuerSelection
  priv read_resources : (String, String)
  priv connector_id : String
  priv portal : String
  priv original_site : @hubspot.InstalledUpdateSiteOriginal
}

///|
fn NativeLocalLinkedEffectSource::matches(
  self : Self,
  effect : NativeLocalHttpEffectFiles,
) -> Bool {
  self.selected.profile == effect.profile &&
  self.selected.site == effect.site &&
  self.selected.publication == effect.publication &&
  self.selected.issuer == effect.issuer
}

///|
fn NativeLocalLinkedEffectSource::check_issuer_subject(
  self : Self,
  subject : (String, String)?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if subject is Some((principal, connection)) &&
    (self.issuer.principal != principal || self.issuer.connection != connection) {
    Err(InvalidInput)
  } else {
    Ok(())
  }
}

///|
fn linked_effect_configuration_issue(
  issue : @hubspot.InstalledUpdateConfigurationIssue,
) -> NativeLocalAdoptionIssue {
  match issue {
    ForeignAccount => ForeignAccount
    InvalidProfile | InvalidSource | InvalidSite | InvalidPublication =>
      InvalidInput
  }
}

///|
fn read_local_linked_effect_source(
  effect : NativeLocalHttpEffectFiles,
  selected : @hubspot.InstalledUpdateSourceReference,
  settings : NativeLocalConfigurationSelection,
  source_path : String,
  account : Bytes,
  site : NativeLocalSelectedFile,
  publication : NativeLocalSelectedFile,
  fund : (Int64, Int64) -> Bool,
  issuer_subject : (String, String)?,
) -> Result[NativeLocalLinkedEffectSource, NativeLocalAdoptionIssue] {
  guard settings.files
    .iter()
    .find_first(file => selected.source_path == source_path + "/" + file.name)
    is Some(source) &&
    source.name != "host.json" &&
    !effect.selects_document(source.name) &&
    effect.issuer is Some(issuer_name) &&
    issuer_name != source.name else {
    return Err(InvalidInput)
  }
  guard settings.http_effect_file(issuer_name) is Some(issuer) else {
    return Err(CustodyLost)
  }
  let source_cursor = match
    local_operator_http_effect_cursor(
      source.body,
      fund,
      invalid_document=InvalidInput,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let reference = match selected.read_site_reference(source_cursor, account) {
    Ok(value) => value
    Err(issue) => return Err(linked_effect_configuration_issue(issue))
  }
  guard reference.site_path == source_path + "/" + site.name &&
    reference.metadata_path == source_path + "/" + publication.name else {
    return Err(InvalidInput)
  }
  let site_cursor = match
    local_operator_http_effect_cursor(
      site.body,
      fund,
      invalid_document=InvalidInput,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let metadata = match
    local_operator_http_effect_cursor(
      publication.body,
      fund,
      invalid_document=InvalidInput,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original = match
    selected.read_site_original(reference, site_cursor, metadata) {
    Ok(value) => value
    Err(issue) => return Err(linked_effect_configuration_issue(issue))
  }
  guard @credential.valid_origin(original.origin) else {
    return Err(InvalidInput)
  }
  let issuer_cursor = match
    local_operator_http_effect_cursor(
      issuer.body,
      fund,
      max_input_bytes=8192,
      max_nodes=32,
      invalid_document=InvalidInput,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard decode_native_local_credential_issuer_selection(issuer_cursor)
    is Ok(credential_issuer) &&
    credential_issuer.issuer_authority == original.authority else {
    return Err(InvalidInput)
  }
  // Only these decoded strings survive the current adoption selection.
  // The Source bytes and the file selectors borrow the signed settings inventory.
  let retained_units = selected.source_path.length().to_int64() +
    reference.site_path.length().to_int64() +
    reference.metadata_path.length().to_int64() +
    reference.account_resource.length().to_int64() +
    reference.properties_resource.length().to_int64() +
    selected.connector_id.length().to_int64() +
    reference.portal_id.length().to_int64() +
    original.origin.length().to_int64() +
    original.authority.length().to_int64() +
    original.secret_path.length().to_int64() +
    credential_issuer.issuer_authority.length().to_int64() +
    credential_issuer.principal.length().to_int64() +
    credential_issuer.connection.length().to_int64() +
    credential_issuer.expires_at.length().to_int64()
  let retained = operator_metadata_price(
    operator_metadata_units(5L, 22L, 3L, 2L * retained_units),
  ) catch {
    _ => return Err(ConfigurationLimit)
  }
  guard fund(retained, retained) else { return Err(ConfigurationLimit) }
  let linked : NativeLocalLinkedEffectSource = {
    path: selected.source_path,
    profile: source.body,
    site_path: reference.site_path,
    publication_path: reference.metadata_path,
    selected: effect,
    registration: selected.registration,
    issuer: credential_issuer,
    read_resources: (reference.account_resource, reference.properties_resource),
    connector_id: selected.connector_id,
    portal: reference.portal_id,
    original_site: original,
  }
  linked.check_issuer_subject(issuer_subject).map(_ => linked)
}

///|
priv struct NativeLocalOperatorHttpEffectSelection {
  profile : NativeLocalSelectedFile
  site : NativeLocalSelectedFile
  publication : NativeLocalSelectedFile
  custody : NativeLocalOperatorHttpEffectCustody
}

///|
priv enum NativeLocalOperatorHttpEffectCustody {
  ProfileDocuments
  ObjectStorageEffect(@gcs.GcsInstalledEffectOriginal)
  LinkedSourceEffect(NativeLocalLinkedEffectSource)
}

///|
fn NativeLocalOperatorHttpEffectCustody::linked_source(
  self : Self,
) -> NativeLocalLinkedEffectSource? {
  match self {
    LinkedSourceEffect(linked) => Some(linked)
    _ => None
  }
}

///|
fn select_local_operator_http_effect_originals(
  effect : NativeLocalHttpEffectFiles,
  settings : NativeLocalConfigurationSelection,
  source_path : String,
  account : Bytes,
  fund : (Int64, Int64) -> Bool,
  issuer_subject~ : (String, String)? = None,
  retained_linked~ : NativeLocalLinkedEffectSource? = None,
) -> Result[NativeLocalOperatorHttpEffectSelection, NativeLocalAdoptionIssue] {
  guard effect.select_originals(settings) is Some((profile, site, publication)) else {
    return Err(CustodyLost)
  }
  let original : NativeLocalOperatorHttpEffectSelection = {
    profile,
    site,
    publication,
    custody: ProfileDocuments,
  }
  if retained_linked is Some(linked) {
    guard linked.matches(effect) else { return Err(CustodyLost) }
    return linked
      .check_issuer_subject(issuer_subject)
      .map(_ => { ..original, custody: LinkedSourceEffect(linked), })
  }
  let cursor = match local_operator_http_effect_cursor(profile.body, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let registration = local_operator_http_effect_registration(cursor)
  match @hubspot.select_registered_update_source(registration, cursor) {
    Ok(Some(selected)) =>
      return read_local_linked_effect_source(
        effect, selected, settings, source_path, account, site, publication, fund,
        issuer_subject,
      ).map(linked => { ..original, custody: LinkedSourceEffect(linked), })
    Ok(None) => ()
    Err(issue) => return Err(linked_effect_configuration_issue(issue))
  }
  let github = match registration {
    Some("github") => {
      guard @github.read_installed_comment_profile(cursor, account)
        is Some(github) else {
        return Err(CustodyLost)
      }
      Some(github)
    }
    Some("salesforce") => None
    Some("gcs") => {
      let issuer = match effect.issuer {
        None => None
        Some(name) => {
          guard settings.http_effect_file(name) is Some(file) else {
            return Err(CustodyLost)
          }
          Some(file)
        }
      }
      return read_local_gcs_effect_originals(
        cursor, source_path, account, site, publication, issuer, fund, issuer_subject,
      ).map(gcs => { ..original, custody: ObjectStorageEffect(gcs), })
    }
    _ => return Err(CustodyLost)
  }
  let paths = match github {
    Some(github) => Some((github.site_path, github.publication_path))
    None =>
      @salesforce_host.salesforce_effect_profile_references(cursor, account)
  }
  guard paths is Some((site_path, publication_path)) &&
    site_path == source_path + "/" + effect.site &&
    publication_path == source_path + "/" + effect.publication else {
    return Err(CustodyLost)
  }
  if github is Some(github) {
    let issuer = match effect.issuer {
      None => None
      Some(name) => {
        guard settings.http_effect_file(name) is Some(file) else {
          return Err(CustodyLost)
        }
        Some(file)
      }
    }
    match
      check_local_github_effect_originals(
        github.connector_id,
        site,
        publication,
        issuer,
        fund,
        issuer_subject,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(original)
}

///|
/// Selected Effect installation documents lent to the Site constructor under
/// the adopted Read. A Site declaration is separate from Run and issuer use.
pub struct NativeLocalAdoptedHttpsEffectDocuments {
  profile_file : String
  profile : String
  site_file : String
  site : Bytes
  publication_file : String
  publication : Bytes
  issuer : (String, Bytes)?
  linked_source : NativeLocalLinkedEffectSource?
  principal : String
  registration : String
  priv selected : NativeLocalHttpEffectFiles
  priv settings_original : @host.ClientLocalJournalSettingsOriginal
}

///|
/// Lend the exact constructor documents in the adopted selection's order.
pub fn NativeLocalJournalCapture::adopted_sdk_https_effects_in_original_read(
  self : Self,
) -> Result[
  Array[NativeLocalAdoptedHttpsEffectDocuments],
  NativeLocalAdoptionIssue,
] {
  guard self.retained_operator_settings() is Some((settings, _, _)) &&
    settings.effect_http_installation is Some(effects) else {
    return Ok([])
  }
  self.with_current_adoption_material_in_original_read((host, _, operations) => {
    guard local_http_effect_installations_selected(
      settings.installation_files,
      effects,
    ) else {
      return Err(CustodyLost)
    }
    guard operations.reads.http_effect_original_funding() is Some(fund) else {
      return Err(ConfigurationLimit)
    }
    loan_local_sdk_https_effects(
      effects,
      host.session.settings,
      settings.principal,
      fund,
      linked_sources=host.session.linked_effect_sources,
      connection=Some(settings.connection),
    )
  })
}

///|
fn loan_local_sdk_https_effects(
  effects : Array[NativeLocalHttpEffectFiles],
  settings : NativeLocalConfigurationSelection,
  principal : String,
  fund : (Int64, Int64) -> Bool,
  linked_sources~ : Array[NativeLocalLinkedEffectSource] = [],
  connection~ : String? = None,
) -> Result[
  Array[NativeLocalAdoptedHttpsEffectDocuments],
  NativeLocalAdoptionIssue,
] {
  let count = effects.length().to_int64()
  let metadata = operator_metadata_price(
    operator_metadata_units(2L * count + 1L, 16L * count, 0L, 0L),
  ) catch {
    _ => return Err(ConfigurationLimit)
  }
  guard fund(metadata, metadata) else { return Err(ConfigurationLimit) }
  let documents = Array(capacity=effects.length())
  for effect in effects {
    guard effect.select_originals(settings)
      is Some((profile, site, publication)) else {
      return Err(CustodyLost)
    }
    let linked_source = linked_sources
      .iter()
      .find_first(linked => linked.matches(effect))
    let registration = if linked_source is Some(linked) {
      guard connection is Some(selected_connection) else {
        return Err(CustodyLost)
      }
      match
        linked.check_issuer_subject(Some((principal, selected_connection))) {
        Ok(_) => linked.registration
        Err(issue) => return Err(issue)
      }
    } else {
      let cursor = match local_operator_http_effect_cursor(profile.body, fund) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if @hubspot.registered_update_has_linked_source(
          local_operator_http_effect_registration(cursor),
        ) {
        return Err(CustodyLost)
      }
      match local_sdk_https_effect_registration(cursor) {
        Some(registration) => registration
        None if count == 1L => return Ok([])
        None => return Err(CustodyLost)
      }
    }
    let size = profile.body.length().to_int64()
    let retained = local_account_file_read_construction(size, true).retained
    guard local_account_construction_cost(retained) is Some(bytes) &&
      fund(bytes, bytes) else {
      return Err(ConfigurationLimit)
    }
    let issuer = match effect.issuer {
      None => None
      Some(name) => {
        guard settings.http_effect_file(name) is Some(file) else {
          return Err(CustodyLost)
        }
        Some((file.name, file.body))
      }
    }
    let wire = @utf8.decode(profile.body) catch { _ => return Err(Encoding) }
    documents.push({
      profile_file: profile.name,
      profile: wire,
      site_file: site.name,
      site: site.body,
      publication_file: publication.name,
      publication: publication.body,
      issuer,
      linked_source,
      principal,
      registration,
      selected: effect,
      settings_original: settings.original,
    })
  }
  Ok(documents)
}
