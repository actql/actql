///|
let gcs_installed_delete_limits : ObjectRequestLimits = {
  metadata: {
    max_bytes: 8192,
    max_nodes: 1000,
    max_depth: 12,
    max_metadata_entries: 16,
  },
  max_path_bytes: 4096,
  max_body_bytes: 4096,
  max_identity_bytes: 16384,
}

///|
let gcs_delete_recovery_bytes : Int32 = 32768

///|
pub struct GcsInstalledDeleteOriginal {
  priv binding : ObjectMutationBinding
  priv connector_id : String
  priv selection : @installed_effect.InstalledEffectMappingSelection
}

///|
pub struct GcsInstalledDeleteTarget {
  before_wire : String
  version_cid : String
  recovery_wire : String
}

///|
pub fn declare_gcs_installed_delete_codec(
  profile : @decode.ObjectView,
  publication : Bytes,
  visible : (String) -> Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @environment.WireEnvironment?,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  if !visible("objects") {
    return Ok(None)
  }
  read_gcs_installed_mutation(profile, publication, fund).bind(original => {
    guard original.members.iter().any(mapping => mapping.kind is DeleteObject) else {
      return Err(InvalidConfiguration)
    }
    Ok(Some(original.environment))
  })
}

///|
/// Restore the selected Mapping from the adopted Effect profile and Catalog.
/// The installation CID is supplied by the Host that admitted the Site.
pub fn admit_gcs_installed_delete_original(
  profile : @decode.ObjectView,
  publication : Bytes,
  installation_cid : String,
  target : String,
  selection : @installed_effect.InstalledEffectMappingSelection,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  GcsInstalledDeleteOriginal,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard selection.resource == "objects" &&
    @decode.nonempty_text_field(profile, "connectorId") is Some(connector_id) else {
    return Err(InvalidConfiguration)
  }
  read_gcs_installed_mutation(profile, publication, fund).bind(original => {
    original
    .delete_binding(
      target,
      selection.mapping_ref,
      selection.mapping_cid,
      installation_cid,
      gcs_installed_delete_limits,
    )
    .map(binding => { binding, connector_id, selection, })
    .map_err(_ => @installed_effect.InvalidConfiguration)
  })
}

///|
fn read_gcs_installed_mutation(
  profile : @decode.ObjectView,
  publication : Bytes,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  GcsInstalledEffectOriginal,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  read_installed_gcs_effect_original(
    profile,
    publication,
    { max_bytes: 65536, max_nodes: 8192, max_depth: 64, max_members: 1024, },
    100000,
    fund~,
  ).map_err(issue => {
    match issue {
      ConstructionLimit => @installed_effect.ConfigurationCapacity
      _ => @installed_effect.InvalidConfiguration
    }
  })
}

///|
pub fn GcsInstalledDeleteOriginal::target_request(
  self : Self,
  name : String,
) -> Result[@http.Request, ObjectTargetReadIssue] {
  object_mutation_metadata_path(self.binding, name).map(path => {
    operation: "gcs:file:read",
    verb: Get,
    path,
    headers: [("accept", "application/json"), ("accept-encoding", "identity")],
    response_headers: [
      "content-encoding", "x-goog-generation", "x-goog-metageneration",
    ],
    body: b"",
    max_request_bytes: 0,
    max_response_bytes: self.binding.limits.metadata.max_bytes,
  })
}

///|
/// Lend the before projection and exact observations to the common capture.
/// Both the generation conditions and the raw-response guard survive restore.
pub fn GcsInstalledDeleteOriginal::observe_target(
  self : Self,
  name : String,
  response : @http.Response,
) -> Result[GcsInstalledDeleteTarget, ObjectRequestIssue] {
  let binding = self.binding
  guard response.accepted else { return Err(InvalidChanges) }
  let original = match
    admit_object_mutation_target_observation(
      binding,
      name,
      response.status,
      response.body,
      response.headers,
    ) {
    Ok(original) => original
    Err(CapacityExceeded) | Err(Metadata(BudgetExceeded)) =>
      return Err(CapacityExceeded)
    Err(_) => return Err(InvalidChanges)
  }
  prepare_object_delete(binding, original).bind(request => {
    let before = object_delete_effect_before(request)
    let limits = binding.limits.metadata
    mutation_json(before, limits.max_bytes, limits).bind(before_wire => {
      mutation_json(
        {
          "name": Json(name),
          "responseStatus": 200,
          "responseHeaders": Json::array(
            response.headers.map(pair => {
              let (key, value) = pair
              Json::array([Json(key), Json(value)])
            }),
          ),
          "responseBase64": Json(@base64.encode(response.body)),
          "responseSha256": Json(original.response_sha256),
          "changesWire": "{}",
          "body": "",
          "requestCid": Json(request.cid),
        },
        gcs_delete_recovery_bytes,
        limits,
      ).map(recovery_wire => {
        before_wire,
        version_cid: "sha256:" + original.response_sha256,
        recovery_wire,
      })
    })
  })
}

///|
pub fn GcsInstalledDeleteOriginal::restore_target(
  self : Self,
  name : String,
  recovery : String,
) -> Result[ObjectMutationRequest, ObjectRequestIssue] {
  restore_object_delete_recovery_wire(
    self.binding,
    recovery,
    gcs_delete_recovery_bytes,
  ).bind(request => {
    if request.original.fields.name == name {
      Ok(request)
    } else {
      Err(ForeignBinding)
    }
  })
}
