///|
// Positive Host installation metadata only. Static publication is not a
// ResourceRef issuer, current grant, captured target or execution permission.
pub fn published_store_targets(
  environment : @program_check.CheckEnvironment,
  publication : String,
) -> Result[@query_program.StoreTargetPublication?, PublicationIssue] {
  let root = match read_publication_data(publication) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  published_store_targets_from_root(environment, root)
}

///|
fn published_store_targets_from_root(
  environment : @program_check.CheckEnvironment,
  root : @decode.Cursor,
  admission~ : PublicationEnvironmentAdmission? = None,
) -> Result[@query_program.StoreTargetPublication?, PublicationIssue] {
  try {
    let object = @decode.closed_object(root, [
      "environmentCid", "aliases", "tableWrites", "updateTargets", "storeTargets",
      "commandTargets",
    ]).unwrap_or_else(() => raise PublicationStop(Publication))
    if source_publication_text(root, "environmentCid") !=
      @program_check.checking_environment_cid(environment) {
      raise PublicationStop(Publication)
    }
    guard @decode.lookup(object, "storeTargets") is Some(section) else {
      return Ok(None)
    }
    let aliases = source_publication_effect_aliases(section)
    if aliases.is_empty() {
      return Ok(None)
    }
    let wire = @program_check.checking_environment_wire(environment)
    let limits : @check_environment.Limits = {
      max_bytes: 1048576,
      max_nodes: 16384,
      max_depth: 32,
      max_members: 32768,
    }
    let catalogs = match admission {
      Some(admission) => publication_admission_contents(admission)
      None => {
        let registry = @check_environment.check_contract_registry(wire, limits).unwrap_or_else(() => {
            raise PublicationStop(Publication)
          },
        )
        @check_environment.check_catalog_contents(registry, limits).unwrap_or_else(() => {
            raise PublicationStop(Publication)
          },
        )
      }
    }
    let mappings = publication_admission_mappings(
      admission.unwrap_or_else(() => {
        publication_environment_admission(environment)
      }),
    )
    match
      @query_program.bind_store_target_publication(
        mappings, catalogs, aliases, 1000000,
      ) {
      Ok(value) => Ok(Some(value))
      Err(@query_program.StoreTargetIssue::WorkLimit) => Err(Limit)
      Err(_) => Err(Publication)
    }
  } catch {
    PublicationStop(issue) => Err(issue)
  }
}

///|
/// The publisher supplies its expected Mapping and ResourceRef for the common
/// Catalog/Command selected from this adopted Environment.
pub(all) struct AdoptedStoreCommandProjection {
  command_ref : String
  mapping_member_cid : String
  resource_kind : String
  resource_wire : String
}

///|
pub struct AdoptedPublishedStoreCommand {
  priv resource_kind : String
  priv resource_wire : String
  priv original : @check_environment.StoreCommandBinding
  priv resource_identity : String
}

///|
pub struct PreparedAdoptedStoreCommands {
  priv catalogs : @check_environment.CatalogContents
  priv mappings : @check_environment.MappingContractShapes
}

///|
/// The immutable contents already checked by the Store selection's Read.
pub fn PreparedAdoptedStoreCommands::catalog_contents(
  self : Self,
) -> @check_environment.CatalogContents {
  self.catalogs
}

///|
/// Prepare the common Store selection once for the funded Read's Site batch.
pub fn prepare_adopted_store_commands(
  environment : @program_check.CheckEnvironment,
  contents : @check_environment.CatalogContents,
) -> Result[PreparedAdoptedStoreCommands, PublicationIssue] {
  let admission = publication_environment_admission(
    environment,
    original_contents=Some(contents),
  )
  read_adopted_store_commands(admission)
}

///|
fn read_adopted_store_commands(
  admission : PublicationEnvironmentAdmission,
) -> Result[PreparedAdoptedStoreCommands, PublicationIssue] {
  try {
    let catalogs = publication_admission_contents(admission)
    let mappings = publication_admission_mappings(admission)
    Ok({ catalogs, mappings, })
  } catch {
    PublicationStop(issue) => Err(issue)
  }
}

///|
/// Lend the already checked Catalog selected by the existing StoreCommand
/// binding. The connector still proves its exact Mapping and resource original.
pub fn prepare_adopted_published_store_command(
  environment : @program_check.CheckEnvironment,
  target_ref : String,
  mapping_ref : String,
  project : (@check_environment.Catalog) -> Result[
    AdoptedStoreCommandProjection,
    PublicationIssue,
  ],
  original_registry~ : @check_environment.ContractRegistry? = None,
) -> Result[AdoptedPublishedStoreCommand, PublicationIssue] {
  let admission = publication_environment_admission(
    environment,
    original_registry~,
  )
  read_adopted_store_commands(admission).bind(commands => {
    commands.project(target_ref, mapping_ref, project)
  })
}

