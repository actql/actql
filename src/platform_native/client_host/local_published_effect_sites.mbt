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
  documents : Array[NativeLocalAdoptedHttpsEffectDocuments],
  host : NativeLocalHostConnection,
  material : NativeLocalAdoptionMaterial,
  selected : NativeLocalPackagedRuntime?,
  fund : (Int64, Int64) -> Bool,
  reads : NativeClientJournalReadAccess,
) -> Result[
  (
    NativeLocalPublishedEffectSites,
    @installed_effect.InstalledHttpEffectPublicationEnvironment,
  ),
  NativeLocalAdoptionIssue,
] {
  guard reads.before_metadata_construction is Some(prepare) else {
    return Err(ConfigurationLimit)
  }
  let fund_publication = (working, placement) => {
    prepare(0L, working, placement) is Ok(_)
  }
  guard selected is Some(runtime) else {
    return Ok(
      (
        NoPublishedSites,
        self.published_effect_environment_in_original_read(
          fund,
          placement_funding=Some(fund_publication),
        ),
      ),
    )
  }
  let count = documents.fold(init=0L, (n, document) => {
    if document.linked_source is None &&
      @http_effects.installed_published_effect_mutation(document.registration)
      is Some(_) {
      n + 1L
    } else {
      n
    }
  })
  if count == 0L {
    return Ok(
      (
        NoPublishedSites,
        self.published_effect_environment_in_original_read(
          fund,
          placement_funding=Some(fund_publication),
        ),
      ),
    )
  }
  // One index, at most one bucket and one borrowed Site per document.
  // The registered reader has already charged its parsed strings and fields.
  guard @execution.preparation_representation_cost(
      operator_metadata_units(2L + 4L * count, 3L + 12L * count, 4L * count, 0L),
    )
    is Some(bytes) &&
    fund(bytes, bytes) else {
    return Err(ConfigurationLimit)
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
  Ok((PublishedSites(material, Map([])), restore))
}

///|
/// The registered reader validates the original before selecting visible
/// resources. Use its selector even when no declaration may enter Check.
fn NativeLocalPublishedEffectSites::declaration(
  self : Self,
  host : NativeLocalHostConnection,
  document : NativeLocalAdoptedHttpsEffectDocuments,
  registration : @http_effects.InstalledPublishedMutationRegistration,
  files : (
    NativeLocalSelectedFile,
    NativeLocalSelectedFile,
    NativeLocalSelectedFile,
  ),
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
      files.0,
      files.1,
      files.2,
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
      principal: document.principal,
      registration: document.registration,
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
  documents : Array[NativeLocalAdoptedHttpsEffectDocuments],
  runtime : NativeLocalPackagedRuntime,
) -> Result[NativeLocalPublishedEffectSites, NativeLocalAdoptionIssue] {
  if documents.is_empty() {
    return Ok(NoPublishedSites)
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
        material,
        Some(runtime),
        fund,
        operations.reads,
      ) {
      Err(issue) => return Err(issue)
      Ok((NoPublishedSites, _)) => return Ok(NoPublishedSites)
      Ok(prepared) => prepared
    }
    for document in documents {
      guard document.linked_source is None &&
        @http_effects.installed_published_effect_mutation(document.registration)
        is Some(registration) else {
        continue
      }
      guard physical_equal(
          document.settings_original,
          host.session.settings.original,
        ) &&
        document.selected.select_originals(host.session.settings) is Some(files) else {
        return Err(CustodyLost)
      }
      if sites.declaration(
          host,
          document,
          registration,
          files,
          environment,
          (_, _) => false,
          fund,
        )
        is Err(issue) {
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
