///|
/// Host loans for the installation selected by the original Read. Operation
/// registrations interpret the documents; custody remains with the Host.
priv struct NativeRegisteredEffectInstallationRead {
  original : NativeLocalOperatorHttpEffectSelection
  effect : NativeLocalHttpEffectFiles
  settings : NativeLocalConfigurationSelection
  cursor : @decode.Cursor
  registration : String
  source_path : String
  account : Bytes
  fund : (Int64, Int64) -> Bool
  issuer_subject : (String, String)?
}

///|
fn NativeRegisteredEffectInstallationRead::issuer(
  self : Self,
) -> Result[NativeLocalSelectedFile?, NativeLocalAdoptionIssue] {
  match self.effect.issuer {
    None => Ok(None)
    Some(name) =>
      match self.settings.http_effect_file(name) {
        Some(file) => Ok(Some(file))
        None => Err(CustodyLost)
      }
  }
}

///|
fn NativeRegisteredEffectInstallationRead::admit_static_rows(
  self : Self,
  registration : @http_effects.InstalledCreateRegistration,
) -> Result[NativeLocalOperatorHttpEffectSelection, NativeLocalAdoptionIssue] {
  let { original, cursor, source_path, account, fund, issuer_subject, .. } = self
  guard registered_effect_profile_account_matches(cursor, account) &&
    (registration.originals)(cursor) is Some(admitted) &&
    admitted.site_path == source_path + "/" + self.effect.site &&
    admitted.publication_path == source_path + "/" + self.effect.publication else {
    return Err(CustodyLost)
  }
  self
  .issuer()
  .bind(issuer => {
    local_operator_http_effect_cursor(original.site.body, fund).bind(site => {
      select_native_registered_create_site(
        registration,
        self.registration,
        cursor,
        site,
      ).bind(selected => {
        let (site, fields) = selected
        local_operator_http_effect_cursor(
          original.publication.body,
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
          ).map(_ => {
            ..original,
            custody: AdmittedRowsEffect(self.registration, cursor, site, fields),
          })
        })
      })
    })
  })
}

///|
fn NativeRegisteredEffectInstallationRead::admit_published_rows(
  self : Self,
  registration : @http_effects.InstalledPublishedMutationRegistration,
) -> Result[NativeLocalOperatorHttpEffectSelection, NativeLocalAdoptionIssue] {
  guard registered_effect_profile_account_matches(self.cursor, self.account) &&
    registration.admit_profile(self.cursor) is Some(profile) &&
    profile.site_path == self.source_path + "/" + self.effect.site &&
    profile.publication_path == self.source_path + "/" + self.effect.publication else {
    return Err(CustodyLost)
  }
  Ok({
    ..self.original,
    custody: AdmittedPublishedEffect(self.registration, self.cursor, profile),
  })
}

///|
fn NativeRegisteredEffectInstallationRead::admit_saved_body(
  self : Self,
  registration : @http_effects.InstalledSavedMutationRegistration,
) -> Result[NativeLocalOperatorHttpEffectSelection, NativeLocalAdoptionIssue] {
  let { original, cursor, source_path, account, fund, issuer_subject, .. } = self
  self
  .issuer()
  .bind(issuer => {
    read_local_saved_effect_originals(
      self.registration,
      registration,
      cursor,
      source_path,
      account,
      original.site,
      original.publication,
      issuer,
      fund,
      issuer_subject,
    ).map(saved => {
      ..original,
      custody: SavedTargetEffect(self.registration, saved),
    })
  })
}

///|
fn NativeRegisteredEffectInstallationRead::admit_linked_input(
  self : Self,
  registration : @http_effects.InstalledLinkedMutationRegistration,
) -> Result[NativeLocalOperatorHttpEffectSelection, NativeLocalAdoptionIssue] {
  let { original, cursor, source_path, account, fund, issuer_subject, .. } = self
  (registration.select_source)(cursor)
  .map_err(_ => NativeLocalAdoptionIssue::InvalidInput)
  .bind(selected => {
    read_local_linked_effect_source(
      self.effect,
      self.registration,
      selected,
      registration,
      self.settings,
      source_path,
      account,
      original.site,
      original.publication,
      fund,
      issuer_subject,
    ).map(linked => { ..original, custody: LinkedSourceEffect(linked), })
  })
}

