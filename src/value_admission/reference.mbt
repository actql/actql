///|
/// Trusted reference issuance boundary. Program text cannot construct this
/// capability; a Host binds its evidence validator and current authorization
/// check before admitting any opaque reference value.
pub struct ReferenceIssuer {
  identity : ReferenceIssuerIdentity
  mode : ReferenceIssuerMode
}

///|
/// Package-owned identity token. The public issuer and value stay opaque
/// without exposing the runtime reference representation in their API.
struct ReferenceIssuerIdentity {
  token : Ref[Unit]
}

///|
enum ReferenceIssuerMode {
  Issue(
    (@contract.Contract, @identity.CanonicalValue, String) -> Bool,
    (String) -> Bool,
  )
  Reissue((@contract.Contract, String) -> ReferenceValue?)
  Domains(ReferenceIssuer, ReferenceIssuer)
}

///|
enum ReferenceDomain {
  Resource(String)
  Content(String)
}

///|
/// Immutable admitted reference. Its tagged canonical envelope is retained for
/// wire emission while equality and canonical key ordering use only the
/// specification-selected identity CID.
pub struct ReferenceValue {
  issuer : ReferenceIssuerIdentity
  identity_cid : String
  domain : ReferenceDomain
  envelope : @identity.CanonicalValue
  wire : String
  wire_nodes : Int32
  authorize : () -> Bool
}

