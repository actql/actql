///|
/// Only the adopted policy is needed to construct the registration's
/// declaration. Model and Calendar checkers belong to the Request's exact wire.
pub fn NativeLocalJournalCapture::configured_effect_site_seed_in_original_read(
  self : Self,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard self.retained_operator_settings() is Some((_, name, evidence)) else {
    return Err(CustodyLost)
  }
  self
  .read_adopted_check_wire_in_original_read(name, evidence)
  .bind(wire => self.project_effect_check_wire_in_original_read(wire, None))
  .map(pair => pair.0)
}

///|
/// The Request contributes its original adopted wire. The visible Site
/// contributes declaration DATA while its exact publication remains borrowed.
pub fn NativeLocalJournalCapture::admit_effect_check_environment_in_original_read(
  self : Self,
  context : NativeLocalAdoptedRequestEnvironment,
  declaration : @checked.CheckEnvironment,
) -> Result[NativeLocalAdoptedRequestEnvironment, NativeLocalAdoptionIssue] {
  guard (
      context.source is None ||
      context.source.bind(source => source.https_site()) is Some(_)
    ) &&
    self.retained_operator_settings() is Some(_) else {
    return Err(CustodyLost)
  }
  self
  .extend_effect_check_environment_in_original_read(
    context.environment,
    @checked.checking_environment_wire(declaration),
  )
  .map(environment => { ..context, environment, })
}

///|
fn NativeLocalJournalCapture::extend_effect_check_environment_in_original_read(
  self : Self,
  base : @checked.CheckEnvironment,
  declaration : @environment.WireEnvironment,
) -> Result[@checked.CheckEnvironment, NativeLocalAdoptionIssue] {
  self
  .project_effect_check_wire_in_original_read(
    @checked.checking_environment_wire(base),
    Some(declaration),
  )
  .bind(pair => self.admit_adopted_wire_text_in_original_read(pair.0, pair.1))
  .bind(wire => self.extend_adopted_checker_in_original_read(base, wire))
}

///|
fn NativeLocalJournalCapture::project_effect_check_wire_in_original_read(
  self : Self,
  base : @environment.WireEnvironment,
  declaration : @environment.WireEnvironment?,
) -> Result[(String, String), NativeLocalAdoptionIssue] {
  let (base_bytes, base_nodes, base_depth) = @environment.emission_geometry(
    base,
  )
  let (added_bytes, added_nodes, added_depth) = declaration
    .map(@environment.emission_geometry)
    .unwrap_or((0, 0, 0))
  // The joined wire retains the adopted envelope and copies only members
  // of the declaration; both complete originals bound the resulting writer.
  let bytes = base_bytes.to_int64() + added_bytes.to_int64()
  let nodes = base_nodes.to_int64() + added_nodes.to_int64()
  let depth = Int32::max(base_depth, added_depth)
  guard bytes < 2147483647L && nodes < 2147483647L else {
    return Err(ConfigurationLimit)
  }
  let bytes = bytes.to_int()
  let nodes = nodes.to_int()
  guard @environment.installed_effect_environment_projection_extent(
      bytes,
      nodes,
      depth,
      manifest_merge=declaration is Some(_),
    ).bind(extent => {
      @execution.preparation_representation_cost(
        native_model_http_metadata_units(extent),
      )
    })
    is Some(working) &&
    @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: bytes.to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    self.fund_saved_result_read_metadata(retained, working) else {
    return Err(ConfigurationLimit)
  }
  @environment.project_installed_effect_environment(base, declaration, {
    max_bytes: bytes,
    max_nodes: nodes,
    max_depth: depth,
    max_members: nodes,
  }).map_err(_ => CustodyLost)
}

///|
pub struct NativeLocalRegisteredEffectCheck {
  priv source_environment : @checked.CheckEnvironment
  environment : @checked.CheckEnvironment
  registered_mappings : @local_input.RegisteredEffectCheckMappings
  priv linked : Map[Int32, NativeLocalLinkedTargets]
  priv source_sites : (NativeLocalReadMetadata, NativeLocalPublishedEffectSites)?
}

///|
pub fn NativeLocalRegisteredEffectCheck::without_mappings(
  environment : @checked.CheckEnvironment,
) -> Self {
  empty_registered_effect_check(environment, environment, None)
}

///|
/// An empty Mapping list can still have a checked publication. A caller
/// without the original Read cannot certify that no Effect was selected.
fn empty_registered_effect_check(
  source_environment : @checked.CheckEnvironment,
  environment : @checked.CheckEnvironment,
  source_sites : (NativeLocalReadMetadata, NativeLocalPublishedEffectSites)?,
) -> NativeLocalRegisteredEffectCheck {
  {
    source_environment,
    environment,
    registered_mappings: @local_input.RegisteredEffectCheckMappings::empty(),
    linked: Map([]),
    source_sites,
  }
}