///|
fn NativeLocalAdoptedHttpsEffectDocuments::registered_profile(
  self : Self,
) -> @http_effects.InstalledHttpEffectRegistration? {
  let registration = match self.linked_source {
    Some(source) => source.registration
    None => self.registration
  }
  @http_effects.installed_http_effect_profile_handler(registration).filter(handler => {
    handler.has_linked_input() == (self.linked_source is Some(_))
  })
}

///|
fn NativeLocalAdoptedHttpsEffectDocuments::restores_source_catalog(
  self : Self,
) -> Bool {
  self
  .registered_profile()
  .map_or(false, handler => handler.restores_source_catalog())
}

///|
/// The projections describe how to combine the registered declaration with
/// Check. All use the current Read and the same approved document selectors.
priv enum NativeRegisteredEffectCheckProjection {
  DeclaredRows(@rows.RowDeclaration, Array[@rows.RowMapping])
  MappedRows(@rows.RowDeclaration, Array[String], String?)
  DeclaredEnvironment(@environment.WireEnvironment)
}

///|
priv struct NativeRegisteredEffectDeclarationRead {
  host : NativeLocalHostConnection
  original : NativeRegisteredEffectDocumentsRead
  sites : NativeLocalPublishedEffectSites
  publication_environment : @installed_effect.InstalledHttpEffectPublicationEnvironment
  visible : (String, String) -> Bool
  fund : (Int64, Int64) -> Bool
}

///|
fn NativeRegisteredEffectDeclarationRead::project_declaration(
  self : Self,
) -> Result[NativeRegisteredEffectCheckProjection?, NativeLocalAdoptionIssue] {
  guard self.original.document.registered_profile() is Some(handler) else {
    return Err(CustodyLost)
  }
  (native_registered_http_effect_contract(handler).project_declaration)(self)
}

///|
fn NativeRegisteredEffectDeclarationRead::declare_static_rows(
  self : Self,
  registration : @http_effects.InstalledCreateRegistration,
) -> Result[NativeRegisteredEffectCheckProjection?, NativeLocalAdoptionIssue] {
  let { host, original, visible, fund, .. } = self
  guard original.account_profile(host.session.source_body) is Some(profile) else {
    return Err(CustodyLost)
  }
  original
  .site_in_read(fund)
  .bind(site => {
    select_native_registered_create_site(
      registration,
      original.document.registration,
      profile,
      site,
    ).bind(selected => {
      let (site, fields) = selected
      original
      .publication_in_read(fund)
      .bind(publication => {
        (registration.declaration)(
          profile,
          { origin: site.origin, fields, },
          publication,
          resource => visible(site.connection, resource),
          fund,
        )
        .map_err(local_effect_declaration_issue)
        .map(declaration => {
          declaration.map(value => DeclaredRows(value.0, value.1))
        })
      })
    })
  })
}

///|
fn NativeRegisteredEffectDeclarationRead::declare_saved_body(
  self : Self,
  registration : @http_effects.InstalledSavedMutationRegistration,
) -> Result[NativeRegisteredEffectCheckProjection?, NativeLocalAdoptionIssue] {
  let { host, original, visible, fund, .. } = self
  let publication = original.files.2
  read_registered_saved_mutation_site(
    original,
    registration,
    host.session.source_body,
    fund,
  ).bind(original => {
    let (profile, _, site) = original
    (registration.declaration)(
      profile,
      publication.body,
      resource => visible(site.connection, resource),
      fund,
    )
    .map_err(local_effect_declaration_issue)
    .map(declaration => declaration.map(value => DeclaredEnvironment(value)))
  })
}

///|
fn NativeRegisteredEffectDeclarationRead::declare_published_rows(
  self : Self,
  registration : @http_effects.InstalledPublishedMutationRegistration,
) -> Result[NativeRegisteredEffectCheckProjection?, NativeLocalAdoptionIssue] {
  let { host, original, sites, publication_environment, visible, fund, } = self
  let document = original.document
  sites
  .declaration(
    host, original, registration, publication_environment, visible, fund,
  )
  .map(declaration => {
    declaration.map(value => {
      let (rows, mappings, connection) = value
      // An adopted Source alias can bind only the same Site, profile and checked view.
      let linked = if host.session.source_originals is Some(sources) &&
        sources.unique_input_position(original => {
          original.profile is SiteProfile(source) &&
          source.sites.any(selected => {
            selected.has_original_write_view(
              document.site_file,
              registration.source_profile,
              rows,
            )
          })
        })
        is Selected(_, _) {
        Some(connection)
      } else {
        None
      }
      MappedRows(rows, mappings, linked)
    })
  })
}

