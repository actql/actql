///|
// The registered Host owns authority, signatures, and the answer Write.
// An acknowledged Work connection can return its remaining cleanup to the Host.
priv struct InstalledLocalCheckpointAnswerWork {
  mut connection : @host.ClientLocalConnectionLease?
  publication_store : InstalledLocalStoreAccess
  metadata : @installed_host.NativeLocalReadMetadata
  mut effect : @installed_host.NativeLocalSavedEffectAnswer?
  mut registered_effect : InstalledRegisteredEffectWork?
  mut yielding_checkpoint_answer : Bool
}

///|
fn InstalledLocalRuntime::return_checkpoint_work_connection(
  self : Self,
  connection : @host.ClientLocalConnectionLease,
) -> Unit {
  connection.seal()
  if self.checkpoint_answer is Some(work) &&
    work.connection is Some(borrower) &&
    physical_equal(borrower, connection) {
    work.connection = None
  }
  connection.release()
}

///|
/// The exact original target may enter the Model driver only after the
/// answer ACK and after its Store and Journal Read have been returned.
priv enum InstalledLocalCheckpointTarget {
  AnsweredRun(@installed_host.NativeLocalCheckpointSelection)
  AnsweredPreparation(@installed_host.NativeLocalPreparationSelection)
}

///|
priv struct InstalledLocalCheckpointAnswer {
  wire : String
  target : InstalledLocalCheckpointTarget?
}

///|
// A new Model answer may use the original async Read while its registered
// signing stages run. Replays and the other checkpoint kinds keep their
// original owners and immediate replies.
priv enum InstalledLocalCheckpointAnswerPlan {
  CheckpointReply(InstalledLocalCheckpointAnswer)
  CheckpointModel(InstalledLocalModelCheckpointAnswer)
}

///|
priv struct InstalledLocalModelCheckpointAnswer {
  journal : @installed_host.NativeLocalJournalCapture
  selected : @installed_host.NativeLocalCheckpointSelection
  authorization : @installed_host.NativeLocalModelAuthorizationOriginal
  principal : String
  connection : String
  namespace_id : String
  store : @local_store.Store
  resolution_wire : String
  approval_wire : String?
  checkpoint_cid : String
  may_have_answered : Ref[Bool]
}

///|
fn InstalledLocalModelCheckpointAnswer::reply(
  self : Self,
  answer : Result[
    @host.ClientConfiguredCheckpointReply,
    @installed_host.NativeLocalRegisteredModelAnswerIssue,
  ],
) -> Result[InstalledLocalCheckpointAnswer, InstalledLocalRuntimeIssue] {
  let answer = installed_model_checkpoint_answer_read_reply(
    answer,
    self.may_have_answered,
  )
  project_installed_model_checkpoint_answer(self.checkpoint_cid, answer, reply => {
    self.selected
    .project_configured_answer(reply)
    .map_err(issue => Adoption(issue))
    .map(value => {
      wire: value.0,
      target: value.1.map(target => AnsweredRun(target)),
    })
  })
}

///|
fn InstalledLocalCheckpointAnswerPlan::complete(
  self : Self,
) -> Result[InstalledLocalCheckpointAnswer, InstalledLocalRuntimeIssue] {
  match self {
    CheckpointReply(answer) => Ok(answer)
    CheckpointModel(model) =>
      model.reply(
        model.journal.resolve_signed_model_checkpoint(
          model.selected,
          model.authorization,
          model.principal,
          model.connection,
          model.namespace_id,
          model.store,
          model.resolution_wire,
          model.approval_wire,
        ),
      )
  }
}

///|
// The existing SDK envelope passes the original signed bytes unchanged.
pub(all) struct InstalledLocalSignedCheckpointItem {
  checkpointCid : String
  resolutionWire : String
  approvalEvidenceWire : String
}