///|
fn local_effect_declaration_issue(
  issue : @installed_effect.InstalledHttpEffectDeclarationIssue,
) -> NativeLocalAdoptionIssue {
  match issue {
    ConfigurationCapacity => ConfigurationLimit
    InvalidConfiguration | RefusedWriteValue(..) => CustodyLost
  }
}

///|
fn adopted_linked_effect_declaration(
  documents : NativeRegisteredEffectDocumentsRead,
  linked : NativeLocalLinkedEffectSource,
  registration : @http_effects.InstalledLinkedMutationRegistration,
  visible : (String, String) -> Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[(@rows.RowDeclaration, Array[String])?, NativeLocalAdoptionIssue] {
  registration.original.adapt(
    source=original => {
      read_registered_source_mutation(documents, linked, fund).bind(material => {
        (original.declaration)(
          material.effect,
          linked.path,
          material.source,
          linked.read_resources.0,
          resource => visible(material.site.connection, resource),
        ).map_err(local_effect_declaration_issue)
      })
    },
    published=original => {
      documents
      .profile_in_read(fund)
      .bind(profile => {
        documents
        .linked_profile_in_read(linked, fund)
        .bind(source => {
          documents
          .publication_in_read(fund)
          .bind(metadata => {
            (original.declaration)(
              profile,
              source,
              metadata,
              linked.original_site.origin,
              resource => visible(linked.original_site.connection, resource),
              fund,
            ).map_err(local_effect_declaration_issue)
          })
        })
      })
    },
  )
}

///|
priv struct NativeRegisteredPublishedOriginal {
  site : NativeLocalRegisteredEffectSite
  input : @installed_effect.InstalledHttpEffectPublishedOriginalInput
}

///|
fn adopted_published_effect_original(
  publication_environment : @installed_effect.InstalledHttpEffectPublicationEnvironment,
  documents : NativeRegisteredEffectDocumentsRead,
  registration : @http_effects.InstalledPublishedMutationRegistration,
  account : Bytes,
  managed_root : String?,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeRegisteredPublishedOriginal, NativeLocalAdoptionIssue] {
  read_adopted_published_effect_site(documents, registration, account, fund).bind(original => {
      original
      .publication_input(
        documents.files.2,
        () => documents.publication_in_read(fund),
        documents.document.principal,
        publication_environment,
        managed_root,
        fund,
      )
      .map(input => { site: original.site, input, })
    },
  )
}

///|
/// The shared installer constructs registered write declarations from the
/// same adopted documents that will be selected again for planning and replay.
pub fn NativeLocalJournalCapture::registered_effect_check_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  environment : @checked.CheckEnvironment,
  visible : (String, String) -> Bool,
  observing~ : Bool = false,
) -> Result[NativeLocalRegisteredEffectCheck, NativeLocalAdoptionIssue] {
  let read = match self.opening {
    JournalAcquired(host) if host.session.source_originals.bind(
        NativeLocalInstalledSources::https_site,
      )
      is Some(_) => {
      guard self.effect_site_read_owner() is Some(owner) else {
        return Err(CustodyLost)
      }
      Some(owner)
    }
    _ => None
  }
  self.with_registered_effect_documents_in_original_read(
    NativeRegisteredEffectDocumentLoan::open(),
    () => {
      empty_registered_effect_check(
        environment,
        environment,
        read.map(owner => (owner, NoPublishedSites)),
      )
    },
    (host, material, operations, fund, documents) => {
      let documents = documents.filter(document => {
        document.document.registered_profile() is Some(_)
      })
      if documents.is_empty() {
        return Ok(
          empty_registered_effect_check(
            environment,
            environment,
            read.map(owner => (owner, NoPublishedSites)),
          ),
        )
      }
      let (sites, publication_environment) = match
        self.prepare_published_effect_sites(
          documents,
          host,
          read.map(_ => material),
          runtime,
          fund,
          operations.reads,
        ) {
        Ok(prepared) => prepared
        Err(issue) => return Err(issue)
      }
      let source_sites = read.map(owner => (owner, sites))
      let declarations = Array(capacity=documents.length())
      let mutation_declarations = Array(capacity=documents.length())
      let linked_targets : Map[Int32, NativeLocalLinkedTargets] = Map([])
      let mut adopted_environment = environment
      for original in documents {
        let document = original.document
        let input : NativeRegisteredEffectDeclarationRead = {
          host,
          original,
          sites,
          publication_environment,
          visible,
          fund,
        }
        match input.project_declaration() {
          Ok(Some(DeclaredRows(rows, mappings))) =>
            declarations.push((rows, mappings))
          Ok(Some(MappedRows(rows, mappings, source_connection))) => {
            if source_connection is Some(connection) {
              guard native_linked_target_inventory_cost(mappings.length())
                is Some(cost) &&
                fund(cost, cost) else {
                return Err(ConfigurationLimit)
              }
              linked_targets[mutation_declarations.length()] = {
                capture: self,
                manifest_cid: host.session.settings.manifest_cid,
                principal: document.principal,
                connection,
                site_file: document.site_file,
                declaration: rows,
                mappings: Array(capacity=mappings.length()),
                targets: Map([]),
              }
            }
            mutation_declarations.push((rows, mappings))
          }
          Ok(Some(DeclaredEnvironment(saved))) => {
            let original = @checked.checking_environment_wire(
              adopted_environment,
            )
            if @environment.cid(original) != @environment.cid(saved) {
              match
                self.extend_effect_check_environment_in_original_read(
                  adopted_environment, saved,
                ) {
                Ok(projected) => adopted_environment = projected
                Err(issue) => return Err(issue)
              }
            }
          }
          Ok(None) => ()
          Err(issue) => return Err(issue)
        }
      }
      if declarations.is_empty() && mutation_declarations.is_empty() {
        return Ok(
          empty_registered_effect_check(
            environment, adopted_environment, source_sites,
          ),
        )
      }
      let registered_mappings : @local_input.RegisteredEffectCheckMappings = if observing {
        let mut create_count = 0L
        let mut mutation_count = 0L
        for (_, mappings) in declarations {
          create_count += mappings.length().to_int64()
        }
        for (_, mappings) in mutation_declarations {
          mutation_count += mappings.length().to_int64()
        }
        guard @execution.preparation_array_representation(
            2L,
            create_count + mutation_count,
            false,
          )
          is Some(arrays) &&
          @execution.preparation_representation_cost({
            ..arrays,
            // The two Mapping arrays and the visible Command map.
            record_headers: arrays.record_headers + 3L,
            reference_slots: arrays.reference_slots + 6L,
          })
          is Some(bytes) &&
          fund(bytes, bytes) else {
          return Err(ConfigurationLimit)
        }
        let creates = Array(capacity=create_count.to_int())
        for (_, mappings) in declarations {
          for mapping in mappings {
            creates.push(mapping.mapping_cid)
          }
        }
        {
          creates,
          mutations: Array(capacity=mutation_count.to_int()),
          commands: Map([]),
        }
      } else {
        @local_input.RegisteredEffectCheckMappings::empty()
      }
      native_local_file_check_environment(
        adopted_environment,
        [],
        None,
        registered=declarations,
        linked=mutation_declarations,
        observe_registered_command=if observing {
          Some((reference, cid) => {
            // Retain the selected command strings with the map entry while
            // building this Check. Never scan or reparse the Catalog here.
            guard @execution.preparation_representation_cost({
                record_headers: 3L,
                reference_slots: 6L,
                scalar_words: 4L,
                owned_utf16_units: reference.length().to_int64() +
                cid.length().to_int64(),
                owned_wire_bytes: 0L,
              })
              is Some(bytes) &&
              fund(bytes, bytes) else {
              return false
            }
            registered_mappings.commands[reference] = cid
            true
          })
        } else {
          None
        },
        observe_linked_mapping=if observing || !linked_targets.is_empty() {
          Some((index, cid, target) => {
            if observing {
              registered_mappings.mutations.push(cid)
            }
            if linked_targets.get(index) is Some(linked) {
              linked.mappings.push(Json::string(cid))
              linked.targets[target] = true
            }
          })
        } else {
          None
        },
      )
      .map(projected => {
        source_environment: environment,
        environment: projected,
        registered_mappings,
        linked: linked_targets,
        source_sites,
      })
      .map_err(issue => {
        match issue {
          Funding => ConfigurationLimit
          _ => CustodyLost
        }
      })
    },
  )
}