///|
fn NativeRegisteredEffectDeclarationRead::declare_linked_input(
  self : Self,
  registration : @http_effects.InstalledLinkedMutationRegistration,
) -> Result[NativeRegisteredEffectCheckProjection?, NativeLocalAdoptionIssue] {
  let { host, original, visible, fund, .. } = self
  guard original.document.linked_source is Some(linked) &&
    linked.matches(original.document.selected) &&
    host.session.linked_effect_sources.any(original => {
      physical_equal(original, linked)
    }) else {
    return Err(CustodyLost)
  }
  adopted_linked_effect_declaration(
    original, linked, registration, visible, fund,
  ).map(declaration => {
    declaration.map(value => {
      MappedRows(value.0, value.1, Some(linked.original_site.connection))
    })
  })
}

///|
priv struct NativeRegisteredEffectMappingRead {
  capture : NativeLocalJournalCapture
  original : NativeRegisteredEffectDocumentsRead
  host : NativeLocalHostConnection
  reads : NativeClientJournalReadAccess
  environment : @environment.WireEnvironment
  kind : String
  target : String
  mapping_ref : String
  mapping_cid : String
  fund : (Int64, Int64) -> Bool
}

///|
fn NativeRegisteredEffectMappingRead::select_material(
  self : Self,
  handler : @http_effects.InstalledHttpEffectRegistration,
) -> Result[NativeRegisteredHttpEffectOriginal?, NativeLocalAdoptionIssue] {
  (native_registered_http_effect_contract(handler).select_material)(self)
}

///|
fn NativeRegisteredEffectMappingRead::select_static_rows(
  self : Self,
  registration : @http_effects.InstalledCreateRegistration,
) -> Result[NativeRegisteredHttpEffectOriginal?, NativeLocalAdoptionIssue] {
  guard self.original.document.linked_source is None else {
    return Err(CustodyLost)
  }
  self
  .admit_static_row_original(registration)
  .map(original => original.map(value => RowWriteOriginal(value)))
}

///|
fn NativeRegisteredEffectMappingRead::select_saved_body(
  self : Self,
  registration : @http_effects.InstalledSavedMutationRegistration,
) -> Result[NativeRegisteredHttpEffectOriginal?, NativeLocalAdoptionIssue] {
  let {
    original,
    environment,
    host,
    target,
    mapping_ref,
    mapping_cid,
    fund,
    ..
  } = self
  registered_saved_mutation_material(
    original,
    registration,
    environment,
    host.session.source_body,
    target,
    mapping_ref,
    mapping_cid,
    fund,
  ).map(original => original.map(value => MutationWriteOriginal(value)))
}

///|
fn NativeRegisteredEffectMappingRead::select_published_rows(
  self : Self,
  registration : @http_effects.InstalledPublishedMutationRegistration,
) -> Result[NativeRegisteredHttpEffectOriginal?, NativeLocalAdoptionIssue] {
  let {
    capture,
    original,
    environment,
    host,
    kind,
    target,
    mapping_ref,
    mapping_cid,
    fund,
    ..
  } = self
  guard self.reads.published_effect_environment_funding()
    is Some(fund_publication) else {
    return Err(ConfigurationLimit)
  }
  registered_published_effect_material(
    capture,
    original,
    registration,
    environment,
    host.session.source_body,
    host.session.managed_root_path(),
    kind,
    target,
    mapping_ref,
    mapping_cid,
    fund,
    fund_publication,
  ).map(original => original.map(value => MutationWriteOriginal(value)))
}

///|
fn NativeRegisteredEffectMappingRead::select_linked_input(
  self : Self,
  registration : @http_effects.InstalledLinkedMutationRegistration,
) -> Result[NativeRegisteredHttpEffectOriginal?, NativeLocalAdoptionIssue] {
  let {
    original,
    environment,
    host,
    kind,
    target,
    mapping_ref,
    mapping_cid,
    fund,
    ..
  } = self
  guard original.document.linked_source is Some(linked) &&
    host.session.linked_effect_sources.any(original => {
      physical_equal(original, linked)
    }) else {
    return Err(CustodyLost)
  }
  guard target.has_prefix("connector://" + linked.connector_id + "/") else {
    return Ok(None)
  }
  registered_linked_effect_material(
    original, linked, registration, environment, kind, target, mapping_ref, mapping_cid,
    fund,
  ).map(original => original.map(value => MutationWriteOriginal(value)))
}