///|
// The SDK admits the bounded batch before invoking the bridge. The entire
// batch returns its Journal and Store loans before Work may take ownership.
fn resolve_installed_local_checkpoint_batch(
  lease : InstalledLocalSdkLease,
  items : FixedArray[InstalledLocalSignedCheckpointItem],
  now : () -> Double,
  enter_work : (Array[InstalledLocalCheckpointTarget]) -> Result[
    Unit,
    InstalledLocalRuntimeIssue,
  ],
) -> Result[String, String] {
  run_checkpoint_answer_batch(
    items,
    item => {
      client_resolve_installed_checkpoint(
        lease.original,
        Some(lease.connection),
        None,
        item,
        now(),
      ).map(answer => (answer.wire, answer.target))
    },
    enter_work,
  )
  .map(installed_checkpoint_resolution_batch_wire)
  .map_err(installed_checkpoint_resolution_failure_code)
}

///|
fn configured_checkpoint_batch_failure(
  issue : InstalledLocalRuntimeIssue,
) -> String {
  if issue is Adoption(Journal(AuthorizationDenied)) {
    "CheckpointAnswerDenied"
  } else {
    installed_checkpoint_resolution_failure_code(issue)
  }
}

///|
// The SDK attaches the original signed items to ResolutionUnknown.
fn installed_checkpoint_resolution_failure_code(
  issue : InstalledLocalRuntimeIssue,
) -> String {
  if issue is CheckpointAnswerUnconfirmed(_) {
    "ClientTransportUnknown"
  } else {
    "ClientHostFailure"
  }
}

///|
// Each item is already a JSON object emitted by the original Host.
fn installed_checkpoint_resolution_batch_wire(
  replies : Array[String],
) -> String {
  "{\"results\":[" + replies.join(",") + "]}"
}

///|
priv struct InstalledCheckpointAnswerBatch[Target] {
  replies : Array[String]
  targets : Array[Target]
}

///|
fn[Target] InstalledCheckpointAnswerBatch::append(
  self : Self[Target],
  answer : Result[(String, Target?), InstalledLocalRuntimeIssue],
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  answer
  .map(pair => {
    self.replies.push(pair.0)
    if pair.1 is Some(target) {
      self.targets.push(target)
    }
  })
  .map_err(issue => {
    installed_checkpoint_answer_failure(issue, !self.replies.is_empty())
  })
}

///|
fn[Target] InstalledCheckpointAnswerBatch::finish(
  self : Self[Target],
  enter_work : (Array[Target]) -> Result[Unit, InstalledLocalRuntimeIssue],
) -> Array[String] {
  if !self.targets.is_empty() {
    // Hand off the whole ordered set once, with no wait for physical Work.
    // Refusal cannot change the replies already acknowledged by the Journal.
    enter_work(self.targets) |> ignore
  }
  self.replies
}

///|
fn[Item, Target] run_checkpoint_answer_batch(
  items : FixedArray[Item],
  answer_and_return : (Item) -> Result[
    (String, Target?),
    InstalledLocalRuntimeIssue,
  ],
  enter_work : (Array[Target]) -> Result[Unit, InstalledLocalRuntimeIssue],
) -> Result[Array[String], InstalledLocalRuntimeIssue] {
  let batch : InstalledCheckpointAnswerBatch[Target] = {
    replies: Array(capacity=items.length()),
    targets: Array(capacity=items.length()),
  }
  for item in items {
    if batch.append(answer_and_return(item)) is Err(issue) {
      return Err(issue)
    }
  }
  Ok(batch.finish(enter_work))
}

///|
fn installed_checkpoint_answer_failure(
  issue : InstalledLocalRuntimeIssue,
  may_have_answered : Bool,
) -> InstalledLocalRuntimeIssue {
  if issue is CheckpointAnswerUnconfirmed(_) {
    issue
  } else if may_have_answered {
    CheckpointAnswerUnconfirmed(issue)
  } else {
    issue
  }
}

///|
fn InstalledLocalRuntime::close_checkpoint_answer(
  self : Self,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  match self.checkpoint_answer {
    None => Ok(())
    Some(work) => {
      if work.registered_effect is Some(registered) {
        if !registered.close() {
          return Err(Adoption(OriginalResourceScopePending))
        }
        work.registered_effect = None
      }
      (match work.effect {
        None =>
          work.publication_store.close().map_err(issue => Submission(issue))
        Some(effect) =>
          match self.journal {
            None => Err(Adoption(OriginalResourceScopePending))
            Some(journal) =>
              effect
              .return_effect_children(
                journal,
                work.publication_store.store,
                work.publication_store.operation,
              )
              .map_err(installed_saved_effect_answer_issue)
              .bind(_ => {
                work.publication_store
                .close()
                .map_err(issue => Submission(issue))
              })
              .bind(_ => {
                effect
                .close_after_store()
                .map_err(installed_saved_effect_answer_issue)
              })
          }
      }).bind(_ => {
        guard self.journal is Some(journal) &&
          journal.return_original_read_metadata(work.metadata) else {
          return Err(Adoption(OriginalResourceScopePending))
        }
        self.checkpoint_answer = None
        Ok(())
      })
    }
  }
}

