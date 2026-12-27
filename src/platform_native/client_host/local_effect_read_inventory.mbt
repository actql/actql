///|
/// Borrow the selected connector declarations, never an observed row. These
/// resources are checked again when the connector builds each physical read.
fn NativeRegisteredMemberTarget::read_member(
  self : Self,
) -> @host.ClientEffectTargetReadMember? {
  match self {
    InstalledCreate({ plan, .. }) =>
      Some(
        native_create_read_member(
          plan.codec,
          plan.site.connection,
          plan.binding_cid,
        ),
      )
    InstalledMutation({ plan, .. }) =>
      plan.original.read_member(plan.context_cid, plan.environment_cid)
    // The original Writer checks absence atomically after approval.
    InstalledStore(plan) =>
      Some({
        connection: plan.catalog.declaration.connector_id,
        binding_cid: plan.binding,
        resources: [],
      })
  }
}

///|
fn native_create_read_member(
  codec : @installed_effect.InstalledHttpEffectCreate,
  connection : String,
  binding_cid : String,
) -> @host.ClientEffectTargetReadMember {
  let recipe = codec.recipe
  let resources = [recipe.target_resource]
  if recipe.confirmation_resource is Some(resource) {
    resources.push(resource)
  }
  { connection, binding_cid, resources, }
}

///|
fn NativeRegisteredMutationOriginal::read_member(
  original : Self,
  context_cid : String,
  environment_cid : String,
) -> @host.ClientEffectTargetReadMember? {
  let installation = original.installation
  let resources = []
  for read in original.codec.describe {
    resources.push(read.resource)
  }
  for read in original.codec.target_read_recipes {
    resources.push(read.resource)
  }
  guard native_registered_site_binding_cid(
      {
        "connector": Json(original.connector_id),
        "revision": Json(original.codec.revision),
        "registration": Json(installation.registration),
        "siteCid": Json("sha256:" + @sha.hex(installation.site)),
        "publicationCid": Json("sha256:" + @sha.hex(installation.publication)),
        "contextCid": Json(context_cid),
        "environmentCid": Json(environment_cid),
      },
      original.site.credential,
    )
    is Some(binding_cid) else {
    return None
  }
  Some({ connection: original.site.connection, binding_cid, resources, })
}

///|
/// A live plan already owns its selection. Recovery may only re-open
/// declarations, without lending a credential, a transport or an observed row.
priv enum NativeEffectReadSelection {
  LiveReadPlan(NativeLocalRegisteredEffectTarget)
  FileReadPlan(Array[LocalProjectMockWriteInstallation])
  SavedReadPlan
}

///|
/// Walk the checked members in declaration order for both acquisition and
/// saved revalidation. Each Set has a single File or registered application.
fn NativeLocalJournalCapture::effect_read_members(
  self : Self,
  prepared : @host.PreparedClientEffectComputation,
  selection : NativeEffectReadSelection,
) -> Result[Array[@host.ClientEffectTargetReadMember], NativeLocalAdoptionIssue] {
  let candidate = @host.prepared_client_effect_computation_candidate(prepared)
  let headers = @checked.effect_program_static_headers(candidate)
  let count = @syntax.effect_header_count(headers)
  let selected : Array[@host.ClientEffectTargetReadMember] = Array(
    capacity=count,
  )
  let limits = @host.client_standard_effect_computation_limits()
  if selection is LiveReadPlan(plan) && plan.members.length() != count {
    return Err(CustodyLost)
  }
  let environment_cid = match selection {
    SavedReadPlan =>
      Some(
        @environment.cid(@checked.effect_program_static_environment(candidate)),
      )
    _ => None
  }
  for index in 0..<count {
    if selection is LiveReadPlan(plan) {
      guard plan.members[index].read_member() is Some(item) else {
        return Err(CustodyLost)
      }
      selected.push(item)
      continue
    }
    guard @syntax.effect_header_at(headers, index) is Some(header) &&
      @host.client_effect_member_descriptor(
        prepared,
        @syntax.effect_header_stage(header),
        @syntax.effect_header_id(header),
        limits.effects.max_work,
      )
      is Ok((ordinal, _, kind, target, mapping_ref, cid, _, _, _)) &&
      ordinal == index else {
      return Err(CustodyLost)
    }
    if selection is FileReadPlan(installations) {
      guard select_native_local_file_effect_installation(
          installations, kind, target, mapping_ref, cid,
        )
        is Some(installation) &&
        installation.target_row() is Some(binding) else {
        return Err(CustodyLost)
      }
      // File CREATE tests absence only after commit under the file lock.
      selected.push({
        connection: installation._retained_source._retained_connection,
        binding_cid: installation.owner.0,
        resources: if kind == "create" {
          []
        } else {
          [binding.view.resource]
        },
      })
      continue
    }
    guard environment_cid is Some(environment) else { return Err(CustodyLost) }
    match
      self.saved_registered_read_member(
        prepared, kind, target, mapping_ref, cid, environment,
      ) {
      Ok(item) => selected.push(item)
      Err(issue) => return Err(issue)
    }
  }
  Ok(selected)
}

///|
fn NativeLocalJournalCapture::saved_registered_read_member(
  self : Self,
  prepared : @host.PreparedClientEffectComputation,
  kind : String,
  target : String,
  mapping_ref : String,
  cid : String,
  environment_cid : String,
) -> Result[@host.ClientEffectTargetReadMember, NativeLocalAdoptionIssue] {
  if kind == "create" {
    return match
      self.select_registered_create_in_original_read(
        prepared,
        target,
        mapping_ref,
        cid,
        PlannedCreate,
      ) {
      Ok(Some(original)) =>
        Ok(
          native_create_read_member(
            original.codec,
            original.site.connection,
            original.binding_cid,
          ),
        )
      Ok(None) => Err(CustodyLost)
      Err(issue) => Err(issue)
    }
  }
  let original = match
    self.select_registered_mutation_in_original_read(
      prepared, kind, target, mapping_ref, cid,
    ) {
    Ok(Some(original)) => original
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard self.managed_root_path_in_original_read() is Ok(Some(root)) &&
    @installed_effect.installed_http_effect_site_context_cid(
      root,
      original.installation.principal,
      original.installation.registration,
    )
    is Some(context_cid) &&
    original.read_member(context_cid, environment_cid) is Some(item) else {
    return Err(CustodyLost)
  }
  Ok(item)
}

///|
/// The waiting record and the answer use the same checked Run and account.
/// This constructor consumes the existing private-evidence decode budget.
fn NativeLocalJournalCapture::effect_target_inventory(
  self : Self,
  principal : String,
  request : @host.ClientRequestIdentity,
  submission_cid : String,
  materials : @host.ClientEffectRunMaterials,
  members : Array[@host.ClientEffectTargetReadMember],
) -> Result[@host.ClientEffectReadInventory, NativeLocalAdoptionIssue] {
  let limits = native_checkpoint_limits()
  self
  .prepare_model_entry_construction(
    Some(limits.max_wire_bytes),
    nodes=limits.max_nodes,
    depth=limits.max_depth,
    additional=Some((limits.max_wire_bytes, limits.max_nodes, limits.max_depth)),
  )
  .bind(_ => {
    @host.prepare_client_effect_read_inventory(
      request,
      submission_cid,
      principal,
      materials.allowed,
      materials.run_definition,
      members,
    ).map_err(issue => {
      match issue {
        CapacityExceeded => ConfigurationLimit
        _ => Journal(AuthorizationDenied)
      }
    })
  })
}