///|
priv struct NativeRegisteredEffectTargetRead {
  capture : NativeLocalJournalCapture
  registered : NativeRegisteredEffectProfileSelection
  prepared : @host.PreparedClientEffectComputation
  row : NativeRegisteredEffectHttpRow
  original : NativeLocalOperatorHttpEffectSelection
  principal : String
  fund : (Int64, Int64) -> Bool
  reads : NativeClientJournalReadAccess
}

///|
fn NativeRegisteredEffectTargetRead::verify_saved_target(
  self : Self,
) -> Result[NativeOperatorEffectReadResources, NativeLocalAdoptionIssue] {
  let { registered, row, .. } = self
  guard self.original.custody is SavedTargetEffect(registration, original) &&
    row.registration == registration &&
    row.connection == original.site.connection &&
    row.authority == original.site.authority &&
    row.operation.resource_origin == original.site.origin &&
    row.operation.credential is SecretFile(path) &&
    path == original.site.credential_environment &&
    (original.matches_target)(registered.saved_member.saved_target(row)) else {
    return Err(CustodyLost)
  }
  Ok(default_operator_effect_read_resources)
}

///|
fn NativeRegisteredEffectTargetRead::verify_linked_target(
  self : Self,
) -> Result[NativeOperatorEffectReadResources, NativeLocalAdoptionIssue] {
  guard self.original.custody is LinkedSourceEffect(linked) &&
    self.registered.saved_mutation_row is Some(_) &&
    self.registered.documents.linked_source is Some(original) &&
    physical_equal(original, linked) else {
    return Err(CustodyLost)
  }
  Ok(default_operator_effect_read_resources)
}

