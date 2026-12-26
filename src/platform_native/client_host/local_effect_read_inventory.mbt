///|
/// Borrow the selected connector declarations, never an observed row. These
/// resources are checked again when the connector builds each physical read.
fn NativeRegisteredMemberPlan::read_member(
  self : Self,
) -> @host.ClientEffectTargetReadMember? {
  match self {
    Create(plan) =>
      Some(
        native_create_read_member(
          plan.codec,
          plan.site.connection,
          plan.binding_cid,
        ),
      )
    Mutation(plan) =>
      plan.original.read_member(plan.context_cid, plan.environment_cid)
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
fn NativeLocalRegisteredEffectTarget::read_plan(
  self : Self,
) -> NativeRegisteredEffectPlan {
  {
    members: self.members.map(item => {
      match item {
        InstalledCreate(create) => Create(create.plan)
        InstalledMutation(mutation) => Mutation(mutation.plan)
      }
    }),
  }
}

///|
/// File CREATE tests absence only after commit authority, under the file lock.
fn native_effect_target_read_members(
  prepared : @host.PreparedClientEffectComputation,
  installations : Array[LocalProjectMockWriteInstallation],
  registered : NativeRegisteredEffectPlan?,
) -> Array[@host.ClientEffectTargetReadMember]? {
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  let count = @syntax.effect_header_count(headers)
  let selected : Array[@host.ClientEffectTargetReadMember] = Array(
    capacity=count,
  )
  if registered is Some(plan) {
    guard plan.members.length() == count else { return None }
    for item in plan.members {
      guard item.read_member() is Some(value) else { return None }
      selected.push(value)
    }
    return Some(selected)
  }
  let limits = @host.client_standard_effect_computation_limits()
  for index in 0..<count {
    guard @syntax.effect_header_at(headers, index) is Some(header) &&
      @host.client_effect_member_descriptor(
        prepared,
        @syntax.effect_header_stage(header),
        @syntax.effect_header_id(header),
        limits.effects.max_work,
      )
      is Ok(descriptor) &&
      select_native_local_file_effect_installation(
        installations,
        descriptor.2,
        descriptor.3,
        descriptor.4,
        descriptor.5,
      )
      is Some(installation) &&
      installation.target_row() is Some(binding) else {
      return None
    }
    selected.push({
      connection: installation._retained_source._retained_connection,
      binding_cid: installation.owner.0,
      resources: if descriptor.2 == "create" {
        []
      } else {
        [binding.view.resource]
      },
    })
  }
  Some(selected)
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

///|
/// Re-open declarations through the same selected installations as first use.
/// No transport, credential or row can be opened by this metadata read.
fn NativeLocalJournalCapture::restore_effect_read_members(
  self : Self,
  prepared : @host.PreparedClientEffectComputation,
  installations : Array[LocalProjectMockWriteInstallation],
) -> Result[Array[@host.ClientEffectTargetReadMember], NativeLocalAdoptionIssue] {
  if native_effect_target_read_members(prepared, installations, None)
    is Some(items) {
    return Ok(items)
  }
  let candidate = @host.prepared_client_effect_computation_candidate(prepared)
  let headers = @checked.effect_program_static_headers(candidate)
  let environment_cid = @environment.cid(
    @checked.effect_program_static_environment(candidate),
  )
  let limits = @host.client_standard_effect_computation_limits()
  let members = []
  for index in 0..<@syntax.effect_header_count(headers) {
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
    if kind == "create" {
      match
        self.select_registered_create_in_original_read(
          prepared,
          target,
          mapping_ref,
          cid,
          PlannedCreate,
        ) {
        Ok(Some(original)) =>
          members.push(
            native_create_read_member(
              original.codec,
              original.site.connection,
              original.binding_cid,
            ),
          )
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
    } else {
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
      members.push(item)
    }
  }
  Ok(members)
}
