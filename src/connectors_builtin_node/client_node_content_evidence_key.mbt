///|
#module("node:crypto")
extern "js" fn node_content_random_bytes(size : Int32) -> Bytes = "randomBytes"

///|
extern "js" fn node_retire_content_key(key : Bytes) -> Unit = "key => { key.fill(0); }"

///|
fn node_publication_content_key_issue(
  issue : @publication_host.ClientContentKeyIssue[@node_journal.HostError],
) -> @node_journal.HostError {
  match issue {
    ContentKeyFileFailure(cause) => cause
    ContentKeyChanged =>
      node_publication_coded_error("PrivateEvidenceKeyUnavailable")
    ContentKeyMaterialChanged =>
      node_publication_coded_error("PrivateEvidenceKeyGenerationMismatch")
    ContentKeySize => node_publication_coded_error("PrivateEvidenceKeyChanged")
  }
}

///|
extern "js" fn node_content_file_call(
  operation : () -> @js_async.Promise[Bytes],
  accepted : (Bytes) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] = "(operation, accepted, refused) => Promise.resolve().then(operation).then(accepted, refused)"

///|
async fn node_content_file_step(
  operation : () -> @js_async.Promise[Bytes],
) -> Result[Bytes, @node_journal.HostError] {
  let result = Ref(
    Err(node_publication_coded_error("PrivateEvidenceKeyUnavailable")),
  )
  node_content_file_call(operation, value => result.val = Ok(value), cause => {
    result.val = Err(cause)
  }).wait() catch {
    _ => return result.val
  }
  result.val
}

///|
fn node_content_store_adoption(
  binding : Bytes,
  contract : Bytes,
  binding_size : Int32,
) -> Result[(Bytes, Bool), @node_journal.HostError] {
  guard binding.length() == binding_size + 71 else {
    return Err(node_publication_coded_error("PrivateEvidenceKeyUnavailable"))
  }
  let original = binding[:binding_size].to_owned()
  if binding ==
    @publication_host.client_content_store_binding(original, contract, false) {
    Ok((original, false))
  } else if binding ==
    @publication_host.client_content_store_binding(original, contract, true) {
    Ok((original, true))
  } else {
    Err(node_publication_coded_error("PrivateEvidenceKeyUnavailable"))
  }
}

///|
#export_name("clientConfirmNodeContentEvidenceStore")
pub fn client_confirm_node_content_evidence_store(
  binding : Bytes,
  contract : Bytes,
  observed_store : Bytes?,
  adopting : Bool,
) -> Result[Bytes, @node_journal.HostError] {
  node_content_store_adoption(binding, contract, 142).bind(state => {
    let (original, adopted) = state
    match observed_store {
      None if !adopted && !adopting => Ok(b"")
      Some(wire) if wire == contract =>
        if adopted {
          Ok(b"")
        } else {
          Ok(
            @publication_host.client_content_store_binding(
              original, contract, true,
            ),
          )
        }
      _ =>
        Err(node_publication_coded_error("PrivateEvidenceAdoptedStateMissing"))
    }
  })
}

///|
#export_name("clientPlanNodeContentEvidenceDirectory")
pub fn client_plan_node_content_evidence_directory(
  mode : String,
  root_admission : String,
  has_supplied_result_key : Bool,
  directory_exists : Bool,
  store_admission : String,
) -> Result[String, @node_journal.HostError] {
  match
    @publication_host.plan_client_content_key_directory(
      mode, root_admission, has_supplied_result_key, directory_exists, store_admission,
    ) {
    CreateContentKeyDirectory => Ok("create")
    ReadContentKeyDirectory => Ok("reopen")
    ObserveUnopenedContentKeyStore => Ok("observe-store")
    NoContentKeyDirectory => Ok("skip")
    RefuseContentKeyDirectory =>
      Err(node_publication_coded_error("PrivateEvidenceKeyUnavailable"))
    ConflictingContentKeyDirectory =>
      Err(node_publication_coded_error("PrivateEvidenceInitializationConflict"))
  }
}

///|
#export_name("clientSelectNodeEvidenceKey")
pub fn client_select_node_evidence_key(
  installation : ClientNodeLocalJournalInstallation?,
  authority : String,
  fresh : Bool,
  read : (String, Int32) -> @js_async.Promise[Bytes],
  create : (String, Bytes) -> @js_async.Promise[Bytes],
  publication_contract : Bytes?,
  require_adopted : Bool,
) -> @js_async.Promise[Result[Bytes, @node_journal.HostError]] {
  let store = match installation {
    Some(journal) =>
      @publication_host.client_publication_logical_store_binding(
        @publication_host.client_local_journal_installation_store_id(
          journal.installation,
        ),
        "local",
        authority,
      )
    None =>
      @publication_host.client_publication_configured_store_binding(authority)
  }
  @js_async.Promise::from_async(() => {
    guard store is Ok(binding) else {
      return Err(
        node_publication_coded_error("InvalidPrivateEvidenceInstallation"),
      )
    }
    let source = if fresh {
      @publication_host.CreateContentKey
    } else {
      @publication_host.ReopenContentKey
    }
    let material : Ref[Bytes?] = Ref(None)
    defer (if material.val is Some(bytes) { node_retire_content_key(bytes) })
    for step = @publication_host.plan_client_content_evidence_key(
            binding, source,
          ) {
      match step {
        ContentKeyDone(Ok(key)) => {
          material.val = None
          break Ok(key)
        }
        ContentKeyDone(Err(issue)) =>
          break Err(node_publication_content_key_issue(issue))
        ContentKeyRandom(next) =>
          continue next(
              @node_journal.attempt(() => {
                let key = node_content_random_bytes(32)
                material.val = Some(key)
                key
              }),
            )
        ContentKeyRead(file, limit, next) =>
          continue next(
              node_content_file_step(() => {
                let maximum = if file is ContentKeyBinding &&
                  publication_contract is Some(_) {
                  limit + 71
                } else {
                  limit
                }
                read(file.filename(), maximum)
              }).bind(bytes => {
                if file is ContentKeyMaterial {
                  material.val = Some(bytes)
                }
                if file is ContentKeyBinding &&
                  publication_contract is Some(contract) {
                  node_content_store_adoption(bytes, contract, limit).bind(state => {
                    let (original, adopted) = state
                    if require_adopted && !adopted {
                      Err(
                        node_publication_coded_error(
                          "PrivateEvidenceAdoptedStateMissing",
                        ),
                      )
                    } else {
                      Ok(original)
                    }
                  })
                } else {
                  Ok(bytes)
                }
              }),
            )
        ContentKeyCreate(file, bytes, next) =>
          continue next(
              node_content_file_step(() => {
                let wire = if file is ContentKeyBinding &&
                  publication_contract is Some(contract) {
                  @publication_host.client_content_store_binding(
                    bytes, contract, false,
                  )
                } else {
                  bytes
                }
                create(file.filename(), wire)
              }).map(_ => ()),
            )
      }
    }
  })
}