///|
pub fn NativeLocalJournalCapture::registered_effect_request_environment_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  context : NativeLocalAdoptedRequestEnvironment,
  visible : (String, String) -> Bool,
  observe_mappings~ : ((@local_input.RegisteredEffectCheckMappings) -> Unit)? = None,
) -> Result[NativeLocalAdoptedRequestEnvironment, NativeLocalAdoptionIssue] {
  self
  .registered_effect_check_in_original_read(
    runtime,
    context.environment,
    visible,
    observing=observe_mappings is Some(_),
  )
  .map(effect => {
    if observe_mappings is Some(observe) {
      observe(effect.registered_mappings)
    }
    {
      ..context,
      environment: effect.environment,
      registered_effect: Some(effect),
    }
  })
}

///|
fn NativeClientJournalReadAccess::published_effect_environment_funding(
  self : Self,
) -> ((Int64, Int64) -> Bool)? {
  self.before_metadata_construction.map(prepare => {
    (working, placement) => prepare(0L, working, placement) is Ok(_)
  })
}

///|
/// The sealed Runtime supplies the same base as the publisher. The adopted
/// Request environment can add Query and Model declarations independently.
fn NativeLocalJournalCapture::published_effect_environment_in_original_read(
  self : Self,
  placement_funding : (Int64, Int64) -> Bool,
) -> @installed_effect.InstalledHttpEffectPublicationEnvironment {
  (declaration, mappings) => {
    guard self.opening is JournalAcquired(host) &&
      host.packaged_runtime is Some(runtime) else {
      return Err(InvalidConfiguration)
    }
    native_local_published_effect_environment(
      runtime.installed_assets.0.environment,
      placement_funding,
      declaration,
      mappings,
    )
  }
}

