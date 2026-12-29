///|
/// A Read can admit several Sources for a published connector. Keep only the
/// already-admitted Site and selector, never a permission or transport.
priv struct NativeLocalPublishedEffectSite {
  principal : String
  registration : String
  site : NativeLocalRegisteredEffectSite
  catalog_cid : String
}

///|
priv enum NativeLocalPublishedEffectSites {
  NoPublishedSites
  PublishedSites(
    NativeLocalAdoptionMaterial,
    Map[String, Array[NativeLocalPublishedEffectSite]],
  )
}

///|
/// Original Read metadata already distinguishes simultaneous uses of the
/// same physical resources. A checked absence must have the same owner too.
fn NativeLocalJournalCapture::effect_site_read_owner(
  self : Self,
) -> NativeLocalReadMetadata? {
  guard self.read_operation.may_reuse() &&
    self.original_resources is Some(original) else {
    return None
  }
  original.metadata_read
}

///|
fn NativeLocalRegisteredEffectCheck::sites_for_source_read(
  self : Self,
  current : NativeLocalReadMetadata?,
) -> Result[NativeLocalPublishedEffectSites, NativeLocalAdoptionIssue] {
  guard self.source_sites is Some((owner, sites)) &&
    current is Some(read) &&
    physical_equal(owner, read) else {
    return Err(CustodyLost)
  }
  Ok(sites)
}

///|
/// Static Check borrows the selected Runtime's installed data before there
/// is a Run binding. Neither path below creates a physical port or a grant.
fn NativeLocalJournalCapture::prepare_published_effect_sites(
  self : Self,
  documents : Array[NativeRegisteredEffectDocumentsRead],
  host : NativeLocalHostConnection,
  site_owner : NativeLocalAdoptionMaterial?,
  runtime : NativeLocalPackagedRuntime,
  fund : (Int64, Int64) -> Bool,
  reads : NativeClientJournalReadAccess,
) -> Result[
  (
    NativeLocalPublishedEffectSites,
    @installed_effect.InstalledHttpEffectPublicationEnvironment,
  ),
  NativeLocalAdoptionIssue,
] {
  guard reads.published_effect_environment_funding() is Some(fund_publication) else {
    return Err(ConfigurationLimit)
  }
  let count = documents.fold(init=0L, (n, document) => {
    if document.document.restores_source_catalog() {
      n + 1L
    } else {
      n
    }
  })
  if count == 0L {
    return Ok(
      (
        NoPublishedSites,
        self.published_effect_environment_in_original_read(fund_publication),
      ),
    )
  }
  host.checked_publication_sites(
    runtime, site_owner, count, fund, fund_publication,
  )
}

///|
fn NativeLocalHostConnection::checked_publication_sites(
  host : Self,
  runtime : NativeLocalPackagedRuntime,
  site_owner : NativeLocalAdoptionMaterial?,
  count : Int64,
  fund : (Int64, Int64) -> Bool,
  fund_publication : (Int64, Int64) -> Bool,
) -> Result[
  (
    NativeLocalPublishedEffectSites,
    @installed_effect.InstalledHttpEffectPublicationEnvironment,
  ),
  NativeLocalAdoptionIssue,
] {
  // A published mutation needs the adopted Runtime even without a Source
  // Site. Only a Site owner may retain an index in this Read.
  let sites = if site_owner is Some(material) {
    // One index, at most one bucket and one borrowed Site per document.
    guard @execution.preparation_representation_cost(
        operator_metadata_units(
          2L + 4L * count,
          3L + 12L * count,
          4L * count,
          0L,
        ),
      )
      is Some(bytes) &&
      fund(bytes, bytes) else {
      return Err(ConfigurationLimit)
    }
    NativeLocalPublishedEffectSites::PublishedSites(material, Map([]))
  } else {
    NoPublishedSites
  }
  if host.packaged_runtime is Some(bound) &&
    !physical_equal(bound.current, runtime) {
    return Err(CustodyLost)
  }
  guard runtime.installed_assets() is Ok((assets, _)) else {
    return Err(CustodyLost)
  }
  let restore = (declaration, mappings) => {
    native_local_published_effect_environment(
      assets.environment,
      fund_publication,
      declaration,
      mappings,
    )
  }
  Ok((sites, restore))
}

