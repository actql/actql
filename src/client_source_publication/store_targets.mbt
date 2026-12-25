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
/// Static, positive publication data from a registered connector. The Site
/// supplies the issuer separately. A matching wire alone cannot lend a pair.
pub(all) struct AdoptedStoreCommandDeclaration {
  target_ref : String
  mapping_ref : String
  command_ref : String
  mapping_member_cid : String
  catalog_member_cid : String
  resource_kind : String
  resource_wire : String
}

///|
pub struct AdoptedPublishedStoreCommand {
  priv declaration : AdoptedStoreCommandDeclaration
  priv original : @check_environment.StoreCommandBinding
  priv resource_identity : String
}

///|
/// Admit the adopted collection through the same Catalog, Mapping and checked
/// StoreCommand relationship used by ordinary published Stores. There is no
/// logical alias to select for this existing concrete target.
pub fn prepare_adopted_published_store_command(
  environment : @program_check.CheckEnvironment,
  declaration : AdoptedStoreCommandDeclaration,
) -> Result[AdoptedPublishedStoreCommand, PublicationIssue] {
  let admission = publication_environment_admission(environment)
  try {
    let catalogs = publication_admission_contents(admission)
    let mappings = publication_admission_mappings(admission)
    guard @check_environment.mapping_shape_for(
        mappings,
        declaration.mapping_ref,
      )
      is Some(mapping) &&
      @check_environment.mapping_shape_target(mapping) == declaration.target_ref &&
      @check_environment.member_cid(
        @check_environment.mapping_shape_member(mapping),
      ) ==
      declaration.mapping_member_cid else {
      return Err(Publication)
    }
    let original = match
      @check_environment.bind_store_command(mapping, catalogs, 1000000) {
      Ok(value) => value
      Err(WorkLimit) => return Err(Limit)
      Err(_) => return Err(Publication)
    }
    let command = @check_environment.store_command_target(original)
    guard @check_environment.command_target_id(command) ==
      declaration.command_ref &&
      @check_environment.command_target_resource_kind(command) ==
      declaration.resource_kind &&
      @check_environment.member_cid(
        @check_environment.catalog_member(
          @check_environment.command_target_catalog(command),
        ),
      ) ==
      declaration.catalog_member_cid else {
      return Err(Publication)
    }
    let resource_identity = source_publication_text(
      @check_environment.member_body(
        @check_environment.mapping_shape_member(mapping),
      ),
      "resource_identity_cid",
    )
    Ok({ declaration, original, resource_identity, })
  } catch {
    PublicationStop(issue) => Err(issue)
  }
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
  let declaration = self.declaration
  guard adopted_store_resource_contract(declaration.resource_kind)
    is Some(contract) else {
    return None
  }
  let issuer = @admitted.bind_reference_issuer(
    (selected, wire) => {
      @contract.nonnull_resource_ref_kind(selected) ==
      Some(declaration.resource_kind) &&
      wire == declaration.resource_wire
    },
    _ => current(),
  )
  guard @admitted.issue_reference(issuer, contract, declaration.resource_wire, {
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
  Some({ reference, command: self.original, })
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
