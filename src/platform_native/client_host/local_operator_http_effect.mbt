///|
/// The exact nonsecret installation inputs for a current Operator Run. These
/// are configuration originals; the Effect's existing policy, claim and
/// dispatch Write still decide whether a request can be sent.
pub struct NativeLocalOperatorHttpEffectOriginal {
  run : NativeClientOriginalRunSelection
  profile : (Bytes, String)
  site : (Bytes, String)
  publication : (Bytes, String)
}

///|
pub fn NativeLocalOperatorHttpEffectOriginal::selected_files(
  self : Self,
) -> ((Bytes, String), (Bytes, String), (Bytes, String)) {
  (self.profile, self.site, self.publication)
}

///|
pub fn NativeLocalOperatorHttpEffectOriginal::run(
  self : Self,
) -> NativeClientOriginalRunSelection {
  self.run
}

///|
fn local_http_effect_files_selected(
  names : Array[String],
  effect : NativeLocalHttpEffectFiles,
) -> Bool {
  effect.profile != effect.site &&
  effect.profile != effect.publication &&
  effect.site != effect.publication &&
  [effect.profile, effect.site, effect.publication].all(name => {
    name != "host.json" && local_adoption_name(name) && names.contains(name)
  })
}

///|
fn local_operator_http_effect_file(
  installation_files : Array[String],
  source_path : String,
  path : String,
) -> String? {
  installation_files.iter().find_first(name => path == source_path + "/" + name)
}

///|
/// Read the two existing locator fields of the installed Salesforce profile.
/// Connector declaration, mappings and credential admission belong to the
/// checked connector and Effect owners that consume these originals.
fn local_operator_http_effect_file_references(
  profile : @decode.Cursor,
  source_account : Bytes,
) -> (String, String)? {
  guard @decode.closed_object(profile, [
      "accountConfigurationWire", "connectorId", "publicationPath", "siteProfilePath",
      "version", "writes",
    ])
    is Ok(fields) &&
    @decode.lookup(fields, "version").bind(value => {
      @decode.text(value).to_option()
    }) ==
    Some("actql-installed-salesforce-effect/0.1") &&
    @decode.lookup(fields, "accountConfigurationWire").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(account) &&
    @utf8.encode(account) == source_account &&
    @decode.lookup(fields, "siteProfilePath").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(site) &&
    @decode.lookup(fields, "publicationPath").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(publication) else {
    return None
  }
  Some((site, publication))
}

///|
fn local_operator_http_effect_references(
  profile : Bytes,
  account : Bytes,
  fund : (Int64, Int64) -> Bool,
) -> Result[(String, String)?, NativeLocalAdoptionIssue] {
  let utf8_input = profile.length().to_int64()
  let input = local_account_file_read_construction(utf8_input, false).execution
  guard local_account_construction_cost(input) is Some(bytes) && fund(0L, bytes) else {
    return Err(ConfigurationLimit)
  }
  try {
    let wire = @utf8.decode(profile)
    let cursor = native_local_operator_settings_cursor(
      Some(fund),
      wire,
      max_input_bytes=65536,
      max_nodes=8192,
    )
    Ok(local_operator_http_effect_file_references(cursor, account))
  } catch {
    NativeLocalOperatorSettingsIssue(_) => Err(ConfigurationLimit)
    _ => Err(Encoding)
  }
}

///|
fn local_operator_http_effect_origins_match(
  effect : NativeLocalHttpEffectFiles,
  settings : NativeLocalConfigurationSelection,
  source_path : String,
  account : Bytes,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard settings.files.iter().find_first(file => file.name == effect.profile)
    is Some(profile) else {
    return Err(CustodyLost)
  }
  let fund = (retained, execution) => {
    prepare({
      retained: {
        ..local_account_construction_zero,
        owned_wire_bytes: retained,
      },
      execution: {
        ..local_account_construction_zero,
        owned_wire_bytes: execution,
      },
    })
  }
  local_operator_http_effect_references(profile.body, account, fund).bind(views => {
    guard views is Some((site_path, publication_path)) &&
      site_path == source_path + "/" + effect.site &&
      publication_path == source_path + "/" + effect.publication else {
      return Err(CustodyLost)
    }
    Ok(())
  })
}

///|
/// Resolve the requested profile and its references solely against the files
/// admitted by this Operator's current original Read. It is not a filesystem
/// lookup, a new manifest or a way to authorize a Run from configuration.
pub fn NativeLocalJournalCapture::read_adopted_operator_http_effect_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  profile_path : String,
) -> Result[NativeLocalOperatorHttpEffectOriginal, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((host, _, operations) => {
    guard self.retained_operator_settings() is Some((settings, _)) &&
      settings.effect_http_installation is Some(effect) &&
      settings.principal == policy.principal &&
      settings.connection == policy.connection &&
      policy.current_in_original_read(self, None, false) &&
      local_operator_http_effect_file(
        settings.installation_files,
        host.session.source_path,
        profile_path,
      )
      is Some(profile_name) &&
      profile_name == effect.profile &&
      host.session.settings.files
      .iter()
      .find_first(file => file.name == profile_name)
      is Some(profile) else {
      return Err(CustodyLost)
    }
    guard operations.reads.before_metadata_construction is Some(prepare) else {
      return Err(ConfigurationLimit)
    }
    let fund = (retained, execution) => {
      let peak = Int64::max(retained, execution)
      let raw = if @resources.has_managed_allocator_placement() {
        peak
      } else {
        0L
      }
      prepare(retained, peak, raw) is Ok(_)
    }
    let profile_body = profile.body
    let views = match
      local_operator_http_effect_references(
        profile_body,
        host.session.source_body,
        fund,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard views is Some((site_path, publication_path)) &&
      local_operator_http_effect_file(
        settings.installation_files,
        host.session.source_path,
        site_path,
      )
      is Some(site_name) &&
      local_operator_http_effect_file(
        settings.installation_files,
        host.session.source_path,
        publication_path,
      )
      is Some(publication_name) &&
      site_name == effect.site &&
      publication_name == effect.publication &&
      host.session.settings.files
      .iter()
      .find_first(file => file.name == site_name)
      is Some(site) &&
      host.session.settings.files
      .iter()
      .find_first(file => file.name == publication_name)
      is Some(publication) else {
      return Err(CustodyLost)
    }
    let run = match
      host.lookup_submitted_run_original_by_id_with_operations(
        self.crypto,
        settings.principal,
        settings.connection,
        run_id,
        operations~,
        capture=Some(self),
      ) {
      Ok(value) => value
      Err(Journal(issue)) => return Err(Journal(issue))
      Err(_) => return Err(CustodyLost)
    }
    guard policy.current_in_original_read(self, Some(run.request), false) else {
      return Err(CustodyLost)
    }
    Ok({
      run,
      profile: (profile_body, profile.content_cid),
      site: (site.body, site.content_cid),
      publication: (publication.body, publication.content_cid),
    })
  })
}
