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