///|
fn client_resolve_installed_checkpoint(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  configured_reviewer : (String, () -> Bytes?)?,
  item : InstalledLocalSignedCheckpointItem,
  now : Double,
) -> Result[InstalledLocalCheckpointAnswer, InstalledLocalRuntimeIssue] {
  let approval = if item.approvalEvidenceWire.is_empty() {
    None
  } else {
    Some(item.approvalEvidenceWire)
  }
  let may_have_answered = Ref(false)
  with_installed_checkpoint_read(original, connection, (
    access,
    journal,
    runtime,
  ) => {
    if access is ActiveRunRead(_, _) &&
      original.active_target_checkpoint() != Some(item.checkpointCid) {
      return Err(Adoption(OriginalResourceScopePending))
    }
    resolve_installed_checkpoint_in_original_read(
      original,
      access,
      journal,
      runtime,
      item.checkpointCid,
      item.resolutionWire,
      approval,
      now,
      may_have_answered,
      configured_reviewer~,
    ).bind(plan => plan.complete())
  }).map_err(issue => {
    installed_checkpoint_answer_failure(issue, may_have_answered.val)
  })
}

///|
#export_name("clientInstalledConfiguredHttpsResolve")
pub fn client_installed_configured_https_resolve(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : (String) -> Bytes?,
  items : FixedArray[InstalledLocalSignedCheckpointItem],
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  ports : InstalledLocalCheckpointPorts,
  realization : String,
  begin_timing : @installed_host.ConfiguredCheckpointTiming,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    guard original.configured_https_scope is Some(_) else {
      return Err("CheckpointAnswerDenied")
    }
    let reviewer = Some((principal, () => current_account(principal)))
    let enter_work = targets => {
      original.start_checkpoint_work(
        targets,
        now,
        yield_turn,
        ports,
        configured_reviewer=reviewer,
        https_target=Some((realization, current_account)),
      )
    }
    resolve_configured_checkpoint_batch(
      original, reviewer, items, now, yield_turn, enter_work, begin_timing,
    ).map_err(configured_checkpoint_batch_failure)
  })
}

///|
async fn resolve_configured_checkpoint_batch(
  original : InstalledLocalRuntime,
  reviewer : (String, () -> Bytes?)?,
  items : FixedArray[InstalledLocalSignedCheckpointItem],
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  enter_work : (Array[InstalledLocalCheckpointTarget]) -> Result[
    Unit,
    InstalledLocalRuntimeIssue,
  ],
  begin_timing : @installed_host.ConfiguredCheckpointTiming,
) -> Result[String, InstalledLocalRuntimeIssue] noraise {
  let batch : InstalledCheckpointAnswerBatch[InstalledLocalCheckpointTarget] = {
    replies: Array(capacity=items.length()),
    targets: Array(capacity=items.length()),
  }
  for item in items {
    let answer = answer_configured_checkpoint(
      original, reviewer, item, now, yield_turn, begin_timing,
    ).map(answer => (answer.wire, answer.target))
    if batch.append(answer) is Err(issue) {
      return Err(issue)
    }
  }
  Ok(installed_checkpoint_resolution_batch_wire(batch.finish(enter_work)))
}

