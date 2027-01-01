///|
// Logical Source custody only. The original managed Read still owns physical
// transport, Account checks, response charging and child-first retirement.
// Issuer callbacks retain this state, never the Project/issuer/provider itself.
pub struct LocalProjectMockFileReferences {
  mut known : Array[LocalProjectMockFileReference]?
  scope : String
  authority : String
  provider : String
  mut known_bytes : Int32
  max_bytes : Int32
}

///|
pub struct LocalProjectMockFileReference {
  binding : LocalProjectMockFileBinding
  identity : String
  wire : String
  mut value : @values.CheckedValue?
}

///|
pub struct LocalProjectMockFileSource {
  _retained_original : LocalProjectMockSourceDeclaration
  _retained_listings : Array[
    (@row_file.NativeRelationFileListingProvider, LocalProjectMockFileBinding),
  ]
  _retained_resolve_identity : (
    LocalProjectMockFileBinding,
    @values.ReferenceValue,
  ) -> String?
  lookup_request_bytes : Int64
  references : LocalProjectMockFileReferences
  _retained_issuer : @values.ReferenceIssuer
  _retained_contract : @value_contract.Contract
}

///|
// Called only with the same adopted Journal's original authority-scope result.
// This installs no Allow, opens no payload and grants no physical Read. The
// Source's checked construction allowance must cover issuance before listing.
pub fn local_project_mock_file_source(
  original : LocalProjectMockSourceDeclaration,
  authority : String,
) -> Result[LocalProjectMockFileSource, @rows.RowHostIssue] {
  let syntax = match
    @source.parse_json(
      "{\"type\":\"resource_ref\",\"nullable\":false,\"resource_kind\":\"file\"}",
      { max_input_bytes: 1024, max_nodes: 32, max_depth: 4, },
    ) {
    Ok(value) => value
    Err(_) => return Err(@rows.RowHostIssue::InvalidSpecification)
  }
  let cursor = match
    @decode.admit(syntax, {
      max_nodes: 32,
      max_depth: 4,
      max_string_bytes: 1024,
      max_total_string_bytes: 1024,
    }) {
    Ok(value) => value
    Err(_) => return Err(@rows.RowHostIssue::InvalidSpecification)
  }
  let contract = match
    @value_contract.read_checked(cursor, {
      max_nodes: 32,
      max_depth: 4,
      max_text_bytes: 1024,
    }) {
    Ok(value) => value
    Err(_) => return Err(@rows.RowHostIssue::InvalidSpecification)
  }
  let references = {
    known: Some([]),
    scope: original._retained_scope_cid,
    authority,
    provider: original._retained_provider_namespace,
    known_bytes: 0,
    max_bytes: local_project_mock_file_limits().page.max_bytes,
  }
  let issuer = @values.bind_reference_issuer(
    (selected, wire) => {
      selected.shape is @value_contract.ResourceRef(resource_kind="file") &&
      references.known is Some(known) &&
      known.any(original => original.wire == wire)
    },
    _ => references.known is Some(_),
  )
  let listings = []
  for binding in original._retained_files {
    let provider = match
      @row_file.prepare_native_relation_file_listing_provider(
        original._retained_declaration,
        binding.listing.resource,
        binding._retained_provider,
        {
          name: binding._retained_name,
          version: binding._retained_version,
          media_type: binding._retained_media_type,
          path: binding._retained_path,
        },
        issuer,
        identity => {
          references.observe_identity(issuer, contract, binding, identity)
        },
      ) {
      Ok(value) => value
      Err(_) => return Err(@rows.RowHostIssue::InvalidSpecification)
    }
    listings.push((provider, binding))
  }
  Ok({
    _retained_original: original,
    lookup_request_bytes: local_project_mock_file_limits().page.max_bytes.to_int64(),
    references,
    _retained_listings: listings,
    _retained_resolve_identity: (binding, value) => {
      references.resolve_identity(binding, value)
    },
    _retained_issuer: issuer,
    _retained_contract: contract,
  })
}

