///|
pub(all) enum ClientEffectPublication[Published] {
  Published(Published)
  NeedsReconciliation
  Failed
}

///|
pub(all) suberror ClientCompletedEffectPublicationIssue {
  ClientEffectCaptureUnavailable
  ClientEffectCaptureRecordUnavailable
}

///|
type ClientEffectPrivateCommit = async () -> Unit

///|
pub(all) struct ClientEffectPublicationPorts[Published] {
  confirm_capture : async () -> Bool
  confirm_record : async () -> Bool
  open_private : () -> ClientEffectPrivateCommit raise
  publish : async () -> ClientEffectPublication[Published]
  remember_failure : (Error) -> Unit raise
  succeeded : (Published) -> Bool
  mark_published : () -> Unit raise
  idempotent : (Published) -> Bool
  release_payloads : async () -> Unit
}

///|
pub async fn[Published] client_publish_effect_outcome(
  disposition : EffectRunPublicationDisposition,
  publish : async () -> Published,
) -> ClientEffectPublication[Published] {
  match disposition {
    EffectRunPublicationDisposition::Publishable => Published(publish())
    EffectRunPublicationDisposition::NeedsReconciliation => NeedsReconciliation
    EffectRunPublicationDisposition::Failed => Failed
  }
}

///|
/// The private holding belongs to the same completed computation even when
/// its Set is not publishable. Keep publication failures separate from
/// post-commit release failures so neither can trigger another send.
pub async fn[Published] client_publish_completed_effect(
  ports : ClientEffectPublicationPorts[Published],
) -> ClientEffectPublication[Published] {
  if !(ports.confirm_capture)() {
    raise ClientEffectCaptureUnavailable
  }
  if !(ports.confirm_record)() {
    raise ClientEffectCaptureRecordUnavailable
  }
  let commit_private = (ports.open_private)()
  let attempted = try {
    commit_private()
    Ok((ports.publish)())
  } catch {
    error => Err(error)
  }
  let result = match attempted {
    Ok(value) => value
    Err(error) => {
      (ports.remember_failure)(error)
      raise error
    }
  }
  if result is Published(publication) {
    if (ports.succeeded)(publication) {
      (ports.mark_published)()
    }
    if (ports.idempotent)(publication) {
      (ports.release_payloads)()
    }
  }
  result
}