///|
fn native_local_published_effect_environment(
  original : String,
  fund : (Int64, Int64) -> Bool,
  declaration : @rows.RowDeclaration,
  mappings : Array[String],
) -> Result[String, @installed_effect.InstalledHttpEffectDeclarationIssue] {
  let mut units = original.length().to_int64() +
    declaration.catalog.length().to_int64() +
    declaration.manifest_entry.length().to_int64()
  for bodies in [declaration.contracts, declaration.view_bodies, mappings] {
    for body in bodies {
      units += body.length().to_int64()
    }
  }
  // The two generated evidence members use the existing RowDeclaration
  // writers (4,096 bytes each). They are live with the composed Environment.
  let bounds = Int64::min(
    local_project_mock_relation_wire_bytes.to_int64(),
    3L * units + 8192L * declaration.views.length().to_int64(),
  )
  let bytes = bounds.to_int()
  let nodes = Int32::min(local_project_mock_relation_wire_nodes, bytes)
  guard @environment.installed_effect_environment_projection_extent(
      bytes,
      nodes,
      local_project_mock_relation_wire_depth,
      manifest_merge=true,
    )
    is Some(writer) &&
    @model.portable_model_http_configuration_construction_extent(
      bytes,
      4000000,
      nodes,
      64,
      normalize_keys=true,
    )
    is Some(parser) else {
    return Err(ConfigurationCapacity)
  }
  let writer = native_model_http_metadata_units(writer)
  // The writer and parser inventories overlap in the original Read ledger.
  // Each text buffer, array, record and wire buffer has its own backing span.
  guard @execution.compose_preparation_representation([writer, parser]).bind(
      @execution.preparation_representation_cost,
    )
    is Some(working) &&
    native_read_construction_placement(writer) is Some(writer_placement) &&
    native_read_construction_placement(parser) is Some(parser_placement) &&
    fund(working, Int64::max(writer_placement, parser_placement)) else {
    return Err(ConfigurationCapacity)
  }
  let document = @json.parse(original) catch {
    _ => return Err(InvalidConfiguration)
  }
  guard document is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(evidence)) &&
    admit_native_local_check_environment(original, evidence) is Some(base) &&
    native_local_effect_publication_environment_cid(base, declaration, mappings)
    is Some(cid) else {
    return Err(InvalidConfiguration)
  }
  Ok(cid)
}

///|
/// Compare the non-secret identity of the two admitted roles, including the
/// connection fields declared by the registration. Paths to the profiles,
/// JSON field order and operation-specific invocation IDs are not selectors.
fn NativeLocalRegisteredEffectSite::matches_source(
  self : Self,
  site : @local.InstalledHttpSourceSite,
  fields : Map[String, @decode.Cursor],
  connection : String,
) -> Bool {
  let source = site.credential
  let effect = self.site.credential
  guard connection == self.connection &&
    site.origin == self.site.origin &&
    site.ca_path == self.site.ca_path &&
    source.namespace_id == effect.namespace_id &&
    source.environment == effect.environment &&
    source.site_key == effect.site_key &&
    source.site_generation == effect.site_generation &&
    source.issuer == effect.issuer &&
    source.signing_key == effect.signing_key &&
    source.signing_key_path == effect.signing_key_path &&
    fields.length() == self.fields.length() else {
    return false
  }
  for name, value in fields {
    guard self.fields.get(name) is Some(original) &&
      @decode.compare_values(original, value) is Some((true, _)) else {
      return false
    }
  }
  true
}