///|
pub fn LocalProjectMockFileSource::retire(self : Self) -> Unit {
  // Cut the actual backing, not just its logical length. Escaped nominal
  // values keep a closed state and cannot retain the original row inventory.
  self.references.known = None
}

///|
fn LocalProjectMockFileReferences::reference_scope(
  self : Self,
) -> @values.ResourceReferenceScope {
  {
    provider_namespace: self.provider,
    resource_kind: "file",
    provider_identity_cid: self.scope,
    authority_scope_cid: self.authority,
    boundary_cid: self.scope,
  }
}

///|
// Private callback of the physical listing projection: its identity comes
// from an original checked row, never from authored reference-shaped JSON.
pub fn LocalProjectMockFileReferences::observe_identity(
  self : Self,
  issuer : @values.ReferenceIssuer,
  contract : @value_contract.Contract,
  binding : LocalProjectMockFileBinding,
  identity : String,
) -> Result[@values.CheckedValue, @row_file.NativeRelationFileIssue] {
  guard self.known is Some(known) else { return Err(ForeignOriginal) }
  if known
    .iter()
    .find_first(original => {
      physical_equal(original.binding, binding) && original.identity == identity
    })
    is Some(original) {
    return original.value
      .map(value => Ok(value))
      .unwrap_or(Err(ForeignOriginal))
  }
  let scope = self.reference_scope()
  let cid = match
    local_project_mock_file_cid({
      "scope": Json::string(scope.boundary_cid),
      "collection": Json::string(binding._retained_selection.resource),
      "identity": Json::string(identity),
    }) {
    Ok(value) => value
    Err(_) => return Err(@row_file.NativeRelationFileIssue::InvalidInput)
  }
  let wire = match
    local_project_mock_relation_wire({
      "$actql_ref": "resource",
      "version": "actql-resource-ref/0.1",
      "provider_namespace": Json::string(scope.provider_namespace),
      "resource_kind": Json::string(scope.resource_kind),
      "provider_identity_cid": Json::string(scope.provider_identity_cid),
      "authority_scope_cid": Json::string(scope.authority_scope_cid),
      "boundary_cid": Json::string(scope.boundary_cid),
      "identity_cid": Json::string(cid),
    }) {
    Ok(value) => value
    Err(_) => return Err(@row_file.NativeRelationFileIssue::InvalidInput)
  }
  let wire_bytes = @utf8.encode(wire).length()
  let retained_bytes = wire_bytes + @utf8.encode(identity).length()
  if retained_bytes > self.max_bytes - self.known_bytes {
    return Err(FileLimit)
  }
  let original = { binding, identity, wire, value: None, }
  // Retain the occurrence before the original value owner calls the issuer.
  known.push(original)
  self.known_bytes += retained_bytes
  let value = match
    @values.issue_reference(issuer, contract, wire, {
      max_bytes: wire_bytes,
      max_nodes: 9,
      max_depth: 1,
      max_text_units: wire.length(),
    }) {
    Ok(value) => value
    Err(_) => return Err(@row_file.NativeRelationFileIssue::InvalidInput)
  }
  original.value = Some(value)
  Ok(value)
}

///|
// Keyed Content must resolve the original issued occurrence. Equal JSON,
// another Source's issuer or another binding cannot manufacture a lookup key.
fn LocalProjectMockFileReferences::resolve_identity(
  self : Self,
  binding : LocalProjectMockFileBinding,
  reference : @values.ReferenceValue,
) -> String? {
  guard self.known is Some(known) && @values.reference_available(reference) else {
    return None
  }
  for original in known {
    if physical_equal(original.binding, binding) &&
      original.value is Some(value) &&
      value.value is @values.Reference(issued) &&
      @values.reference_same_issuer(issued, reference) &&
      @values.reference_wire(reference) == original.wire {
      return Some(original.identity)
    }
  }
  None
}

///|
fn native_file_monotonic_now() -> Int64 {
  match @clock.read(true) {
    Ok(time) => time.milliseconds().unwrap_or(-1L)
    Err(_) => -1L
  }
}
