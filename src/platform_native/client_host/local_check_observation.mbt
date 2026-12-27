///|
pub(all) struct NativeLocalCheckDocuments {
  document : String
  format : @frontend.Format
  declarations : String?
  parameters : String?
}

///|
fn native_local_check_revision(
  crypto : @crypto.Library,
  key : Bytes,
  role : String,
  document : String,
) -> String? {
  let prefix = "actql-check-input/0.1\u{0000}" + role + "\u{0000}"
  let message = match
    @scalar.admit_utf8_length(document, 1048576 - prefix.length()) {
    Ok(_) => prefix + document
    Err(LimitExceeded) => {
      // Large admitted documents still fit the existing physical HMAC input
      // limit. A separate domain distinguishes an original from its digest.
      guard @sha.text_hex(document) is Ok(digest) else { return None }
      "actql-check-input-digest/0.1\u{0000}" + role + "\u{0000}" + digest
    }
    Err(_) => return None
  }
  crypto
  .hmac_sha256(key, @utf8.encode(message))
  .to_option()
  .map(tag => "rev:" + @sha.hex_bytes(tag))
}

///|
/// The opaque report binds the caller, disclosed checking context, and exact
/// input revisions. An admitted private namespace contributes its authority and registration revision.
pub fn native_local_check_observation(
  crypto : @crypto.Library,
  key : Bytes,
  authority : String,
  scope : String,
  environment : @checked.CheckEnvironment,
  input : NativeLocalCheckDocuments,
  publication_wire : String,
  namespace_evidence~ : NativeLocalCheckNamespaceEvidence? = None,
  registered_mappings~ : @local_input.RegisteredEffectCheckMappings = @local_input.RegisteredEffectCheckMappings::empty(),
) -> @local.LocalBoundCheckObservation? {
  let namespace_evidence = namespace_evidence.filter(evidence => {
    physical_equal(evidence.environment, environment) &&
    evidence.publication_wire == publication_wire &&
    evidence.scope == authority
  })
  let program = input.format is (@frontend.Json | @frontend.Yaml)
  let role = if program { "program" } else { "source" }
  guard native_local_check_revision(crypto, key, role, input.document)
    is Some(revision) &&
    crypto.random_bytes(16) is Ok(correlation) else {
    return None
  }
  let declarations = input.declarations.bind(body => {
    native_local_check_revision(crypto, key, "parameter_declarations", body)
  })
  let parameters = input.parameters.bind(body => {
    native_local_check_revision(crypto, key, "parameters", body)
  })
  guard (input.declarations is None || declarations is Some(_)) &&
    (input.parameters is None || parameters is Some(_)) else {
    return None
  }
  let (reason, outcome) = @local_input.client_program_check_reporting_schema_cids()
  let tag = try {
    let compiler = @json.parse(
      @local_input.client_program_check_compiler_identity(),
    )
    let checking_context = @json.parse(
      @local_input.client_program_check_context_identity(environment),
    )
    let view = @json.parse(publication_wire)
    guard view is Object(visible) else { return None }
    // The disclosed members contribute to the reference. The Environment CID
    // can also include undisclosed registrations.
    visible.remove("environmentCid")
    let identity : Json = {
      "version": "actql-check-context/0.1",
      "authority_scope": authority,
      "disclosure_policy": "actql-check-disclosure/0.1",
      "projection": "actql-check-outcome/0.1",
      "scope": scope,
      "compiler": compiler,
      "reason_schema_cid": reason,
      "outcome_schema_cid": outcome,
      "checking_context": checking_context,
      "visible_publication": Json::object(visible),
      "format": match input.format {
        Json => "json"
        Yaml => "yaml"
        Sql => "sql"
        Text => "aql-text"
      },
      "document": revision,
      "parameter_declarations": declarations
      .map(Json::string)
      .unwrap_or(Json::null()),
      "parameters": parameters.map(Json::string).unwrap_or(Json::null()),
    }
    if identity is Object(fields) {
      if namespace_evidence is Some(evidence) {
        fields["namespace_authority"] = {
          "registration_revision": Json::string(evidence.adoption),
          "account_configuration": Json::string(evidence.account),
          "namespace": Json::string(evidence.name),
          "registration_domain": if program {
            "selector"
          } else {
            "query_alias"
          },
        }
      }
      if !registered_mappings.creates.is_empty() {
        fields["registered_create_mappings"] = Json::array(
          registered_mappings.creates.map(Json::string),
        )
      }
      if !registered_mappings.mutations.is_empty() {
        fields["registered_mutation_mappings"] = Json::array(
          registered_mappings.mutations.map(Json::string),
        )
      }
    }
    let writer = @encode.writer(1048576, 8192, 32)
    @encode.emit_json(identity, writer)
    crypto.hmac_sha256(key, @utf8.encode(@encode.finish(writer))).to_option()
  } catch {
    _ => None
  }
  tag.map(value => {
    let reference = "ctx:" + @sha.hex_bytes(value)
    let source_namespace = namespace_evidence.bind(evidence => {
      guard !program && evidence.projection is QueryAlias(complete) else {
        return None
      }
      @local_input.client_program_check_source_namespace(
        environment,
        complete,
        evidence.name,
        evidence.adoption,
        reference,
        revision,
      )
    })
    let selector_namespace = namespace_evidence.bind(evidence => {
      guard program && evidence.projection is Selector(range) else {
        return None
      }
      @local_input.client_program_check_source_selector_namespace(
        range,
        evidence.name,
        evidence.adoption,
        reference,
        revision,
      )
    })
    {
      publication_wire,
      reference,
      revision,
      declarations_revision: if program {
        Some(revision)
      } else {
        declarations
      },
      parameters_revision: parameters,
      correlation: "corr:" + @sha.hex_bytes(correlation),
      registered_mappings,
      source_namespace,
      selector_namespace,
    }
  })
}