///|
/// The registered reader validates the original before selecting visible
/// resources. Use its selector even when no declaration may enter Check.
fn NativeLocalPublishedEffectSites::declaration(
  self : Self,
  host : NativeLocalHostConnection,
  document : NativeRegisteredEffectDocumentsRead,
  registration : @http_effects.InstalledPublishedMutationRegistration,
  environment : @installed_effect.InstalledHttpEffectPublicationEnvironment,
  visible : (String, String) -> Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  (@rows.RowDeclaration, Array[String], String)?,
  NativeLocalAdoptionIssue,
] {
  let original = match
    adopted_published_effect_original(
      environment,
      document,
      registration,
      host.session.source_body,
      host.session.managed_root_path(),
      fund,
    ) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  let result = match
    (registration.declaration)(original.input, resource => {
      visible(original.site.connection, resource)
    }) {
    Ok(result) => result
    Err(issue) => return Err(local_effect_declaration_issue(issue))
  }
  let connector = result.connector_id
  guard connector == original.input.connector_id else {
    return Err(CustodyLost)
  }
  if self is PublishedSites(_, sites) {
    let entry : NativeLocalPublishedEffectSite = {
      principal: document.document.principal,
      registration: document.document.registration,
      site: original.site,
      catalog_cid: result.catalog_cid,
    }
    match sites.get(connector) {
      Some(group) => group.push(entry)
      None => sites[connector] = [entry]
    }
  }
  Ok(
    result.visible.map(visible => {
      (visible.0, visible.1, original.site.connection)
    }),
  )
}

///|
/// A Node Site opens before a Request selects its visibility. Use the same
/// reader once per document while exposing no Mapping and issuing no grant.
fn NativeLocalJournalCapture::installation_published_effect_sites(
  self : Self,
  read : NativeLocalAdoptedHttpEffectRead,
  runtime : NativeLocalPackagedRuntime,
) -> Result[NativeLocalPublishedEffectSites, NativeLocalAdoptionIssue] {
  let documents = read.documents
  if documents.is_empty() {
    return Ok(NoPublishedSites)
  }
  guard read.owner is Some(owner) &&
    self.async_read is Some(current) &&
    physical_equal(owner, current) &&
    !current.returned else {
    return Err(CustodyLost)
  }
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    guard operations.reads.http_effect_original_funding() is Some(fund) else {
      return Err(ConfigurationLimit)
    }
    let (sites, environment) = match
      self.prepare_published_effect_sites(
        documents,
        host,
        Some(material),
        runtime,
        fund,
        operations.reads,
      ) {
      Err(issue) => return Err(issue)
      Ok((NoPublishedSites, _)) => return Ok(NoPublishedSites)
      Ok(prepared) => prepared
    }
    for original in documents {
      guard original.document.restores_source_catalog() else { continue }
      guard physical_equal(
        original.document.settings_original,
        host.session.settings.original,
      ) else {
        return Err(CustodyLost)
      }
      let input : NativeRegisteredEffectDeclarationRead = {
        host,
        original,
        sites,
        publication_environment: environment,
        visible: (_, _) => false,
        fund,
      }
      if input.project_declaration() is Err(issue) {
        return Err(issue)
      }
    }
    Ok(sites)
  })
}

///|
fn NativeLocalHttpSourceOriginal::check_published_effect_sites(
  self : Self,
  fields : Map[String, @decode.Cursor],
  bindings : NativeLocalPublishedEffectSites,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard bindings is PublishedSites(_, sites) &&
    sites.get(self.definition.connector_id) is Some(group) else {
    return Ok(())
  }
  for effect in group {
    guard self.principal == effect.principal &&
      self.registration == effect.registration &&
      effect.site.matches_source(self.site, fields, self.describe.connection) else {
      return Err(CheckEnvironmentConflict(ConnectorBinding))
    }
    guard self.published_catalog_cid == effect.catalog_cid else {
      return Err(CheckEnvironmentConflict(ConflictingSelector))
    }
  }
  Ok(())
}