///|
pub fn PreparedAdoptedStoreCommands::project(
  self : Self,
  target_ref : String,
  mapping_ref : String,
  project : (@check_environment.Catalog) -> Result[
    AdoptedStoreCommandProjection,
    PublicationIssue,
  ],
) -> Result[AdoptedPublishedStoreCommand, PublicationIssue] {
  guard @check_environment.mapping_shape_for(self.mappings, mapping_ref)
    is Some(mapping) &&
    @check_environment.mapping_shape_target(mapping) == target_ref else {
    return Err(Publication)
  }
  let original = match
    @check_environment.bind_store_command(mapping, self.catalogs, 1000000) {
    Ok(value) => value
    Err(WorkLimit) => return Err(Limit)
    Err(_) => return Err(Publication)
  }
  prepare_adopted_published_store_command_from_binding(original, project)
}

///|
/// Use the checked pair already lent by a retained occurrence.
pub fn prepare_adopted_published_store_command_from_binding(
  original : @check_environment.StoreCommandBinding,
  project : (@check_environment.Catalog) -> Result[
    AdoptedStoreCommandProjection,
    PublicationIssue,
  ],
) -> Result[AdoptedPublishedStoreCommand, PublicationIssue] {
  let mapping = @check_environment.store_command_mapping(original)
  try {
    let command = @check_environment.store_command_target(original)
    let catalog = @check_environment.command_target_catalog(command)
    let projection = match project(catalog) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard @check_environment.member_cid(
        @check_environment.mapping_shape_member(mapping),
      ) ==
      projection.mapping_member_cid &&
      @check_environment.command_target_id(command) == projection.command_ref &&
      @check_environment.command_target_resource_kind(command) ==
      projection.resource_kind else {
      return Err(Publication)
    }
    let resource_identity = source_publication_text(
      @check_environment.member_body(
        @check_environment.mapping_shape_member(mapping),
      ),
      "resource_identity_cid",
    )
    Ok({
      resource_kind: projection.resource_kind,
      resource_wire: projection.resource_wire,
      original,
      resource_identity,
    })
  } catch {
    PublicationStop(issue) => Err(issue)
  }
}

///|
pub fn AdoptedPublishedStoreCommand::catalog_cid(self : Self) -> String {
  let (_, _, cid) = @check_environment.catalog_identity(
    @check_environment.command_target_catalog(
      @check_environment.store_command_target(self.original),
    ),
  )
  cid
}

///|
pub struct AdoptedPublishedStoreReference {
  reference : @admitted.ReferenceValue
  priv command : @check_environment.StoreCommandBinding
}

///|
fn adopted_store_resource_contract(
  resource_kind : String,
) -> @contract.Contract? {
  let wire = Json::object(
    Map([
      ("type", Json("resource_ref")),
      ("nullable", Json(false)),
      ("resource_kind", Json(resource_kind)),
    ]),
  ).stringify()
  guard @source.parse_json(wire, {
      max_input_bytes: 4096,
      max_nodes: 16,
      max_depth: 4,
    })
    is Ok(parsed) &&
    @decode.admit(parsed, {
      max_nodes: 16,
      max_depth: 4,
      max_string_bytes: 4096,
      max_total_string_bytes: 4096,
    })
    is Ok(cursor) else {
    return None
  }
  @contract.read_checked(cursor, {
    max_nodes: 16,
    max_depth: 4,
    max_text_bytes: 4096,
  }).to_option()
}

///|
/// Issue the published ResourceRef under the original Site lifetime. The
/// result carries the already-admitted pair and never selects a new grant.
pub fn AdoptedPublishedStoreCommand::issue(
  self : Self,
  current : () -> Bool,
) -> AdoptedPublishedStoreReference? {
  guard self.issue_checked(current) is Some(checked) &&
    checked.value is @admitted.Reference(reference) else {
    return None
  }
  Some({ reference, command: self.original, })
}

///|
/// Lend the checked reference to the original captured Command member.
pub fn AdoptedPublishedStoreCommand::issue_checked(
  self : Self,
  current : () -> Bool,
) -> @admitted.CheckedValue? {
  guard adopted_store_resource_contract(self.resource_kind) is Some(contract) else {
    return None
  }
  let issuer = @admitted.bind_reference_issuer(
    (selected, wire) => {
      @contract.nonnull_resource_ref_kind(selected) == Some(self.resource_kind) &&
      wire == self.resource_wire
    },
    _ => current(),
  )
  guard @admitted.issue_reference(issuer, contract, self.resource_wire, {
      max_bytes: 4096,
      max_nodes: 64,
      max_depth: 8,
      max_text_units: 4096,
    })
    is Ok(checked) &&
    checked.value is @admitted.Reference(reference) &&
    @admitted.reference_identity_cid(reference) == self.resource_identity else {
    return None
  }
  Some(checked)
}

///|
/// Lend the original pair only for the checked reference issued by this Site.
pub fn AdoptedPublishedStoreReference::borrow(
  self : Self,
  selected : @admitted.ReferenceValue,
) -> @check_environment.StoreCommandBinding? {
  if @admitted.reference_same_issuer(self.reference, selected) &&
    @admitted.reference_available(selected) {
    Some(self.command)
  } else {
    None
  }
}
