///|
/// The original Checker and its admitted SQL-facing Local file publication.
pub struct ClientProjectLocalFileCheck {
  environment : @checked.CheckEnvironment
  publication : String
  scope_cid : String
  prepared : @source_publication.PreparedPublishedQueryEnvironment
  retained_bytes : Int64
  priv catalogs : Array[ClientProjectLocalFileCatalog]
  priv account : @authorization.AdmittedAccountConfiguration
  priv principal : String
}

///|
/// A writable member supplied by the installed Effect owner. The same
/// Catalog supplies the Mapping, resource and command in both Check and Run.
pub struct ClientProjectLocalFileStoreTarget {
  priv catalog : ClientProjectLocalFileCatalog
  priv mapping_wire : String
  priv target : @row_host.LocalFileStoreTargetIdentity
  priv binding_cid : String
  priv owner_cid : String
}

///|
pub fn ClientProjectLocalFileCatalog::select_store_target(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
  binding_cid : String,
  owner_cid : String,
) -> ClientProjectLocalFileStoreTarget? {
  let declaration = self.declaration
  guard local_file_store_allowed(
      account,
      principal,
      self.project_files.connection,
    ) &&
    valid_client_request_cid(binding_cid) &&
    valid_client_request_cid(owner_cid) &&
    @row_host.local_file_store_declaration_wires(declaration)
    is Some((_, mapping_wire, _)) &&
    @row_host.local_file_store_target_identity(declaration) is Some(target) else {
    return None
  }
  Some({ catalog: self, mapping_wire, target, binding_cid, owner_cid, })
}

///|
fn local_file_store_allowed(
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
  connection : String,
) -> Bool {
  @authorization.evaluate_account(
    account,
    client_project_local_file_store_access(principal, connection),
  )
  is Allow(_)
}

///|
/// The original Local Files write tuple. A Source read cannot supply it.
pub fn client_project_local_file_store_access(
  principal : String,
  connection : String,
) -> @authorization.AccessTuple {
  { principal, connection, resource: "files", operation: "files.write", }
}

///|
fn ClientProjectLocalFileStoreTarget::publication_entry(self : Self) -> Json {
  {
    "name": Json::string(self.catalog.project_files.connection + ".files"),
    "targetRef": Json::string(self.target.target_ref),
    "installationBindingCid": Json::string(self.binding_cid),
    "installationOwnerCid": Json::string(self.owner_cid),
  }
}

///|
pub(all) struct ClientProjectReadSource {
  query_alias : String
  connection : String
  declaration : @row_host.RowDeclaration
  short_listing_alias : Bool
}

///|
pub struct ClientProjectReadCheck {
  environment : @checked.CheckEnvironment
  publication : String
  scope_cid : String
  prepared : @source_publication.PreparedPublishedQueryEnvironment
  retained_bytes : Int64
}

///|
#derive(Debug)
pub(all) enum ClientProjectLocalFileCheckIssue {
  InvalidCatalog
  ConstructionQuote
  InvalidCheckEnvironment
  InvalidPublication
  PublicationLimit
  PublicationAlias
  Publication
}

///|
/// Quote generated aliases before projecting any Account-visible member. This
/// includes the extra short listing alias and repeated names and references in
/// the publication wire and in its independent audience preimage.
fn[T] project_read_check_alias_inventory(
  catalogs : Array[T],
  bind : (T) -> ClientProjectReadSource,
  store_targets : Array[ClientProjectLocalFileStoreTarget],
) -> @execution.PreparationRepresentationUnits? {
  let mut aliases = 0L
  let mut bytes = 256L
  for original in catalogs {
    let catalog = bind(original)
    let alias_units = catalog.query_alias.length().to_int64()
    for view in catalog.declaration.views {
      let copies = if catalog.short_listing_alias && view.resource == "files" {
        2L
      } else {
        1L
      }
      aliases += copies
      bytes += copies *
        (
          256L +
          6L *
          (
            alias_units +
            view.resource.length().to_int64() +
            view.source_ref.length().to_int64()
          )
        )
    }
  }
  for target in store_targets {
    aliases += 1L
    bytes += 384L +
      6L *
      (
        target.catalog.project_files.connection.length().to_int64() +
        target.target.target_ref.length().to_int64() +
        target.binding_cid.length().to_int64() +
        target.owner_cid.length().to_int64()
      )
  }
  let nodes = 4L +
    5L * aliases +
    (if store_targets.is_empty() { 0L } else { 2L })
  guard bytes <= 4000000L && nodes <= 400000L else { return None }
  mock_check_repeated_codec_inventory(bytes.to_int(), nodes.to_int(), aliases)
}

