///|
/// Recovery data produced by the installed connector for this checked member.
pub(all) struct EffectConnectorRecovery {
  kind : String
  observation_cid : String
  wire : String
}

///|
pub const CLIENT_EFFECT_REVIEW_REFERENCE_VERSION : String = "actql-native-local-effect-review-reference/0.1"

///|
pub const CLIENT_EFFECT_CAPTURE_PROVIDER : String = "native-local-effect"

///|
/// Both Review and direct delivery reference the same captured Run. This
/// emitter borrows original DATA for measurement and writing. It grants no
/// authority and never invokes a connector, Model, Source or Store.
pub fn emit_client_effect_capture_reference(
  writer : @encode.Writer,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  derivations : Array[@publication.PublicationContract],
  orderings : Array[@publication.PublicationContract],
  retentions : Array[@publication.PublicationContract],
  schema_wires : Array[String],
  codec_cids : Array[String],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured : @publication.PublicationContract,
  authoring_cid : String,
  preview_wire_cid : String,
  connector_recovery~ : Array[EffectConnectorRecovery] = [],
  review_projection_cid~ : String? = None,
) -> Unit raise @encode.EncodeFailure {
  let version = match review_projection_cid {
    Some(_) => CLIENT_EFFECT_REVIEW_REFERENCE_VERSION
    None => "actql-native-local-effect-capture-reference/0.1"
  }
  @encode.begin_object(writer)
  for
    (key, value) in [
      ("version", version),
      ("provider", CLIENT_EFFECT_CAPTURE_PROVIDER),
      ("request_scope_cid", client_request_scope_cid(request)),
      ("authority_scope_cid", client_request_authority_scope_cid(request)),
      ("request_id", client_request_caller_id(request)),
      (
        "run_definition_wire",
        @publication.publication_contract_json(definition),
      ),
      ("invocation_wire", @publication.publication_contract_json(invocation)),
      ("result_manifest_wire", @publication.publication_contract_json(manifest)),
      (
        "computation_receipt_wire",
        @publication.publication_contract_json(receipt),
      ),
      ("captured_run_cid", @publication.publication_contract_identity(captured)),
    ] {
    @encode.key(writer, key)
    @encode.string_value(writer, value)
  }
  if review_projection_cid is Some(cid) {
    @encode.key(writer, "review_projection_cid")
    @encode.string_value(writer, cid)
  }
  @encode.key(writer, "authoring_context_cid")
  @encode.string_value(writer, authoring_cid)
  @encode.key(writer, "preview_wire_cid")
  @encode.string_value(writer, preview_wire_cid)
  @encode.key(writer, "result_definition_wires")
  @encode.begin_array(writer)
  for value in definitions {
    @encode.string_value(writer, @publication.publication_contract_json(value))
  }
  @encode.end_array(writer)
  @encode.key(writer, "result_artifact_wires")
  @encode.begin_array(writer)
  for value in artifacts {
    @encode.string_value(writer, @publication.publication_contract_json(value))
  }
  @encode.end_array(writer)
  for
    (name, originals) in [
      ("result_derivation_wires", derivations),
      ("result_ordering_wires", orderings),
      ("result_retention_wires", retentions),
    ] {
    @encode.key(writer, name)
    @encode.begin_array(writer)
    for original in originals {
      @encode.string_value(
        writer,
        @publication.publication_contract_json(original),
      )
    }
    @encode.end_array(writer)
  }
  for
    (name, originals) in [
      ("result_schema_wires", schema_wires),
      ("result_codec_cids", codec_cids),
    ] {
    @encode.key(writer, name)
    @encode.begin_array(writer)
    for original in originals {
      @encode.string_value(writer, original)
    }
    @encode.end_array(writer)
  }
  if !connector_recovery.is_empty() {
    @encode.key(writer, "connector_recovery")
    @encode.begin_array(writer)
    for index, original in connector_recovery {
      @encode.begin_object(writer)
      @encode.key(writer, "member_index")
      @encode.number_value(writer, index.to_double())
      @encode.key(writer, "kind")
      @encode.string_value(writer, original.kind)
      @encode.key(writer, "observation_cid")
      @encode.string_value(writer, original.observation_cid)
      @encode.key(writer, "wire")
      @encode.string_value(writer, original.wire)
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
  }
  @encode.end_object(writer)
}
