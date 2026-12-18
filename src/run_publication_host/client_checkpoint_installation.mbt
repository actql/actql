///|
/// Public identity from a currently admitted registration. The backend
/// retains the verification key and checks its original generation.
pub(all) struct ClientCheckpointReviewerRegistration {
  authority : @checkpoint.ReviewerAuthority
  principal_id : String
}

///|
/// Public binding facts from the original admitted Account.
pub(all) struct ClientCheckpointAccountBinding {
  configuration_cid : String?
  context_cid : String
}

///|
pub(all) struct ClientCheckpointTargetBinding {
  mapping_ref : String
  mapping_cid : String
  account : ClientCheckpointAccountBinding
}

///|
pub(all) struct ClientCheckpointSourceBinding {
  source_ref : String
  account : ClientCheckpointAccountBinding
}

///|
/// None and Some([]) keep the original omitted and explicitly empty fields
/// distinct. All fields are observed from the admitted Host installation.
pub(all) struct ClientCheckpointInstallationBinding {
  owner_principal : String
  account_id : String?
  configuration_cid : String?
  source_configuration_cid : String?
  effect_target : ClientCheckpointAccountBinding?
  effect_targets : Array[ClientCheckpointTargetBinding]?
  sources : Array[ClientCheckpointSourceBinding]?
  site_key : String
  realization_key : String
  environment_cid : String
  authority_scope_cid : String
}

///|
fn checkpoint_installation_text(
  writer : @encode.Writer,
  value : String,
) -> Unit raise @encode.EncodeFailure {
  guard @canonical_value.normalize_nfc(value) is Ok(canonical) else {
    raise @encode.InvalidUnicode
  }
  @encode.string_value(writer, canonical)
}

///|
fn checkpoint_installation_optional_text(
  writer : @encode.Writer,
  value : String?,
) -> Unit raise @encode.EncodeFailure {
  match value {
    Some(text) => checkpoint_installation_text(writer, text)
    None => @encode.null_value(writer)
  }
}

///|
fn write_checkpoint_account_binding(
  writer : @encode.Writer,
  binding : ClientCheckpointAccountBinding,
) -> Unit raise @encode.EncodeFailure {
  @encode.key(writer, "configuration_cid")
  checkpoint_installation_optional_text(writer, binding.configuration_cid)
  @encode.key(writer, "context_cid")
  checkpoint_installation_text(writer, binding.context_cid)
}

///|
fn write_checkpoint_target_bindings(
  writer : @encode.Writer,
  targets : Array[ClientCheckpointTargetBinding],
) -> Unit raise @encode.EncodeFailure {
  let ordered = targets.mapi((index, target) => (index, target))
  ordered.sort_by((left, right) => {
    let key = @canonical_value.compare_utf16(
      left.1.mapping_ref,
      right.1.mapping_ref,
    )
    if key == 0 {
      left.0.compare(right.0)
    } else {
      key
    }
  })
  @encode.begin_array(writer)
  for (_, target) in ordered {
    @encode.begin_object(writer)
    write_checkpoint_account_binding(writer, target.account)
    @encode.key(writer, "mapping_cid")
    checkpoint_installation_text(writer, target.mapping_cid)
    @encode.key(writer, "mapping_ref")
    checkpoint_installation_text(writer, target.mapping_ref)
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
}

///|
fn write_checkpoint_source_bindings(
  writer : @encode.Writer,
  sources : Array[ClientCheckpointSourceBinding],
) -> Unit raise @encode.EncodeFailure {
  let ordered = sources.mapi((index, source) => (index, source))
  ordered.sort_by((left, right) => {
    let key = @canonical_value.compare_utf16(
      left.1.source_ref,
      right.1.source_ref,
    )
    if key == 0 {
      left.0.compare(right.0)
    } else {
      key
    }
  })
  @encode.begin_array(writer)
  for (_, source) in ordered {
    @encode.begin_object(writer)
    write_checkpoint_account_binding(writer, source.account)
    @encode.key(writer, "source_ref")
    checkpoint_installation_text(writer, source.source_ref)
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
}

///|
/// Keep the exact Host-local canonical JSON preimages used by existing
/// Checkpoints. The caller has already admitted the installation extents.
pub fn client_checkpoint_installation_resume_binding(
  input : ClientCheckpointInstallationBinding,
) -> @checkpoint.ResumeBinding? {
  try {
    let account = @encode.hashing_writer(2147483647, 2147483647, 4)
    @encode.begin_object(account)
    @encode.key(account, "account_id")
    checkpoint_installation_optional_text(account, input.account_id)
    @encode.key(account, "configuration_cid")
    checkpoint_installation_text(
      account,
      input.configuration_cid.unwrap_or("missing"),
    )
    if input.effect_target is Some(target) {
      @encode.key(account, "effect_target_authorization_binding")
      @encode.begin_object(account)
      write_checkpoint_account_binding(account, target)
      @encode.end_object(account)
    }
    if input.effect_targets is Some(targets) {
      @encode.key(account, "effect_target_authorization_bindings")
      write_checkpoint_target_bindings(account, targets)
    }
    @encode.key(account, "principal")
    checkpoint_installation_text(account, input.owner_principal)
    if input.sources is Some(sources) {
      @encode.key(account, "source_authorization_bindings")
      write_checkpoint_source_bindings(account, sources)
    }
    @encode.key(account, "source_configuration_cid")
    checkpoint_installation_optional_text(
      account,
      input.source_configuration_cid,
    )
    @encode.end_object(account)
    let authorization_context_cid = "sha256:" + @encode.finish_hash(account)

    let environment = @encode.hashing_writer(2147483647, 2147483647, 2)
    @encode.begin_object(environment)
    for
      (name, value) in [
        ("authority_scope_cid", input.authority_scope_cid),
        ("environment_cid", input.environment_cid),
        ("realization_key", input.realization_key),
        ("site_key", input.site_key),
        ("version", "actql-remote-run-acceptance-environment/0.1"),
      ] {
      @encode.key(environment, name)
      checkpoint_installation_text(environment, value)
    }
    @encode.end_object(environment)
    Some({
      authorization_context_cid,
      environment_binding_cid: "sha256:" + @encode.finish_hash(environment),
    })
  } catch {
    _ => None
  }
}

///|
pub struct ClientModelCheckpointLimits {
  checkpoint_ttl_ms : Int64
  max_review_bytes : Int32
}

///|
pub fn client_model_checkpoint_limits(
  checkpoint_ttl_ms~ : Int64 = 86400000L,
  max_review_bytes? : Int32,
) -> ClientModelCheckpointLimits? {
  let maximum = @checkpoint.installed_checkpoint_wire_limits().max_wire_bytes
  let max_review_bytes = max_review_bytes.unwrap_or(maximum)
  guard checkpoint_ttl_ms >= 1000L &&
    checkpoint_ttl_ms <= 9007199254740991L &&
    max_review_bytes >= 1 &&
    max_review_bytes <= maximum else {
    return None
  }
  Some({ checkpoint_ttl_ms, max_review_bytes, })
}

///|
pub fn ClientModelCheckpointLimits::max_review_bytes(self : Self) -> Int32 {
  self.max_review_bytes
}

///|
/// Sample the original clock at the caller's existing boundary. This only
/// calculates Checkpoint expiry. The grant still checks all of its deadlines.
pub fn client_model_checkpoint_deadline(
  created_at : String,
  limits : ClientModelCheckpointLimits,
) -> String? {
  @values.timestamp_epoch_milliseconds(created_at).bind(created => {
    @values.epoch_milliseconds_timestamp(created + limits.checkpoint_ttl_ms)
  })
}