///|
#derive(Eq, Debug)
pub(all) struct ReferenceLimits {
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_text_units : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum ReferenceIssue {
  InvalidLimits
  InvalidWire
  NonCanonicalWire
  ContractMismatch
  InvalidIdentity
  IssuerRejected
  Unauthorized
}

///|
pub fn bind_reference_issuer(
  validate : (@contract.Contract, String) -> Bool,
  authorize : (String) -> Bool,
) -> ReferenceIssuer {
  bind_reference_envelope_issuer(
    (contract, _, wire) => validate(contract, wire),
    authorize,
  )
}

///|
/// The original provider, authority, and publication boundary of a Resource.
pub(all) struct ResourceReferenceScope {
  provider_namespace : String
  resource_kind : String
  provider_identity_cid : String
  authority_scope_cid : String
  boundary_cid : String
}

///|
/// Match the adopted scope against the already admitted Resource envelope.
pub fn bind_scoped_resource_reference_issuer(
  scope : ResourceReferenceScope,
  authorize : (String) -> Bool,
) -> ReferenceIssuer {
  bind_reference_envelope_issuer(
    (contract, envelope, _) => {
      contract.shape is ResourceRef(resource_kind~) &&
      resource_kind == scope.resource_kind &&
      reference_string_equals(
        @identity.object_field(envelope, "provider_namespace"),
        scope.provider_namespace,
      ) &&
      reference_string_equals(
        @identity.object_field(envelope, "provider_identity_cid"),
        scope.provider_identity_cid,
      ) &&
      reference_string_equals(
        @identity.object_field(envelope, "authority_scope_cid"),
        scope.authority_scope_cid,
      ) &&
      reference_string_equals(
        @identity.object_field(envelope, "boundary_cid"),
        scope.boundary_cid,
      )
    },
    authorize,
  )
}

///|
fn bind_reference_envelope_issuer(
  validate : (@contract.Contract, @identity.CanonicalValue, String) -> Bool,
  authorize : (String) -> Bool,
) -> ReferenceIssuer {
  { identity: { token: Ref(()), }, mode: Issue(validate, authorize), }
}

///|
/// Re-admit an exact previously issued occurrence without manufacturing a new
/// authority. The resolver must return the original opaque value for this
/// contract and canonical envelope.
pub fn bind_reference_reissuer(
  resolve : (@contract.Contract, String) -> ReferenceValue?,
) -> ReferenceIssuer {
  { identity: { token: Ref(()), }, mode: Reissue(resolve), }
}

///|
/// Select by the checked opaque domain, never by which issuer happens to
/// accept a wire. Delegation retains the selected issuer's identity and live
/// authority; a Content holder cannot manufacture Resource authority or vice
/// versa. Canonical admission still runs once in the existing value owner.
pub fn bind_reference_domains(
  resource : ReferenceIssuer,
  content : ReferenceIssuer,
) -> ReferenceIssuer {
  { identity: { token: Ref(()), }, mode: Domains(resource, content), }
}

///|
fn valid_reference_cid(value : String) -> Bool {
  if value.length() != 71 || !value.has_prefix("sha256:") {
    return false
  }
  for index = 7; index < 71; index = index + 1 {
    let unit = value[index].to_int()
    if !((unit >= 48 && unit <= 57) || (unit >= 97 && unit <= 102)) {
      return false
    }
  }
  true
}

///|
fn reference_string_equals(
  value : @identity.CanonicalValue?,
  expected : String,
) -> Bool {
  value is Some(@identity.String(actual)) && actual == expected
}

///|
// All admitted Resource envelope fields below are scalar Strings. Keep their
// closed cardinality in this owner, shared by admission and its node bound.
fn resource_reference_scalar_field_count() -> Int32 {
  8
}

///|
/// Successful wire/admission node bound from this SAME reference owner. This
/// inspects only the original checked Contract, not a value or an issuer.
/// Content metadata is open, so that domain has no such finite type bound.
/// This says nothing about text, depth, availability, authority or admission.
pub fn reference_contract_value_node_bound(
  contract : @contract.Contract,
) -> Int32? {
  match contract.shape {
    @contract.ResourceRef(_) =>
      Some(1 + resource_reference_scalar_field_count())
    _ => None
  }
}

///|
fn reference_identity(
  contract : @contract.Contract,
  envelope : @identity.CanonicalValue,
) -> Result[(String, ReferenceDomain), ReferenceIssue] {
  guard envelope is @identity.Object(_) else { return Err(InvalidWire) }
  let get = name => @identity.object_field(envelope, name)
  let count = @identity.object_field_count(envelope).unwrap()
  match contract.shape {
    @contract.ResourceRef(resource_kind~) => {
      if count != resource_reference_scalar_field_count() ||
        !reference_string_equals(get("$actql_ref"), "resource") ||
        !reference_string_equals(get("version"), "actql-resource-ref/0.1") ||
        !reference_string_equals(get("resource_kind"), resource_kind) ||
        !(get("provider_namespace") is Some(@identity.String(provider_space)) &&
        !provider_space.is_empty()) ||
        !(get("provider_identity_cid") is Some(@identity.String(provider)) &&
        valid_reference_cid(provider)) ||
        !(get("authority_scope_cid") is Some(@identity.String(authority)) &&
        valid_reference_cid(authority)) ||
        !(get("boundary_cid") is Some(@identity.String(boundary)) &&
        valid_reference_cid(boundary)) {
        return Err(ContractMismatch)
      }
      guard get("identity_cid") is Some(@identity.String(identity)) &&
        valid_reference_cid(identity) else {
        return Err(InvalidIdentity)
      }
      Ok((identity, Resource(resource_kind)))
    }
    @contract.ContentRef(media_type~) => {
      if count != 5 ||
        !reference_string_equals(get("$actql_ref"), "content") ||
        !reference_string_equals(get("version"), "actql-content-ref/0.1") ||
        !(get("media_type") is Some(@identity.String(media)) &&
        !media.is_empty()) ||
        !(get("metadata") is Some(@identity.Object(_))) {
        return Err(ContractMismatch)
      }
      if media_type is Some(required) &&
        !reference_string_equals(get("media_type"), required) {
        return Err(ContractMismatch)
      }
      guard get("content_ref_cid") is Some(@identity.String(identity)) &&
        valid_reference_cid(identity) else {
        return Err(InvalidIdentity)
      }
      guard get("media_type") is Some(@identity.String(media)) else {
        return Err(ContractMismatch)
      }
      Ok((identity, Content(media)))
    }
    _ => Err(ContractMismatch)
  }
}

///|
fn issue_parsed_reference(
  issuer : ReferenceIssuer,
  contract : @contract.Contract,
  parsed : Json,
  limits : ReferenceLimits,
) -> Result[CheckedValue, ReferenceIssue] {
  let envelope = @identity.from_json(
    parsed,
    limits.max_nodes,
    limits.max_depth,
    limits.max_text_units,
  ) catch {
    _ => return Err(InvalidWire)
  }
  let (canonical, _, nodes, _) = @identity.stringify_value_with_usage(
    envelope,
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  ) catch {
    _ => return Err(InvalidWire)
  }
  admit_reference_envelope(issuer, contract, envelope, canonical, nodes)
}

///|
// Canonical conversion and issuer-owned authority checks are separate stages.
// Both synchronous and resumed entry points use this exact authority boundary.
fn admit_reference_envelope(
  issuer : ReferenceIssuer,
  contract : @contract.Contract,
  envelope : @identity.CanonicalValue,
  canonical : String,
  nodes : Int32,
) -> Result[CheckedValue, ReferenceIssue] {
  let (identity, domain) = match reference_identity(contract, envelope) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match issuer.mode {
    Domains(resource, content) => {
      let selected = match domain {
        Resource(_) => resource
        Content(_) => content
      }
      return admit_reference_envelope(
        selected, contract, envelope, canonical, nodes,
      )
    }
    Reissue(resolve) => {
      guard resolve(contract, canonical) is Some(source) &&
        source.wire == canonical &&
        source.identity_cid == identity &&
        reference_compatible(source, contract) else {
        return Err(IssuerRejected)
      }
      if !reference_available(source) {
        return Err(Unauthorized)
      }
      return Ok({ contract, value: Reference(source), })
    }
    Issue(validate, authorize) => {
      if !validate(contract, envelope, canonical) {
        return Err(IssuerRejected)
      }
      if !authorize(canonical) {
        return Err(Unauthorized)
      }
      Ok({
        contract,
        value: Reference({
          issuer: issuer.identity,
          identity_cid: identity,
          domain,
          envelope,
          wire: canonical,
          wire_nodes: nodes,
          authorize: () => authorize(canonical),
        }),
      })
    }
  }
}

///|
/// Admit a Host-issued reference after independent canonical-envelope checks
/// and issuer-owned evidence validation. This is intentionally separate from
/// authored JSON value admission.
pub fn issue_reference(
  issuer : ReferenceIssuer,
  contract : @contract.Contract,
  wire : String,
  limits : ReferenceLimits,
) -> Result[CheckedValue, ReferenceIssue] {
  if limits.max_bytes < 0 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 0 ||
    limits.max_text_units < 0 {
    return Err(InvalidLimits)
  }
  if @scalar.admit_utf8_length(wire, limits.max_bytes) is Err(_) {
    return Err(InvalidWire)
  }
  let parsed = @json.parse(wire) catch { _ => return Err(InvalidWire) }
  let envelope = @identity.from_json(
    parsed,
    limits.max_nodes,
    limits.max_depth,
    limits.max_text_units,
  ) catch {
    _ => return Err(InvalidWire)
  }
  let canonical = @identity.stringify_value(
    envelope,
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  ) catch {
    _ => return Err(InvalidWire)
  }
  if canonical != wire {
    return Err(NonCanonicalWire)
  }
  issue_parsed_reference(issuer, contract, parsed, limits)
}

///|
pub fn reference_identity_cid(value : ReferenceValue) -> String {
  value.identity_cid
}

///|
pub fn reference_available(value : ReferenceValue) -> Bool {
  (value.authorize)()
}

///|
/// Reference equality has one Content domain regardless of media restriction;
/// Resource domains remain separated by ResourceKind.
pub fn reference_same_domain(
  left : ReferenceValue,
  right : ReferenceValue,
) -> Bool {
  match (left.domain, right.domain) {
    (Resource(a), Resource(b)) => a == b
    (Content(_), Content(_)) => true
    _ => false
  }
}

///|
/// Check whether a non-null issued value can inhabit the target reference
/// contract. Nullability does not alter a present value's domain.
pub fn reference_compatible(
  value : ReferenceValue,
  contract : @contract.Contract,
) -> Bool {
  match (value.domain, contract.shape) {
    (Resource(actual), @contract.ResourceRef(resource_kind=required)) =>
      actual == required
    (Content(_), @contract.ContentRef(media_type=None)) => true
    (Content(actual), @contract.ContentRef(media_type=Some(required))) =>
      actual == required
    _ => false
  }
}

///|
pub fn reference_wire(value : ReferenceValue) -> String {
  value.wire
}

///|
/// Writer node count of the same admitted canonical envelope.
pub fn reference_wire_nodes(value : ReferenceValue) -> Int32 {
  value.wire_nodes
}

///|
/// Read the retained immutable metadata of an issued Content occurrence.
/// This projection cannot issue a Ref or prove physical byte availability.
pub fn reference_content_metadata(
  value : ReferenceValue,
) -> (String, @identity.CanonicalValue)? {
  guard value.domain is Content(media) &&
    @identity.object_field(value.envelope, "metadata") is Some(metadata) else {
    return None
  }
  Some((media, metadata))
}

///|
pub fn reference_same_issuer(
  left : ReferenceValue,
  right : ReferenceValue,
) -> Bool {
  physical_equal(left.issuer.token, right.issuer.token)
}
