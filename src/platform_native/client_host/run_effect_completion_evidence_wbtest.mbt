///|
test "File publication preserves Result ordinals and commits shared original policies once" {
  let cid = "sha256:" + "1".repeat(64)
  fn policy(data : String) -> @publication.PublicationContract {
    @publication.issue_initial_result_retention(
      cid, data, "2099-01-01T00:00:00.000Z", "2099-01-02T00:00:00.000Z", "2099-01-03T00:00:00.000Z",
      cid, "2099-01-04T00:00:00.000Z", cid, 65536, 8192, 64,
    ).unwrap()
  }
  let a = policy(cid)
  let b = policy("sha256:" + "2".repeat(64))
  let same = @publication.admit_publication_contract(
    "result_retention_policy",
    @publication.publication_contract_json(a),
    65536,
    8192,
    64,
  ).unwrap()
  let originals = [a, same, b, a]
  let admitted = file_effect_retention_set(originals, 4).unwrap()
  assert_eq(
    admitted.map(@publication.publication_contract_json),
    [a, b].map(@publication.publication_contract_json),
  )
  assert_eq(
    originals.map(@publication.publication_contract_json),
    [a, a, b, a].map(@publication.publication_contract_json),
  )
  assert_true(
    file_effect_retention_set(originals, 3)
    is Err(Admission(ResultEvidence(ResultEvidenceCount))),
  )
  assert_true(
    file_effect_retention_set([a], 2)
    is Err(Admission(ResultEvidence(ResultEvidenceCount))),
  )
  let (_, _, _, foreign) = journal_test_run("other-original", "retention-run")
  assert_true(
    file_effect_retention_set([a, foreign], 2)
    is Err(
      Admission(
        ResultEvidence(ResultEvidenceArtifact(ArtifactRetentionMismatch)),
      ),
    ),
  )
}