///|
async fn answer_configured_checkpoint(
  original : InstalledLocalRuntime,
  reviewer : (String, () -> Bytes?)?,
  item : InstalledLocalSignedCheckpointItem,
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  begin_timing : @installed_host.ConfiguredCheckpointTiming,
) -> Result[InstalledLocalCheckpointAnswer, InstalledLocalRuntimeIssue] noraise {
  let end_item = begin_timing("item")
  defer end_item()
  if original.active_run_control_store() is Some(_) {
    // A foreground Effect control Read only lends its current target during
    // the synchronous operation. It cannot be kept across a turn.
    return client_resolve_installed_checkpoint(
      original,
      None,
      reviewer,
      item,
      now(),
    )
  }
  let (work, journal, runtime) = match original.open_checkpoint_answer(None) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let may_have_answered = Ref(false)
  let approval = if item.approvalEvidenceWire.is_empty() {
    None
  } else {
    Some(item.approvalEvidenceWire)
  }
  let end_read_entry = begin_timing("read-entry")
  let entered = Ref(false)
  let reply = journal
    .with_original_read_async(
      _ => {
        entered.val = true
        end_read_entry()
        work.yielding_checkpoint_answer = true
        defer {
          work.yielding_checkpoint_answer = false
        }
        if journal.yield_before_configured_checkpoint_selection(() => {
            await_installed_local_turn(yield_turn)
          })
          is Err(issue) {
          return Err(Adoption(issue))
        }
        let selected = {
          let end_select = begin_timing("select")
          defer end_select()
          resolve_installed_checkpoint_in_original_read(
            original,
            AnswerWork(work),
            journal,
            runtime,
            item.checkpointCid,
            item.resolutionWire,
            approval,
            now(),
            may_have_answered,
            configured_reviewer=reviewer,
            begin_timing~,
          )
        }
        match selected {
          Ok(CheckpointReply(reply)) => Ok(reply)
          Ok(CheckpointModel(model)) => {
            let answer = model.journal.resolve_signed_model_checkpoint_cooperatively(
              model.selected,
              model.authorization,
              model.principal,
              model.connection,
              model.namespace_id,
              model.store,
              model.resolution_wire,
              model.approval_wire,
              () => {
                if !await_installed_local_turn(yield_turn) {
                  return Err(@installed_host.OriginalResourceScopePending)
                }
                let end_recheck = begin_timing("policy-recheck")
                defer end_recheck()
                guard reviewer is Some((principal, current_account)) else {
                  return Err(@installed_host.Journal(AuthorizationDenied))
                }
                let original_scope = @host.client_request_authority_scope_cid(
                  model.selected.request(),
                )
                journal
                .bind_configured_checkpoint_resolution_in_original_read(
                  runtime,
                  principal,
                  current_account,
                  expected_scope=Some(original_scope),
                )
                .bind(policy => {
                  guard policy.subjects() == (model.principal, model.connection) &&
                    policy.sdk_publication_store() is Some(installation) &&
                    installation.namespace_id == model.namespace_id else {
                    return Err(@installed_host.Journal(AuthorizationDenied))
                  }
                  Ok(())
                })
              },
              begin_timing,
            )
            model.reply(answer)
          }
          Err(issue) => Err(issue)
        }
      },
      retained_metadata=work.metadata,
    )
    .map_err(issue => Adoption(issue))
    .bind(value => value)
  if !entered.val {
    end_read_entry()
  }
  let returned = {
    let end_return = begin_timing("return")
    defer end_return()
    original.close_checkpoint_answer()
  }
  let completed = match reply {
    Err(issue) => Err(issue)
    Ok(value) => returned.map(_ => value)
  }
  completed.map_err(issue => {
    installed_checkpoint_answer_failure(issue, may_have_answered.val)
  })
}

///|
#export_name("clientInstalledLocalCheckpoints")
pub fn client_installed_local_checkpoints(
  lease : InstalledLocalSdkLease,
  after : String,
  limit : Int32,
  checkpoint_id : String,
  now : Double,
) -> Result[String, (String, InstalledLocalRuntimeIssue)] {
  read_installed_checkpoints(
    lease.original,
    Some(lease.connection),
    None,
    after,
    limit,
    checkpoint_id,
    now,
  ).map_err(issue => {
    installed_run_read_public_issue(issue, "CheckpointLookupUnavailable")
  })
}

///|
#export_name("clientInstalledConfiguredHttpsCheckpoints")
pub fn client_installed_configured_https_checkpoints(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : Bytes,
  after : String,
  limit : Int32,
  checkpoint_id : String,
  now : Double,
) -> Result[String, (String, InstalledLocalRuntimeIssue)] {
  guard original.configured_https_scope is Some(_) else {
    return Err(("RunStateAccessDenied", Adoption(Closed)))
  }
  read_installed_checkpoints(
    original,
    None,
    Some((principal, current_account)),
    after,
    limit,
    checkpoint_id,
    now,
  ).map_err(issue => {
    installed_run_read_public_issue(issue, "CheckpointLookupUnavailable")
  })
}

