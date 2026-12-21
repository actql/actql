///|
fn operator_http_effect_text(
  object : @decode.ObjectView,
  name : String,
) -> String? {
  @decode.required(object, name).bind(@decode.text).to_option()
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
  let version = @decode.open_object(cursor)
    .to_option()
    .bind(object => operator_http_effect_text(object, "version"))
  let github = if version == Some(@github.installed_comment_profile_version) {
    guard @github.read_installed_comment_profile(cursor, account)
      is Some(github) else {
      return Err(CustodyLost)
    }
    Some(github)
  } else {
    None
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
/// Selected GitHub installation documents lent to the Site constructor under
/// the adopted Read. A Site declaration is separate from Run and issuer use.
pub struct NativeLocalAdoptedHttpsEffectDocuments {
  profile : String
  site_file : String
  site : Bytes
  publication_file : String
  publication : Bytes
  principal : String
  registration : String
}

///|
pub fn NativeLocalJournalCapture::adopted_sdk_https_effect_in_original_read(
  self : Self,
) -> Result[NativeLocalAdoptedHttpsEffectDocuments?, NativeLocalAdoptionIssue] {
  guard self.retained_operator_settings() is Some((settings, _, _)) &&
    settings.effect_http_installation is Some(effect) else {
    return Ok(None)
  }
  self.with_current_adoption_material_in_original_read((host, _, operations) => {
    guard local_http_effect_files_selected(settings.installation_files, effect) else {
      return Err(CustodyLost)
    }
    guard effect.select_originals(host.session.settings)
      is Some((profile, site, publication)) else {
      return Err(CustodyLost)
    }
    guard operations.reads.http_effect_original_funding() is Some(fund) else {
      return Err(ConfigurationLimit)
    }
    local_operator_http_effect_cursor(profile.body, fund).bind(cursor => {
      // The acquisition already matched these selected files and Account.
      // Startup currently lends only the installed GitHub Effect Site.
      guard @decode.open_object(cursor)
        .to_option()
        .bind(object => operator_http_effect_text(object, "version"))
        is Some(version) &&
        version == @github.installed_comment_profile_version &&
        @builtin.installed_effect_registration(version) is Some(registration) else {
        return Ok(None)
      }
      let size = profile.body.length().to_int64()
      let retained = local_account_file_read_construction(size, true).retained
      guard local_account_construction_cost(retained) is Some(bytes) &&
        fund(bytes, bytes) else {
        return Err(ConfigurationLimit)
      }
      let profile = @utf8.decode(profile.body) catch {
        _ => return Err(Encoding)
      }
      Ok(
        Some({
          profile,
          site_file: effect.site,
          site: site.body,
          publication_file: effect.publication,
          publication: publication.body,
          principal: settings.principal,
          registration,
        }),
      )
    })
  })
}
