///|
/// Publish the common Model claim through the existing native Journal CAS.
/// A lease can leave this boundary only after both the COMMIT and its
/// original Read return. A caller must restore the pending original before
/// retrying an uncertain result. Model Entry still has its own send fence.
pub fn[Issue] commit_native_model_resume_claim(
  transition : @host.ClientModelResumeTransition,
  with_read : (
    (NativeLocalJournalCapture) -> Result[
      NativeJournalCommitReceipt,
      NativeLocalAdoptionIssue,
    ],
  ) -> Result[NativeJournalCommitReceipt, Issue],
  current : () -> Result[Unit, NativeClientRunJournalIssue],
  commit_issue : (NativeClientRunJournalIssue) -> Issue,
  unknown : (Issue?) -> Issue,
) -> Result[@host.ClientModelResumeClaim, Issue] {
  guard transition.write is Some(plan) else {
    return match transition.claim {
      @host.ModelClaimed(_) | @host.ModelClaimedForStop(_) =>
        Err(commit_issue(CustodyLost))
      _ => Ok(transition.claim)
    }
  }
  match
    compare_exchange_native_journal_plan(
      with_read,
      plan,
      current,
      commit_issue,
      issue => Some(issue),
    ) {
    @host.Committed(_) => Ok(transition.claim)
    @host.Conflict(issue)
    | @host.DefinitelyNotCommitted(issue)
    | @host.Unavailable(issue) => Err(issue)
    @host.OutcomeUnknown(_, issue) => Err(unknown(issue))
  }
}