///|
fn read_installed_checkpoints(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  https_subject : (String, Bytes)?,
  after : String,
  limit : Int32,
  checkpoint_id : String,
  now : Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  with_installed_checkpoint_read(original, connection, (
    access,
    journal,
    runtime,
  ) => {
    let (authority, installation) = match
      journal.bind_pending_checkpoint_read_in_original_read(
        runtime, https_subject,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Adoption(issue))
    }
    let read = store => {
      journal
      .read_pending_checkpoint_summaries_in_original_read(
        authority,
        installation.namespace_id,
        store,
        now,
        after,
        limit,
        if checkpoint_id.is_empty() {
          None
        } else {
          Some(checkpoint_id)
        },
      )
      .map_err(issue => Adoption(issue))
    }
    match access {
      ActiveRunRead(store, _) => read(store)
      AnswerWork(work) =>
        work.with_store(original, runtime, journal, installation, read)
    }
  })
}

///|
/// A live Run can lend its control Read for an authenticated observation.
/// Only a separate answer owns a Write or can hand off another continuation.
priv enum InstalledLocalCheckpointRead {
  ActiveRunRead(@local_store.Store, @installed_host.NativeLocalStoreOperation)
  AnswerWork(InstalledLocalCheckpointAnswerWork)
}

///|
fn[T] with_installed_checkpoint_read(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  read : (
    InstalledLocalCheckpointRead,
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalPackagedRuntime,
  ) -> Result[T, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  if original.active_run_control_store() is Some(active) {
    guard connection.map(lease => lease.is_open()).unwrap_or(true) &&
      original.runtime is Some(runtime) &&
      active.operation is Some(operation) &&
      active.store is Some(store) else {
      return Err(Adoption(OriginalResourceScopePending))
    }
    return original
      .with_installed_source_control_read(journal => {
        read(ActiveRunRead(store, operation), journal, runtime)
      })
      .map_err(issue => Adoption(issue))
      .bind(value => value)
  }
  with_installed_checkpoint_store(original, connection, (
    _,
    work,
    journal,
    runtime,
  ) => read(AnswerWork(work), journal, runtime))
}

///|
#export_name("clientInstalledLocalCheckpointReview")
pub fn client_installed_local_checkpoint_review(
  lease : InstalledLocalSdkLease,
  checkpoint_cid : String,
  max_bytes : Int32,
  now : Double,
) -> Result[String, String] {
  read_installed_checkpoint_review(
    lease.original,
    Some(lease.connection),
    None,
    checkpoint_cid,
    max_bytes,
    now,
  )
}

///|
#export_name("clientInstalledConfiguredHttpsCheckpointReview")
pub fn client_installed_configured_https_checkpoint_review(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : Bytes,
  checkpoint_cid : String,
  max_bytes : Int32,
  now : Double,
) -> Result[String, String] {
  guard original.configured_https_scope is Some(_) else {
    return Err("CheckpointReviewDenied")
  }
  read_installed_checkpoint_review(
    original,
    None,
    Some((principal, current_account)),
    checkpoint_cid,
    max_bytes,
    now,
  )
}

///|
fn read_installed_checkpoint_review(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  https_subject : (String, Bytes)?,
  checkpoint_cid : String,
  max_bytes : Int32,
  now : Double,
) -> Result[String, String] {
  with_installed_checkpoint_store(original, connection, (
    original,
    work,
    journal,
    runtime,
  ) => {
    let (authority, installation) = match
      journal.bind_pending_checkpoint_read_in_original_read(
        runtime, https_subject,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Adoption(issue))
    }
    work.with_store(original, runtime, journal, installation, store => {
      Ok(
        journal.read_checkpoint_public_review_in_original_read(
          authority,
          installation.namespace_id,
          checkpoint_cid,
          store,
          max_bytes,
          now,
        ),
      )
    })
  })
  .map_err(issue => {
    match issue {
      Adoption(Journal(AuthorizationDenied)) => "CheckpointReviewDenied"
      _ => "CheckpointReviewUnavailable"
    }
  })
  .bind(review => review)
}