///|
/// The visibility decision names the same connection and declared resource.
/// Resource aliases, roots, and other connections supply no Account fact.
fn[T] project_read_check_aliases(
  catalogs : Array[T],
  bind : (T) -> ClientProjectReadSource,
  account_for : (T) -> @authorization.AdmittedAccountConfiguration,
  principal : String,
  visible : (String, String) -> Bool,
) -> Array[Json] {
  let aliases : Array[Json] = []
  for original in catalogs {
    let catalog = bind(original)
    let account = account_for(original)
    let connection = catalog.connection
    for view in catalog.declaration.views {
      guard @authorization.evaluate_account(account, {
          principal,
          connection,
          resource: view.resource,
          operation: "read",
        })
        is Allow(_) &&
        visible(connection, view.resource) else {
        continue
      }
      let name = catalog.query_alias + "." + view.resource
      aliases.push(local_file_check_alias(name, view))
      if catalog.short_listing_alias && view.resource == "files" {
        aliases.push(local_file_check_alias(catalog.query_alias, view))
      }
    }
  }
  aliases
}

///|
fn local_file_check_alias(
  name : String,
  view : @row_host.RowDeclaredView,
) -> Json {
  {
    "name": Json::string(name),
    "sourceRef": Json::string(view.source_ref),
    "sourceViewContractCid": Json::string(view.view_cid),
    "schemaContractCid": Json::string(view.carrier_schema_cid),
  }
}

///|
/// Assemble and admit the exact selected Local Catalog under the caller's
/// current checking and capacity owner. This projects the ordinary Account
/// read audience. It neither starts a physical Source nor issues a Run grant.
pub fn[E] prepare_funded_client_project_local_file_check(
  base : @checked.CheckEnvironment,
  catalogs : Array[ClientProjectLocalFileCatalog],
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
  prepare : (@execution.PreparationRepresentationUnits) -> Result[Unit, E],
  invalid : (ClientProjectLocalFileCheckIssue) -> E,
  visible~ : (String, String) -> Bool = (_, _) => true,
  lookup_policy~ : Json? = None,
  prepare_working~ : ((
    @execution.PreparationRepresentationUnits,
    @execution.PreparationRepresentationUnits,
  ) -> Result[Unit, E])? = None,
  store_targets~ : Array[ClientProjectLocalFileStoreTarget] = [],
) -> Result[ClientProjectLocalFileCheck, E] {
  prepare_funded_client_project_read_check(
    base,
    catalogs,
    catalog => {
      let connection = catalog.project_files.connection
      {
        query_alias: connection,
        connection,
        declaration: catalog.declaration,
        short_listing_alias: true,
      }
    },
    _ => account,
    principal,
    prepare,
    invalid,
    visible~,
    lookup_policy~,
    prepare_working~,
    store_targets~,
  ).map(check => {
    environment: check.environment,
    publication: check.publication,
    scope_cid: check.scope_cid,
    prepared: check.prepared,
    retained_bytes: check.retained_bytes,
    catalogs: catalogs.copy(),
    account,
    principal,
  })
}