///|
fn NativeRegisteredEffectTargetRead::verify_static_target(
  self : Self,
  create : @http_effects.InstalledCreateRegistration,
) -> Result[NativeOperatorEffectReadResources, NativeLocalAdoptionIssue] {
  let { registered, prepared, row, original, fund, .. } = self
  let saved_member = registered.saved_member
  guard original.custody
    is AdmittedRowsEffect(registration, profile, site, fields) &&
    registration == registered.documents.registration &&
    site.matches_registered_row(row) &&
    (create.target)({
      profile,
      site: { origin: site.origin, fields, },
      resource: row.resource,
    })
    is Some(target) else {
    return Err(CustodyLost)
  }
  let environment = @checked.effect_program_static_environment(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  registered_effect_original_mapping(
    environment,
    saved_member.mapping,
    saved_member.mapping_cid,
    saved_member.target,
    original.profile.body.length(),
    fund,
  ).bind(mapping => {
    if (target.owns_mapping)(mapping) {
      Ok({ target: target.read_resource, missing_target: None, })
    } else {
      Err(CustodyLost)
    }
  })
}

///|
priv struct NativeRegisteredPublishedSiteOriginal {
  profile : @http_effects.InstalledHttpEffectPublishedProfile
  site : NativeLocalRegisteredEffectSite
}

///|
/// Admit the published profile and its Site using the current borrowed files.
/// Check, request material and saved-target restoration use this same binding.
fn read_adopted_published_effect_site(
  original : NativeRegisteredEffectDocumentsRead,
  registration : @http_effects.InstalledPublishedMutationRegistration,
  account : Bytes,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeRegisteredPublishedSiteOriginal, NativeLocalAdoptionIssue] {
  guard original.account_profile(account) is Some(cursor) &&
    original.published is Some(profile) else {
    return Err(CustodyLost)
  }
  read_registered_published_site(
    original.document.registration,
    registration,
    cursor,
    profile,
    () => original.site_in_read(fund),
  )
}

///|
fn read_registered_published_site(
  name : String,
  registration : @http_effects.InstalledPublishedMutationRegistration,
  cursor : @decode.Cursor,
  profile : @http_effects.InstalledHttpEffectPublishedProfile,
  read_site : () -> Result[@decode.Cursor, NativeLocalAdoptionIssue],
) -> Result[NativeRegisteredPublishedSiteOriginal, NativeLocalAdoptionIssue] {
  guard @http_sources.installed_http_source_registration(
      registration.source_profile,
    )
    is Some(source) &&
    source.name == name else {
    return Err(CustodyLost)
  }
  read_site()
  .bind(site => {
    admit_local_registered_effect_site(
      source,
      profile.connector_id,
      cursor,
      site,
    )
  })
  .map(site => { profile, site, })
}

///|
fn NativeRegisteredPublishedSiteOriginal::publication_input(
  self : Self,
  publication : NativeLocalSelectedFile,
  read_publication : () -> Result[@decode.Cursor, NativeLocalAdoptionIssue],
  principal : String,
  publication_environment : @installed_effect.InstalledHttpEffectPublicationEnvironment,
  managed_root : String?,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @installed_effect.InstalledHttpEffectPublishedOriginalInput,
  NativeLocalAdoptionIssue,
] {
  let credential = self.site.site.credential
  read_publication().map(published => {
    connector_id: self.profile.connector_id,
    writes: self.profile.writes,
    site: self.site.publication_site(principal),
    publication: published,
    publication_bytes: publication.body,
    publication_environment,
    project_scope: managed_root.map(root => {
      managed_root: root,
      issuer: credential.issuer,
      signing_key: credential.signing_key,
    }),
    fund,
  })
}

///|
fn NativeRegisteredEffectTargetRead::verify_published_target(
  self : Self,
  mutation : @http_effects.InstalledPublishedMutationRegistration,
) -> Result[NativeOperatorEffectReadResources, NativeLocalAdoptionIssue] {
  let {
    capture,
    registered,
    prepared,
    row,
    original: { site, publication, custody, .. },
    principal,
    fund,
    reads,
  } = self
  let saved_member = registered.saved_member
  let registration = registered.documents.registration
  let candidate = @host.prepared_client_effect_computation_candidate(prepared)
  let environment = @checked.effect_program_static_environment(candidate)
  guard custody is AdmittedPublishedEffect(admitted, cursor, profile) &&
    admitted == registration else {
    return Err(CustodyLost)
  }
  read_registered_published_site(registration, mutation, cursor, profile, () => {
    local_operator_http_effect_cursor(site.body, fund)
  }).bind(original => {
    let profile = original.profile
    let site = original.site.site
    let credential = site.credential
    guard original.site.connection == row.connection &&
      credential.issuer == row.authority &&
      site.origin == row.operation.resource_origin else {
      return Err(CustodyLost)
    }
    guard mutation.admit_target is Some(admit_target) else {
      guard row.profile_selection.bind(profile => profile.saved_mutation_row)
        is Some(_) else {
        return Err(CustodyLost)
      }
      return Ok(default_operator_effect_read_resources)
    }
    let headers = @checked.effect_program_static_headers(candidate)
    guard @syntax.effect_header_at(headers, saved_member.member_index)
      is Some(header) &&
      @host.client_effect_member_descriptor(
        prepared,
        @syntax.effect_header_stage(header),
        @syntax.effect_header_id(header),
        10000,
      )
      is Ok(descriptor) &&
      saved_member.matches_publication_descriptor(descriptor) &&
      saved_member.target ==
      "connector://" + profile.connector_id + "/" + row.resource else {
      return Err(CustodyLost)
    }
    guard reads.published_effect_environment_funding() is Some(fund_publication) else {
      return Err(ConfigurationLimit)
    }
    original
    .publication_input(
      publication,
      () => local_operator_http_effect_cursor(publication.body, fund),
      principal,
      capture.published_effect_environment_in_original_read(fund_publication),
      None,
      fund,
    )
    .bind(input => {
      admit_target({
        original: input,
        operation: row.operation.operation,
        path: row.operation.path,
        environment,
        members_match: matches => {
          matches(
            saved_member.kind,
            saved_member.mapping,
            saved_member.mapping_cid,
          )
        },
      })
      .map_err(local_effect_declaration_issue)
      .map(missing_target => { target: None, missing_target, })
    })
  })
}

///|
/// Read the saved row-write envelope before lending it to the selected
/// registration. The checked Mapping and exact saved binding are still
/// required before recovery can use the selected installation.
fn NativeLocalJournalCapture::select_registered_saved_row_in_original_read(
  self : Self,
  documents : NativeRegisteredEffectDocumentLoan,
  saved_member : NativeRegisteredEffectRecoveryMember,
  evidence : NativeEffectApplicationEvidence,
  recovery : @host.EffectConnectorRecovery,
) -> Result[
  NativeRegisteredEffectSavedCreateMaterial?,
  NativeLocalAdoptionIssue,
] {
  guard @http_effects.installed_http_effect_accepts_saved_row_wire(
    saved_member.kind,
    recovery.kind,
  ) else {
    return Ok(None)
  }
  guard @sha.text_hex(recovery.wire).map(digest => "sha256:" + digest) ==
    Ok(recovery.observation_cid) else {
    return Err(CustodyLost)
  }
  let (record, registration, runtime_bundle_cid) = match
    self.with_current_adoption_material_in_original_read((_, _, operations) => {
      guard operations.reads.http_effect_original_funding() is Some(fund) else {
        return Err(ConfigurationLimit)
      }
      registered_effect_recovery_cursor(
        recovery.wire,
        evidence.wire_limits,
        fund,
      ).bind(record => {
        guard @decode.elements(record) is Ok([binding, _, runtime]) &&
          @decode.element_at(binding, 0) is Some(registration) &&
          @decode.text(registration) is Ok(registration) &&
          @decode.text(runtime) is Ok(runtime) &&
          @connector.valid_content_cid(runtime) else {
          return Err(CustodyLost)
        }
        Ok((record, registration, runtime))
      })
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @http_effects.installed_http_effect_owns_saved_row_wire(
    registration,
    saved_member.kind,
    recovery.kind,
  ) else {
    return Ok(None)
  }
  let original : NativeRegisteredSavedRowRead = {
    capture: self,
    documents,
    saved_member,
    evidence,
    record,
    registration,
    runtime_bundle_cid,
  }
  original.restore().map(material => Some(material))
}

///|
priv struct NativeRegisteredSavedRowRead {
  capture : NativeLocalJournalCapture
  documents : NativeRegisteredEffectDocumentLoan
  saved_member : NativeRegisteredEffectRecoveryMember
  evidence : NativeEffectApplicationEvidence
  record : @decode.Cursor
  registration : String
  runtime_bundle_cid : String
}

///|
fn NativeRegisteredSavedRowRead::restore(
  self : Self,
) -> Result[NativeRegisteredEffectSavedCreateMaterial, NativeLocalAdoptionIssue] {
  let {
    capture,
    documents,
    saved_member,
    evidence,
    record,
    registration,
    runtime_bundle_cid,
  } = self
  capture
  .select_registered_http_effect_in_original_read(
    documents,
    evidence.materials.prepared,
    saved_member.kind,
    saved_member.target,
    saved_member.mapping,
    saved_member.mapping_cid,
    saved_row=Some((registration, saved_member.binding_cid)),
  )
  .bind(selected => {
    guard selected is Some(RowWriteOriginal({ installation, codec, site, .. })) else {
      return Err(CustodyLost)
    }
    Ok({
      registration,
      profile: {
        documents: installation,
        saved_member,
        saved_mutation_row: None,
        member_read_matches: None,
      },
      codec,
      site,
      recovery: record,
      runtime_bundle_cid,
    })
  })
}

///|
/// One contract for installation, declaration, content selection, and target
/// verification. Each closure borrows the current Host Read, never a grant or
/// a second interpretation of the Mapping.
priv struct NativeRegisteredHttpEffectContract {
  admit : (NativeRegisteredEffectInstallationRead) -> Result[
    NativeLocalOperatorHttpEffectSelection,
    NativeLocalAdoptionIssue,
  ]
  project_declaration : (NativeRegisteredEffectDeclarationRead) -> Result[
    NativeRegisteredEffectCheckProjection?,
    NativeLocalAdoptionIssue,
  ]
  select_material : (NativeRegisteredEffectMappingRead) -> Result[
    NativeRegisteredHttpEffectOriginal?,
    NativeLocalAdoptionIssue,
  ]
  verify_target : (NativeRegisteredEffectTargetRead) -> Result[
    NativeOperatorEffectReadResources,
    NativeLocalAdoptionIssue,
  ]
}

///|
fn native_registered_http_effect_contract(
  handler : @http_effects.InstalledHttpEffectRegistration,
) -> NativeRegisteredHttpEffectContract {
  handler.adapt(
    static_rows=registered => {
      admit: input => input.admit_static_rows(registered),
      project_declaration: input => input.declare_static_rows(registered),
      select_material: input => input.select_static_rows(registered),
      verify_target: input => input.verify_static_target(registered),
    },
    saved_body=registered => {
      admit: input => input.admit_saved_body(registered),
      project_declaration: input => input.declare_saved_body(registered),
      select_material: input => input.select_saved_body(registered),
      verify_target: input => input.verify_saved_target(),
    },
    published_rows=registered => {
      admit: input => input.admit_published_rows(registered),
      project_declaration: input => input.declare_published_rows(registered),
      select_material: input => input.select_published_rows(registered),
      verify_target: input => input.verify_published_target(registered),
    },
    linked_input=registered => {
      admit: input => input.admit_linked_input(registered),
      project_declaration: input => input.declare_linked_input(registered),
      select_material: input => input.select_linked_input(registered),
      verify_target: input => input.verify_linked_target(),
    },
  )
}
