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
) -> ClientEffectPublicationPorts[
  String,
  String,
  Bool,
  async () -> ClientEffectPublication[Bool],
] {
  {
    confirm_capture: next => {
      () => {
        calls.push("read holding")
        next(Some("capture"))()
      }
    },
    confirm_record: (capture, next) => {
      () => {
        assert_eq(capture, "capture")
        calls.push("read record")
        next(true)()
      }
    },
    open_private: capture => {
      assert_eq(capture, "capture")
      calls.push("open private holding")
      next => {
        () => {
          calls.push("commit private holding")
          next(Ok("preparation"))()
        }
      }
    },
    publish: (prepared, next) => {
      () => {
        assert_eq(prepared, "preparation")
        let outcome = Ok(publish()) catch { error => Err(error) }
        next(outcome)()
      }
    },
    remember_failure: error => {
      assert_true(error is LostPublicCommit)
      calls.push("remember commit failure")
    },
    succeeded: published => published,
    mark_published: _ => calls.push("mark capture published"),
    idempotent: _ => true,
    release_payloads: (_, finish) => {
      () => {
        release()
        finish()()
      }
    },
    finish: result => () => result,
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
    )()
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
    )(),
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
    )(),
  ) catch {
    error => Err(error)
  }
  assert_true(published is Err(ReleaseFailed))
  assert_eq(calls.last(), Some("mark capture published"))
}

///|
test "synchronous Effect publication refuses missing custody before private commit" {
  for (capture, recorded) in [(None, true), (Some("capture"), false)] {
    let calls : Array[String] = []
    let ports : ClientEffectPublicationPorts[
      String,
      Unit,
      Unit,
      ClientEffectPublication[Unit],
    ] = {
      confirm_capture: next => {
        calls.push("read holding")
        next(capture)
      },
      confirm_record: (original, next) => {
        assert_eq(original, "capture")
        calls.push("read record")
        next(recorded)
      },
      open_private: _ => {
        fail("Cannot open private holding without both originals")
      },
      publish: (_, _) => fail("Cannot publish without private holding"),
      remember_failure: _ => fail("A custody refusal is not a failed commit"),
      succeeded: _ => false,
      mark_published: _ => fail("Cannot mark refused publication"),
      idempotent: _ => false,
      release_payloads: (_, _) => fail("Cannot release refused publication"),
      finish: result => result,
    }
    let rejected = Ok(client_publish_completed_effect(ports)) catch {
      error => Err(error)
    }
    match capture {
      None => {
        assert_true(rejected is Err(ClientEffectCaptureUnavailable))
        assert_eq(calls, ["read holding"])
      }
      Some(_) => {
        assert_true(rejected is Err(ClientEffectCaptureRecordUnavailable))
        assert_eq(calls, ["read holding", "read record"])
      }
    }
  }
}
