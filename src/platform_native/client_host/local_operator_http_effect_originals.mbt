///|
fn local_operator_http_effect_registration(cursor : @decode.Cursor) -> String? {
  @decode.open_object(cursor)
  .bind(object => @decode.required(object, "version"))
  .bind(@decode.text)
  .to_option()
  .bind(@builtin.installed_effect_registration)
}

///|
priv struct NativeLocalPublishedEffectProfile {
  connector_id : String
  site_path : String
  publication_path : String
  writes : @decode.Cursor
}

///|
fn local_published_effect_profile(
  cursor : @decode.Cursor,
  write_fields : Array[String],
) -> NativeLocalPublishedEffectProfile? {
  let names = [
    "version", "connectorId", "accountConfigurationWire", "siteProfilePath", "publicationPath",
  ]
  names.append(write_fields)
  guard @decode.closed_object(cursor, names) is Ok(fields) &&
    @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @decode.nonempty_text_field(fields, "siteProfilePath") is Some(site_path) &&
    @decode.nonempty_text_field(fields, "publicationPath")
    is Some(publication_path) else {
    return None
  }
  let selected = write_fields.filter_map(name => @decode.lookup(fields, name))
  guard selected is [writes] else { return None }
  Some({ connector_id, site_path, publication_path, writes, })
}

