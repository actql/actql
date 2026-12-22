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
    Some("salesforce") if @salesforce_host.salesforce_single_update_effect_profile(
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
      selection.issuer_authority == identity.authority else {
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
fn select_local_operator_http_effect_originals(
  effect : NativeLocalHttpEffectFiles,
  settings : NativeLocalConfigurationSelection,
  source_path : String,
  account : Bytes,
  fund : (Int64, Int64) -> Bool,
  issuer_subject~ : (String, String)? = None,
) -> Result[
  (NativeLocalSelectedFile, NativeLocalSelectedFile, NativeLocalSelectedFile),
  NativeLocalAdoptionIssue,
] {
  guard effect.select_originals(settings) is Some((profile, site, publication)) else {
    return Err(CustodyLost)
  }
  let cursor = match local_operator_http_effect_cursor(profile.body, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let github = match local_operator_http_effect_registration(cursor) {
    Some("github") => {
      guard @github.read_installed_comment_profile(cursor, account)
        is Some(github) else {
        return Err(CustodyLost)
      }
      Some(github)
    }
    Some("salesforce") => None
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
  Ok((profile, site, publication))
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
    )
  })
}

///|
fn loan_local_sdk_https_effects(
  effects : Array[NativeLocalHttpEffectFiles],
  settings : NativeLocalConfigurationSelection,
  principal : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  Array[NativeLocalAdoptedHttpsEffectDocuments],
  NativeLocalAdoptionIssue,
] {
  let count = effects.length().to_int64()
  let metadata = operator_metadata_price(
    operator_metadata_units(2L * count + 1L, 15L * count, 0L, 0L),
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
    let cursor = match local_operator_http_effect_cursor(profile.body, fund) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    // Adoption already validated the exact tuple against the signed Account.
    guard local_sdk_https_effect_registration(cursor) is Some(registration) else {
      if count == 1L {
        return Ok([])
      }
      return Err(CustodyLost)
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
      principal,
      registration,
      selected: effect,
      settings_original: settings.original,
    })
  }
  Ok(documents)
}

///|
pub fn NativeLocalJournalCapture::adopted_sdk_https_effect_in_original_read(
  self : Self,
) -> Result[NativeLocalAdoptedHttpsEffectDocuments?, NativeLocalAdoptionIssue] {
  self
  .adopted_sdk_https_effects_in_original_read()
  .bind(effects => {
    match effects {
      [] => Ok(None)
      [effect] => Ok(Some(effect))
      _ => Err(CustodyLost)
    }
  })
}