///|
/// Assemble the exact accepted declarations and their Account-visible aliases.
/// Query aliases and the physical grant connection come from separate inputs.
/// The adopted Source lends the Account that controls its read audience.
pub fn[T, E] prepare_funded_client_project_read_check(
  base : @checked.CheckEnvironment,
  catalogs : Array[T],
  bind : (T) -> ClientProjectReadSource,
  account_for : (T) -> @authorization.AdmittedAccountConfiguration,
  principal : String,
  prepare : (@execution.PreparationRepresentationUnits) -> Result[Unit, E],
  invalid : (ClientProjectLocalFileCheckIssue) -> E,
  visible~ : (String, String) -> Bool = (_, _) => true,
  lookup_policy~ : Json? = None,
  prepare_working~ : ((
    @execution.PreparationRepresentationUnits,
    @execution.PreparationRepresentationUnits,
  ) -> Result[Unit, E])? = None,
  store_targets~ : Array[ClientProjectLocalFileStoreTarget] = [],
) -> Result[ClientProjectReadCheck, E] {
  guard !catalogs.is_empty() else { return Err(invalid(InvalidCatalog)) }
  for target in store_targets {
    guard catalogs.any(original => {
      let source = bind(original)
      physical_equal(source.declaration, target.catalog.declaration) &&
      source.connection == target.catalog.project_files.connection &&
      local_file_store_allowed(
        account_for(original),
        principal,
        source.connection,
      )
    }) else {
      return Err(invalid(InvalidCatalog))
    }
  }
  let mappings = original => {
    let declaration = bind(original).declaration
    store_targets
    .iter()
    .filter_map(target => {
      if physical_equal(declaration, target.catalog.declaration) {
        Some(target.mapping_wire)
      } else {
        None
      }
    })
  }
  guard @execution.preparation_array_representation(
      1L,
      catalogs.length().to_int64(),
      false,
    )
    is Some(catalog_vector) &&
    @execution.compose_preparation_representation([
      catalog_vector,
      {
        record_headers: 1L,
        reference_slots: 3L,
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
    ])
    is Some(source_custody) &&
    @execution.preparation_representation_cost(source_custody)
    is Some(source_custody_bytes) &&
    project_check_assembly_inventory(
      base,
      catalogs,
      catalog => bind(catalog).declaration,
      mappings,
      lookup_policy,
    )
    is Some((environment_inventory, placement_inventory)) &&
    project_read_check_alias_inventory(catalogs, bind, store_targets)
    is Some(alias_inventory) &&
    @execution.compose_preparation_representation([
      alias_inventory, source_custody,
    ])
    is Some(alias_inventory) else {
    return Err(invalid(ConstructionQuote))
  }
  let assembled_funding = match prepare_working {
    Some(fund) => fund(environment_inventory, placement_inventory)
    None => prepare(environment_inventory)
  }
  match assembled_funding {
    Ok(_) => ()
    Err(cause) => return Err(cause)
  }
  guard assemble_client_project_mock_environment(
      base,
      catalogs,
      () => lookup_policy,
      catalog => bind(catalog).declaration,
      (_, _) => Iter::empty(),
      mappings,
    )
    is Some((body, cid)) else {
    return Err(invalid(InvalidCheckEnvironment))
  }
  if prepare_working is Some(_) {
    // The assembly's parser, canonical forest and writer are finished.
    // Only these two strings and their result tuple reach alias/admission work.
    match
      prepare({
        record_headers: 3L,
        reference_slots: 2L,
        scalar_words: 0L,
        owned_utf16_units: body.length().to_int64() + cid.length().to_int64(),
        owned_wire_bytes: 0L,
      }) {
      Ok(_) => ()
      Err(cause) => return Err(cause)
    }
  }
  match prepare(alias_inventory) {
    Ok(_) => ()
    Err(cause) => return Err(cause)
  }
  let aliases = Json::array(
    project_read_check_aliases(catalogs, bind, account_for, principal, visible),
  )
  let publication_fields : Map[String, Json] = {
    "environmentCid": Json::string(cid),
    "aliases": aliases,
  }
  if !store_targets.is_empty() {
    publication_fields["storeTargets"] = Json::array(
      store_targets.map(target => target.publication_entry()),
    )
  }
  guard client_project_mock_wire(Json::object(publication_fields))
    is Ok(publication) &&
    client_project_mock_wire(aliases) is Ok(visible) else {
    return Err(invalid(InvalidPublication))
  }
  guard mock_project_check_admission_inventory(body, publication)
    is Some(admission) &&
    @execution.preparation_representation_cost(admission)
    is Some(held_admission) else {
    return Err(invalid(ConstructionQuote))
  }
  match prepare(admission) {
    Ok(_) => ()
    Err(cause) => return Err(cause)
  }
  // The Local merge does not add, remove or rewrite Model Task contracts.
  // A selected Model base carries the exact extra checked contract inventory.
  let base_wire = @checked.checking_environment_wire(base)
  let task_inventory = if @environment.member_count(
      base_wire,
      ModelTaskContracts,
    ) ==
    0 {
    None
  } else {
    guard @environment.model_tasks_admission_construction_extent(base_wire)
      is Some(inventory) else {
      return Err(invalid(ConstructionQuote))
    }
    match
      prepare({
        record_headers: inventory.record_headers,
        reference_slots: inventory.reference_slots,
        scalar_words: inventory.scalar_words,
        owned_utf16_units: inventory.owned_utf16_units,
        owned_wire_bytes: inventory.owned_wire_bytes,
      }) {
      Ok(_) => ()
      Err(cause) => return Err(cause)
    }
    Some(inventory)
  }
  let scope_cid = "sha256:" + @sha.hex(@utf8.encode(visible))
  // Catalogs extend the installed checker. Its selected profiles and
  // request policies keep their original owners across the new wire.
  guard admit_client_check_environment_wire(body, cid) is Some(wire) &&
    @checked.checking_environment_with_extended_wire(base, wire)
    is Some(environment) else {
    return Err(invalid(InvalidCheckEnvironment))
  }
  let prepared = match
    @source_publication.prepare_published_query_environment(
      environment, publication,
    ) {
    Ok(prepared) => prepared
    Err(@source_publication.Limit) => return Err(invalid(PublicationLimit))
    Err(@source_publication.Alias(_)) => return Err(invalid(PublicationAlias))
    Err(_) => return Err(invalid(Publication))
  }
  guard mock_project_check_retained_inventory(
      environment,
      body,
      publication,
      task_inventory~,
    )
    is Some(retained) &&
    @execution.preparation_representation_cost(retained) is Some(retained_bytes) &&
    @execution.checked_preparation_add_product(
      retained_bytes, 1L, held_admission,
    )
    is Some(retained_bytes) &&
    @execution.checked_preparation_add_product(
      retained_bytes, 1L, source_custody_bytes,
    )
    is Some(retained_bytes) else {
    return Err(invalid(ConstructionQuote))
  }
  Ok({ environment, publication, scope_cid, prepared, retained_bytes, })
}
