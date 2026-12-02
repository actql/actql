///|
/// The original Submission, Run and complete bounded Task material were
/// observed together. Retain their coordinates and mark. The live caller
/// already owns the exact immutable Run and Submission bodies.
struct ClientSavedSubmissionPointFacts {
  stamp : ClientJournalOriginalDataStamp
  run_key : String
  run_revision : Int64
  submission_key : String
  submission_revision : Int64
  task_materials_cid : String?
}

///|
/// Compare a complete physical read against the original owned bodies. This
/// only prepares DATA for its owner to retain after actual Read return.
pub fn[Plan] prepare_client_saved_submission_point_facts(
  stamp : ClientJournalOriginalDataStamp,
  observed : ClientSavedSubmissionSnapshot,
  run : ClientJournalPhysicalRow,
  submission_key : String,
  submission_body : Bytes,
  task_materials : ClientTaskMaterialsOriginal[Plan]?,
) -> ClientSavedSubmissionPointFacts? {
  guard stamp.is_current() &&
    observed.run is Some(selected) &&
    observed.inspection is Some(inspected) &&
    selected.key == run.key &&
    selected.revision == run.revision &&
    selected.body == run.body &&
    observed.submission.key == submission_key &&
    observed.submission.revision >= 0L &&
    observed.submission.body == submission_body else {
    return None
  }
  match task_materials {
    None => {
      guard inspected.task_materials_cid is None &&
        observed.task_materials is None else {
        return None
      }
    }
    Some(original) => {
      guard inspected.task_materials_cid == Some(original.cid) &&
        observed.task_materials == Some(original.wire) else {
        return None
      }
    }
  }
  Some({
    stamp,
    run_key: run.key,
    run_revision: run.revision,
    submission_key,
    submission_revision: observed.submission.revision,
    task_materials_cid: inspected.task_materials_cid,
  })
}

///|
/// Return only the exact revision for the original owner's retained
/// Submission body. Current access and cancellation remain with the caller.
pub fn ClientSavedSubmissionPointFacts::submission_revision(
  self : ClientSavedSubmissionPointFacts,
  stamp : ClientJournalOriginalDataStamp,
  run_key : String,
  run_revision : Int64,
  submission_key : String,
  task_materials_cid : String?,
) -> Int64? {
  guard self.stamp.same_original_data(stamp) &&
    self.run_key == run_key &&
    self.run_revision == run_revision &&
    self.submission_key == submission_key &&
    self.task_materials_cid == task_materials_cid else {
    return None
  }
  Some(self.submission_revision)
}

///|
/// Immutable admission facts from the same authenticated Saved attach. The
/// existing Common point generation proves its own connection and marks. The
/// caller retains the measured bytes and carries fresh auth for each use.
struct ClientSavedAttachmentFacts {
  point : ClientJournalReadPoint
  snapshot : ClientSavedSubmissionSnapshot
  namespace_id : String
  scope : String
  definition : String
  run_key : String
}

///|
/// Called only after the original bounded locator, Submission, Run and Task
/// admission all succeeded under this reader. A cancelled or effectful Run
/// still takes its full original admission and current path.
pub fn prepare_client_saved_attachment_facts(
  stamp : ClientJournalOriginalDataStamp,
  reader : Int64,
  snapshot : ClientSavedSubmissionSnapshot,
) -> ClientSavedAttachmentFacts? {
  guard snapshot.run is Some(row) &&
    snapshot.inspection is Some(_) &&
    snapshot.record.run_admission is Some(_) &&
    decode_client_run_journal_row_with_observation_originals(row.body)
    is Ok((run, _, _)) &&
    run.cancellation_head is None &&
    run.effect_material_originals is None &&
    @publication.run_definition_namespace(run.definition) is Some(namespace_id) else {
    return None
  }
  let observed : Result[ClientJournalPhysicalRow?, Unit] = Ok(Some(row))
  retain_client_journal_read_point(
    stamp,
    reader,
    ReadKey({ namespace_name: "client_runs", key: row.key, }),
    observed,
  ).map(point => {
    point,
    snapshot,
    namespace_id,
    scope: client_request_authority_scope_cid(run.request),
    definition: @publication.publication_contract_identity(run.definition),
    run_key: row.key,
  })
}

///|
/// Select the admitted data for this exact original Run. A new mark, an
/// unfinished original Read or different coordinates require fresh reads.
pub fn ClientSavedAttachmentFacts::select(
  self : ClientSavedAttachmentFacts,
  stamp : ClientJournalOriginalDataStamp,
  reader : Int64,
  returned : Int64,
  namespace_id : String,
  scope : String,
  definition : String,
) -> ClientSavedSubmissionSnapshot? {
  guard self.namespace_id == namespace_id &&
    self.scope == scope &&
    self.definition == definition else {
    return None
  }
  let maximum_read_body = (extent : Int64) => {
    if extent <= 262144L {
      Ok(())
    } else {
      Err(())
    }
  }
  if self.point.lookup(
      stamp,
      reader,
      returned,
      { namespace_name: "client_runs", key: self.run_key, },
      maximum_read_body,
    )
    is Ok(PointObserved(Some(_))) {
    Some(self.snapshot)
  } else {
    None
  }
}
