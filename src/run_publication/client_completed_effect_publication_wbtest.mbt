///|
priv suberror EffectPublicationTestFailure {
  LostPublicCommit
  ReleaseFailed
}

///|
fn completed_effect_test_ports(
  calls : Array[String],
  publish : async () -> ClientEffectPublication[Bool],
  release : async () -> Unit,
) -> ClientEffectPublicationPorts[Bool] {
  {
    confirm_capture: () => {
      calls.push("read holding")
      true
    },
    confirm_record: () => {
      calls.push("read record")
      true
    },
    open_private: () => {
      calls.push("open private holding")
      () => calls.push("commit private holding")
    },
    publish,
    remember_failure: error => {
      assert_true(error is LostPublicCommit)
      calls.push("remember commit failure")
    },
    succeeded: published => published,
    mark_published: () => calls.push("mark capture published"),
    idempotent: _ => true,
    release_payloads: release,
  }
}

///|
async test "only the publishable Effect Set commits a public Result" {
  let calls : Array[String] = []
  for
    disposition in [
      EffectRunPublicationDisposition::Publishable,
      EffectRunPublicationDisposition::NeedsReconciliation,
      EffectRunPublicationDisposition::Failed,
    ] {
    calls.clear()
    let outcome = client_publish_completed_effect(
      completed_effect_test_ports(
        calls,
        () => {
          calls.push("read Set outcome")
          client_publish_effect_outcome(disposition, () => {
            calls.push("commit public Result")
            true
          })
        },
        () => calls.push("release duplicate payloads"),
      ),
    )
    let expected = [
      "read holding", "read record", "open private holding", "commit private holding",
      "read Set outcome",
    ]
    match disposition {
      EffectRunPublicationDisposition::Publishable => {
        assert_true(outcome is Published(true))
        expected.push("commit public Result")
        expected.push("mark capture published")
        expected.push("release duplicate payloads")
      }
      EffectRunPublicationDisposition::NeedsReconciliation =>
        assert_true(outcome is NeedsReconciliation)
      EffectRunPublicationDisposition::Failed => assert_true(outcome is Failed)
    }
    assert_eq(calls, expected)
  }
}

///|
async test "Effect publication remembers the commit failure before idempotent release" {
  let calls : Array[String] = []
  let failed = Ok(
    client_publish_completed_effect(
      completed_effect_test_ports(calls, () => raise LostPublicCommit, () => {
        fail("Cannot release after a failed commit")
      }),
    ),
  ) catch {
    error => Err(error)
  }
  assert_true(failed is Err(LostPublicCommit))
  assert_eq(calls.last(), Some("remember commit failure"))

  calls.clear()
  let published = Ok(
    client_publish_completed_effect(
      completed_effect_test_ports(calls, () => Published(true), () => {
        raise ReleaseFailed
      }),
    ),
  ) catch {
    error => Err(error)
  }
  assert_true(published is Err(ReleaseFailed))
  assert_eq(calls.last(), Some("mark capture published"))
}
