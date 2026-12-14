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
type EffectPublicationResume[Value, Reply] = (Value) -> Reply raise

///|
type EffectPublicationCommit[Prepared, Reply] = (
  EffectPublicationResume[Result[Prepared, Error], Reply],
) -> Reply raise

///|
/// Resume the same lifecycle after either a synchronous operation on a
/// borrowed Store or asynchronous I/O. The host supplies the physical calls.
pub(all) struct ClientEffectPublicationPorts[Capture, Prepared, Published, Reply] {
  confirm_capture : (EffectPublicationResume[Capture?, Reply]) -> Reply raise
  confirm_record : (Capture, EffectPublicationResume[Bool, Reply]) -> Reply raise
  open_private : (Capture) -> EffectPublicationCommit[Prepared, Reply] raise
  publish : (
    Prepared,
    EffectPublicationResume[
      Result[ClientEffectPublication[Published], Error],
      Reply,
    ],
  ) -> Reply raise
  remember_failure : (Error) -> Unit raise
  succeeded : (Published) -> Bool
  mark_published : (Published) -> Unit raise
  idempotent : (Published) -> Bool
  release_payloads : (Published, () -> Reply) -> Reply raise
  finish : (ClientEffectPublication[Published]) -> Reply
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
pub fn[Capture, Prepared, Published, Reply] client_publish_completed_effect(
  ports : ClientEffectPublicationPorts[Capture, Prepared, Published, Reply],
) -> Reply raise {
  let remember = error => {
    (ports.remember_failure)(error)
    raise error
  }
  let finish = outcome => {
    match outcome {
      Err(error) => remember(error)
      Ok(result) => {
        if result is Published(publication) {
          if (ports.succeeded)(publication) {
            (ports.mark_published)(publication)
          }
          if (ports.idempotent)(publication) {
            return (ports.release_payloads)(publication, () => {
              (ports.finish)(result)
            })
          }
        }
        (ports.finish)(result)
      }
    }
  }
  (ports.confirm_capture)(capture => {
    guard capture is Some(original) else {
      raise ClientEffectCaptureUnavailable
    }
    (ports.confirm_record)(original, confirmed => {
      if !confirmed {
        raise ClientEffectCaptureRecordUnavailable
      }
      let commit = (ports.open_private)(original)
      commit(prepared => {
        match prepared {
          Err(error) => remember(error)
          Ok(value) => (ports.publish)(value, finish)
        }
      })
    })
  })
}