///|
fn local_sdk_https_effect_registration(cursor : @decode.Cursor) -> String? {
  match local_operator_http_effect_registration(cursor) {
    Some(registration) if @http_effects.installed_create_registration(
        registration,
      )
      is Some(_) => Some(registration)
    Some(registration) if @http_effects.installed_saved_effect_original(
        registration,
      )
      is Some(_) => Some(registration)
    Some(registration) if @http_effects.installed_published_effect_mutation(
        registration,
      )
      is Some(mutation) &&
      local_published_effect_profile(cursor, mutation.write_fields)
      is Some(profile) &&
      (mutation.admits_writes)(profile.writes) => Some(registration)
    _ => None
  }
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
priv struct NativeLocalHttpEffectSavedTarget {
  site : NativeLocalEffectHttpSite
  matches_target : (@installed_effect.InstalledHttpEffectSavedTarget) -> Bool
}

///|
fn read_local_saved_effect_originals(
  registration : String,
  mutation : @http_effects.InstalledSavedMutationRegistration,
  cursor : @decode.Cursor,
  source_path : String,
  account : Bytes,
  site : NativeLocalSelectedFile,
  publication : NativeLocalSelectedFile,
  issuer : NativeLocalSelectedFile?,
  fund : (Int64, Int64) -> Bool,
  issuer_subject : (String, String)?,
) -> Result[NativeLocalHttpEffectSavedTarget, NativeLocalAdoptionIssue] {
  let common_fields = [
    "version", "accountConfigurationWire", "siteProfilePath", "publicationPath",
  ]
  let field = name => {
    @decode.lookup_original_field(cursor, name).bind(value => {
      @decode.text(value).to_option()
    })
  }
  let path_units = 2L * source_path.length().to_int64() +
    site.name.length().to_int64() +
    publication.name.length().to_int64() +
    2L
  let field_count = common_fields.length().to_int64() +
    mutation.profile_fields.length().to_int64()
  let path_capacity = operator_metadata_price(
    operator_metadata_units(
      8L + field_count,
      10L + 4L * field_count,
      4L,
      2L * path_units,
    ),
  ) catch {
    _ => return Err(ConfigurationLimit)
  }
  let account_capacity = local_account_file_read_construction(
      account.length().to_int64(),
      false,
    ).execution
  guard local_account_construction_cost(account_capacity) is Some(peak) &&
    fund(0L, Int64::max(path_capacity, peak)) else {
    return Err(ConfigurationLimit)
  }
  guard registered_effect_profile_account_matches(cursor, account) &&
    site.name != publication.name &&
    field("siteProfilePath") == Some(source_path + "/" + site.name) &&
    field("publicationPath") == Some(source_path + "/" + publication.name) &&
    field("connectorId") is Some(connector_id) &&
    @http_sources.installed_http_source_registration(mutation.source_profile)
    is Some(registered) &&
    registered.name == registration &&
    @decode.closed_object_without(
      cursor,
      mutation.profile_fields,
      common_fields,
    )
    is Ok(profile) else {
    return Err(CustodyLost)
  }
  let site_cursor = match
    local_operator_http_effect_cursor(
      site.body,
      fund,
      invalid_document=CustodyLost,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let site_cost = operator_metadata_price(
    operator_metadata_units(
      24L,
      64L,
      16L,
      2L *
      (
        site.body.length().to_int64() +
        @decode.admission_preparation_data(cursor).total_utf16
      ),
    ),
  ) catch {
    _ => return Err(ConfigurationLimit)
  }
  guard fund(0L, site_cost) else { return Err(ConfigurationLimit) }
  let site = match
    admit_local_effect_http_site(registered, connector_id, cursor, site_cursor) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let retained_units = site.origin.length().to_int64() +
    site.authority.length().to_int64() +
    site.connection.length().to_int64() +
    site.credential_environment.length().to_int64()
  let retained = operator_metadata_price(
    operator_metadata_units(2L, 5L, 0L, 2L * retained_units),
  ) catch {
    _ => return Err(ConfigurationLimit)
  }
  guard fund(retained, retained) else { return Err(ConfigurationLimit) }
  match (mutation.admit)(profile, publication.body, fund) {
    Ok(matches_target) =>
      check_local_http_effect_issuer(
        issuer,
        site.authority,
        fund,
        issuer_subject,
      ).map(_ => { site, matches_target, })
    Err(ConfigurationCapacity) => Err(ConfigurationLimit)
    Err(InvalidConfiguration) => Err(CustodyLost)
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
priv struct NativeLocalEffectHttpSite {
  origin : String
  authority : String
  connection : String
  credential_environment : String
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
  priv site_scope : String
  priv original_site : NativeLocalEffectHttpSite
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
/// Use the Source registration's own Site and connection rules. The linked
/// Effect retains just the original facts needed to compare a physical loan.
fn select_local_linked_effect_http_site(
  registration : String,
  connector_id : String,
  source : @decode.Cursor,
  site : @decode.Cursor,
) -> Result[NativeLocalEffectHttpSite, NativeLocalAdoptionIssue] {
  guard @decode.lookup_original_field(source, "version")
    .bind(value => @decode.text(value).to_option())
    .bind(@http_sources.installed_http_source_registration)
    is Some(registered) &&
    registered.name == registration else {
    return Err(InvalidInput)
  }
  admit_local_effect_http_site(registered, connector_id, source, site)
}

///|
priv struct NativeLocalRegisteredEffectSite {
  site : @local.InstalledHttpSourceSite
  fields : Map[String, @decode.Cursor]
  connection : String
}

///|
fn admit_local_registered_effect_site(
  registered : @http_sources.InstalledHttpSourceRegistration,
  connector_id : String,
  profile : @decode.Cursor,
  site : @decode.Cursor,
) -> Result[NativeLocalRegisteredEffectSite, NativeLocalAdoptionIssue] {
  let reader = match registered.reader.prepare() {
    Ok(value) => value
    Err(issue) => return Err(HttpSourceConfiguration(issue))
  }
  let admitted = match
    @local.admit_installed_http_source_site_with_fields(
      site,
      registered.site_version,
      registered.site_fields,
      origin=reader.origin,
    ) {
    Ok(value) => value
    Err(issue) => return Err(HttpSourceConfiguration(issue))
  }
  let fields = adopted_http_source_site_field_values(
    site,
    registered.site_fields,
  )
  guard adopted_http_source_connection_subject(
      registered.connection,
      admitted,
      fields,
      connector_id,
      profile,
    )
    is Some(connection) else {
    return Err(InvalidInput)
  }
  Ok({ site: admitted, fields, connection: registered.name + ":" + connection, })
}

///|
fn admit_local_effect_http_site(
  registered : @http_sources.InstalledHttpSourceRegistration,
  connector_id : String,
  profile : @decode.Cursor,
  site : @decode.Cursor,
) -> Result[NativeLocalEffectHttpSite, NativeLocalAdoptionIssue] {
  admit_local_registered_effect_site(registered, connector_id, profile, site).bind(original => {
      guard original.site.secret is Environment(credential_environment) else {
        return Err(InvalidInput)
      }
      Ok({
        origin: original.site.origin,
        authority: original.site.credential.issuer,
        connection: original.connection,
        credential_environment,
      })
    },
  )
}

///|
fn read_local_linked_effect_source(
  effect : NativeLocalHttpEffectFiles,
  registration : String,
  selected : @installed_effect.InstalledLinkedEffectSourceReference,
  mutation : @http_effects.InstalledLinkedMutationRegistration,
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
  let reference = match (mutation.site_reference)(selected, source_cursor) {
    Ok(value) => value
    Err(_) => return Err(InvalidInput)
  }
  guard registered_effect_profile_account_matches(source_cursor, account) else {
    return Err(ForeignAccount)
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
    select_local_linked_effect_http_site(
      registration,
      selected.connector_id,
      source_cursor,
      site_cursor,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard (mutation.check_publication)(
      selected,
      reference,
      original.origin,
      metadata,
    )
    is Ok(_) else {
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
    reference.read_resources.0.length().to_int64() +
    reference.read_resources.1.length().to_int64() +
    selected.connector_id.length().to_int64() +
    reference.scope.length().to_int64() +
    original.origin.length().to_int64() +
    original.authority.length().to_int64() +
    original.credential_environment.length().to_int64() +
    original.connection.length().to_int64() +
    credential_issuer.issuer_authority.length().to_int64() +
    credential_issuer.principal.length().to_int64() +
    credential_issuer.connection.length().to_int64() +
    credential_issuer.expires_at.length().to_int64()
  let retained = operator_metadata_price(
    operator_metadata_units(5L, 23L, 3L, 2L * retained_units),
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
    registration,
    issuer: credential_issuer,
    read_resources: reference.read_resources,
    connector_id: selected.connector_id,
    site_scope: reference.scope,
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
  SavedTargetEffect(String, NativeLocalHttpEffectSavedTarget)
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
  if registration is Some(name) &&
    @http_effects.installed_linked_effect_mutation(name) is Some(mutation) {
    return (mutation.select_source)(cursor)
      .map_err(_ => NativeLocalAdoptionIssue::InvalidInput)
      .bind(selected => {
        read_local_linked_effect_source(
          effect, name, selected, mutation, settings, source_path, account, site,
          publication, fund, issuer_subject,
        ).map(linked => { ..original, custody: LinkedSourceEffect(linked), })
      })
  }
  if registration is Some(registration) &&
    @http_effects.installed_create_registration(registration) is Some(create) {
    guard registered_effect_profile_account_matches(cursor, account) &&
      (create.originals)(cursor) is Some(admitted) &&
      admitted.site_path == source_path + "/" + effect.site &&
      admitted.publication_path == source_path + "/" + effect.publication else {
      return Err(CustodyLost)
    }
    let issuer = match effect.issuer {
      None => None
      Some(name) => {
        guard settings.http_effect_file(name) is Some(file) else {
          return Err(CustodyLost)
        }
        Some(file)
      }
    }
    return local_operator_http_effect_cursor(site.body, fund).bind(site => {
      select_native_registered_create_site(create, registration, cursor, site).bind(selected => {
          let (site, fields) = selected
          local_operator_http_effect_cursor(
            publication.body,
            fund,
            max_nodes=1024,
          ).bind(published => {
            guard (admitted.publication_matches)(
              { origin: site.origin, fields, },
              published,
            ) else {
              return Err(CustodyLost)
            }
            check_local_http_effect_issuer(
              issuer,
              site.credential.issuer,
              fund,
              issuer_subject,
            ).map(_ => original)
          })
        },
      )
    })
  }
  match registration {
    Some(registration) if @http_effects.installed_published_effect_mutation(
        registration,
      )
      is Some(mutation) => {
      guard registered_effect_profile_account_matches(cursor, account) &&
        local_published_effect_profile(cursor, mutation.write_fields)
        is Some(profile) &&
        (mutation.admits_writes)(profile.writes) &&
        profile.site_path == source_path + "/" + effect.site &&
        profile.publication_path == source_path + "/" + effect.publication else {
        return Err(CustodyLost)
      }
    }
    Some(registration) if @http_effects.installed_saved_effect_original(
        registration,
      )
      is Some(mutation) => {
      let issuer = match effect.issuer {
        None => None
        Some(name) => {
          guard settings.http_effect_file(name) is Some(file) else {
            return Err(CustodyLost)
          }
          Some(file)
        }
      }
      return read_local_saved_effect_originals(
        registration, mutation, cursor, source_path, account, site, publication,
        issuer, fund, issuer_subject,
      ).map(saved => {
        ..original,
        custody: SavedTargetEffect(registration, saved),
      })
    }
    _ => return Err(CustodyLost)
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
      if local_operator_http_effect_registration(cursor).bind(
          @http_effects.installed_linked_effect_mutation,
        )
        is Some(_) {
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