///|
fn[T] with_installed_local_checkpoint_work(
  lease : InstalledLocalSdkLease,
  perform : (
    InstalledLocalRuntime,
    InstalledLocalCheckpointAnswerWork,
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalPackagedRuntime,
  ) -> Result[T, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  with_installed_checkpoint_store(
    lease.original,
    Some(lease.connection),
    perform,
  )
}

///|
fn[T] with_installed_checkpoint_store(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  perform : (
    InstalledLocalRuntime,
    InstalledLocalCheckpointAnswerWork,
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalPackagedRuntime,
  ) -> Result[T, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  let (work, journal, runtime) = match
    original.open_checkpoint_answer(connection) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let reply = journal
    .with_original_read(
      _ => perform(original, work, journal, runtime),
      retained_metadata=work.metadata,
    )
    .map_err(issue => Adoption(issue))
    .bind(value => value)
  let returned = original.close_checkpoint_answer()
  match reply {
    Err(issue) => Err(issue)
    Ok(value) => returned.map(_ => value)
  }
}

///|
fn InstalledLocalRuntime::open_checkpoint_answer(
  self : Self,
  connection : @host.ClientLocalConnectionLease?,
) -> Result[
  (
    InstalledLocalCheckpointAnswerWork,
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalPackagedRuntime,
  ),
  InstalledLocalRuntimeIssue,
] {
  guard connection.map(lease => lease.is_open()).unwrap_or(true) &&
    self.journal is Some(journal) &&
    self.runtime is Some(runtime) &&
    self.foreground_submission() is None &&
    self.saved_read is None &&
    self.checkpoint_answer is None else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  guard journal.lend_original_read_metadata() is Some(metadata) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let work = {
    connection,
    publication_store: local_store_access(),
    metadata,
    effect: None,
    registered_effect: None,
    yielding_checkpoint_answer: false,
  }
  self.checkpoint_answer = Some(work)
  Ok((work, journal, runtime))
}

///|
fn installed_checkpoint_run_policy(
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  configured_reviewer : (String, () -> Bytes?)?,
) -> Result[
  @installed_host.NativeLocalRunPolicyBinding,
  InstalledLocalRuntimeIssue,
] {
  let policy = match configured_reviewer {
    Some((principal, account)) =>
      journal.bind_configured_checkpoint_resolution_in_original_read(
        runtime, principal, account,
      )
    None => journal.bind_adopted_sdk_run_policy_in_original_read()
  }
  policy.map_err(issue => Adoption(issue))
}

///|
fn resolve_installed_checkpoint_in_original_read(
  original : InstalledLocalRuntime,
  access : InstalledLocalCheckpointRead,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  checkpoint_cid : String,
  resolution_wire : String,
  approval_wire : String?,
  now : Double,
  may_have_answered : Ref[Bool],
  configured_reviewer~ : (String, () -> Bytes?)? = None,
  begin_timing~ : @installed_host.ConfiguredCheckpointTiming = _ => () => (),
) -> Result[InstalledLocalCheckpointAnswerPlan, InstalledLocalRuntimeIssue] {
  let policy = match
    installed_checkpoint_run_policy(journal, runtime, configured_reviewer) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (principal, connection) = policy.subjects()
  guard policy.sdk_publication_store() is Some(installation) else {
    return Err(Adoption(CustodyLost))
  }
  let selected = match
    journal.select_signed_local_checkpoint_in_original_read(
      principal,
      connection,
      checkpoint_cid,
      resolution_wire,
      approval_wire,
      installation.namespace_id,
      now,
      configured_reviewer~,
      control=match access {
        ActiveRunRead(_, operation) => Some(operation)
        AnswerWork(_) => None
      },
    ) {
    Ok(Some(AnswerCheckpointCidMismatch)) =>
      return Ok(
        CheckpointReply(
          refused_installed_model_checkpoint_answer(
            checkpoint_cid, "ResolutionCheckpointMismatch",
          ),
        ),
      )
    Ok(Some(AnswerPrincipalMismatch)) =>
      return Ok(
        CheckpointReply(
          refused_installed_model_checkpoint_answer(
            checkpoint_cid, "AnswerPrincipalMismatch",
          ),
        ),
      )
    Ok(Some(PreparationSignedCheckpoint(selected))) => {
      guard access is AnswerWork(work) else {
        return Err(Adoption(OriginalResourceScopePending))
      }
      return work
        .with_store(original, runtime, journal, installation, store => {
          journal
          .answer_preparation_in_original_read(
            policy,
            selected,
            store,
            SignedResolution(resolution_wire, approval_wire),
            may_have_answered,
          )
          .map(pair => {
            wire: pair.0,
            target: pair.1.map(value => AnsweredPreparation(value)),
          })
          .map_err(issue => {
            installed_saved_effect_answer_issue(SavedEffectAnswerSigning(issue))
          })
        })
        .map(answer => CheckpointReply(answer))
    }
    Ok(Some(RecordedSignedCheckpoint(result))) =>
      return Ok(
        CheckpointReply(installed_saved_effect_reply(result, checkpoint_cid)),
      )
    Ok(Some(ArchivedSignedModelCheckpoint(recorded))) => {
      guard access is AnswerWork(_) else {
        return Err(Adoption(OriginalResourceScopePending))
      }
      if configured_reviewer is Some((authenticated, _)) &&
        authenticated != principal {
        return Err(Adoption(Journal(AuthorizationDenied)))
      }
      let authorization = match
        installed_model_checkpoint_authorization(journal, principal, connection) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let answer = journal
        .resolve_archived_signed_model_checkpoint(
          recorded,
          authorization,
          principal,
          connection,
          installation.namespace_id,
          resolution_wire,
          approval_wire,
          begin_timing,
        )
        .map_err(issue => InstalledLocalRuntimeIssue::CheckpointAnswer(issue))
      return project_installed_model_checkpoint_answer(checkpoint_cid, answer, reply => {
        guard reply.model_resume_target() is None &&
          reply.client_resolution_wire(checkpoint_cid) is Some(wire) else {
          return Err(Adoption(CustodyLost))
        }
        Ok({ wire, target: None, })
      }).map(answer => CheckpointReply(answer))
    }
    Ok(Some(ActiveSignedCheckpoint(active))) => Ok(Some(active))
    Ok(None) => Ok(None)
    Err(issue) => Err(issue)
  }
  guard access is AnswerWork(work) else {
    return match selected {
      Err(issue) => Err(Adoption(issue))
      _ => Err(Adoption(OriginalResourceScopePending))
    }
  }
  if selected is Ok(Some(effect)) &&
    (
      effect.checkpoint_kind() == @checkpoint.EffectSet ||
      effect.checkpoint_kind() == @checkpoint.ReadAccess
    ) {
    return work
      .resolve_saved_effect(
        original,
        journal,
        runtime,
        policy,
        installation,
        effect,
        resolution_wire,
        approval_wire,
        now,
        may_have_answered,
        configured_reviewer~,
      )
      .map(answer => CheckpointReply(answer))
  }
  if configured_reviewer is Some((authenticated, _)) &&
    authenticated != principal {
    return Err(Adoption(Journal(AuthorizationDenied)))
  }
  select_installed_model_answer(
    checkpoint_cid,
    selected,
    answer => CheckpointReply(answer),
    selected => {
      guard selected.checkpoint_kind() == @checkpoint.ModelInvocation else {
        return Ok(
          CheckpointReply(
            refused_installed_model_checkpoint_answer(
              checkpoint_cid, "CheckpointNotFound",
            ),
          ),
        )
      }
      let authorization = match
        installed_model_checkpoint_authorization(journal, principal, connection) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      work.with_store(original, runtime, journal, installation, store => {
        Ok(
          CheckpointModel({
            journal,
            selected,
            authorization,
            principal,
            connection,
            store,
            namespace_id: installation.namespace_id,
            resolution_wire,
            approval_wire,
            checkpoint_cid,
            may_have_answered,
          }),
        )
      })
    },
  )
}

///|
fn installed_model_checkpoint_authorization(
  journal : @installed_host.NativeLocalJournalCapture,
  principal : String,
  connection : String,
) -> Result[
  @installed_host.NativeLocalModelAuthorizationOriginal,
  InstalledLocalRuntimeIssue,
] {
  match journal.adopted_sdk_model_authorization_in_original_read() {
    Ok(Some((settings, authorization))) if settings.principal == principal &&
      settings.connection == connection => Ok(authorization)
    Ok(_) => Err(Adoption(CustodyLost))
    Err(issue) => Err(Adoption(issue))
  }
}

///|
fn installed_model_checkpoint_answer_read_reply(
  answer : Result[
    @host.ClientConfiguredCheckpointReply,
    @installed_host.NativeLocalRegisteredModelAnswerIssue,
  ],
  may_have_answered : Ref[Bool],
) -> Result[@host.ClientConfiguredCheckpointReply, InstalledLocalRuntimeIssue] {
  match answer {
    Ok(reply) => {
      may_have_answered.val = true
      Ok(reply)
    }
    Err(@installed_host.RegisteredModelAnswerCommitUnconfirmed(_) as issue) => {
      may_have_answered.val = true
      Err(CheckpointAnswer(issue))
    }
    Err(issue) => Err(CheckpointAnswer(issue))
  }
}

///|
fn[T] select_installed_model_answer(
  checkpoint_cid : String,
  selection : Result[
    @installed_host.NativeLocalCheckpointSelection?,
    @installed_host.NativeLocalAdoptionIssue,
  ],
  refuse : (InstalledLocalCheckpointAnswer) -> T,
  apply : (@installed_host.NativeLocalCheckpointSelection) -> Result[
    T,
    InstalledLocalRuntimeIssue,
  ],
) -> Result[T, InstalledLocalRuntimeIssue] {
  let selected = match selection {
    Ok(Some(selected)) => selected
    Ok(None) =>
      return Ok(
        refuse(
          refused_installed_model_checkpoint_answer(
            checkpoint_cid, "CheckpointNotFound",
          ),
        ),
      )
    Err(InvalidInput) =>
      return Ok(
        refuse(
          refused_installed_model_checkpoint_answer(
            checkpoint_cid, "InvalidResolution",
          ),
        ),
      )
    Err(issue) => return Err(Adoption(issue))
  }
  apply(selected)
}

///|
fn project_installed_model_checkpoint_answer(
  checkpoint_cid : String,
  answer : Result[
    @host.ClientConfiguredCheckpointReply,
    InstalledLocalRuntimeIssue,
  ],
  project : (@host.ClientConfiguredCheckpointReply) -> Result[
    InstalledLocalCheckpointAnswer,
    InstalledLocalRuntimeIssue,
  ],
) -> Result[InstalledLocalCheckpointAnswer, InstalledLocalRuntimeIssue] {
  match answer {
    Ok(reply) => project(reply)
    Err(CheckpointAnswer(@installed_host.RegisteredModelAnswerNotFound)) =>
      return Ok(
        refused_installed_model_checkpoint_answer(
          checkpoint_cid, "CheckpointNotFound",
        ),
      )
    Err(CheckpointAnswer(@installed_host.RegisteredModelAnswerInvalidProof)) =>
      return Ok(
        refused_installed_model_checkpoint_answer(
          checkpoint_cid, "ResolutionAuthenticationFailed",
        ),
      )
    Err(
      CheckpointAnswer(
        @installed_host.RegisteredModelAnswerCancelled
        | @installed_host.RegisteredModelAnswerInvalidBinding,
      ),
    ) =>
      return Ok(
        refused_installed_model_checkpoint_answer(
          checkpoint_cid, "InvalidResolution",
        ),
      )
    Err(issue) => return Err(issue)
  }
}

///|
fn refused_installed_model_checkpoint_answer(
  checkpoint_cid : String,
  reason : String,
) -> InstalledLocalCheckpointAnswer {
  {
    wire: @host.client_checkpoint_resolution_refusal_wire(
      checkpoint_cid, "invalid", reason,
    ),
    target: None,
  }
}

///|
fn[T] InstalledLocalCheckpointAnswerWork::with_store(
  self : Self,
  original : InstalledLocalRuntime,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  installation : @client.ClientLocalRunInstallationData,
  perform : (@local_store.Store) -> Result[T, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  // The Model operations borrow the Store inside their own Journal Read.
  self.publication_store
  .open(runtime, journal, installation, original.root_primitives)
  .map_err(issue => Submission(issue))
  .bind(perform)
}
