///|
fn run_command_fixture(json : Bool) -> @argparse.Matches raise {
  let argv = [
    "--mode", "local", "run", "--program-file", "literal.sql", "--format", "sql",
    "--submission-ref-file", "original-submission.json", "--operation-attempt-id",
    "original-attempt", "--request-id", "original-nonce",
  ]
  if json {
    argv.push("--json")
  }
  command().parse(argv=argv[:], env=Map([]))
}

///|
test "Native Local run retains the original reference nonce and explicit attempt" {
  let parsed = run_command_fixture(true)
  guard parsed.subcommand is Some(("run", child)) else {
    fail("missing run command")
  }
  assert_eq(required(child, "submission-ref-file"), "original-submission.json")
  assert_eq(required(child, "operation-attempt-id"), "original-attempt")
  assert_eq(optional(child, "request-id"), Some("original-nonce"))
  assert_eq(required(child, "format"), "sql")
  assert_eq(local_run_original_operation(), "aql")
  assert_true(local_product_operation("run"))
}

///|
test "Native Local run refuses omitted original operation identities" {
  for
    argv in [
      [
        "run", "--program-file", "literal.sql", "--format", "sql", "--operation-attempt-id",
        "original-attempt",
      ],
      [
        "run", "--program-file", "literal.sql", "--format", "sql", "--submission-ref-file",
        "original-submission.json",
      ],
    ] {
    assert_true(
      try {
        command().parse(argv=argv[:], env=Map([])) |> ignore
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
async test "Remote run requires an endpoint before reading connection files or input" {
  let parsed = command().parse(
    argv=[
      "--mode", "remote", "--connection-file", "absent-connection.json", "--token-file",
      "absent-token", "run", "--program-file", "absent.sql", "--format", "sql", "--submission-ref-file",
      "absent.json", "--operation-attempt-id", "original",
    ],
    env=Map([]),
  )
  let issue = try {
    ignore(execute(parsed))
    "unexpected success"
  } catch {
    ClientStop(message) => message
  }
  assert_eq(issue, "missing or repeated option --endpoint")
}

///|
test "Native Local run uses the existing exact AQL submitted intent bytes" {
  let parsed = run_command_fixture(true)
  let (_, child) = parsed.subcommand.unwrap()
  let root = @env.current_dir().unwrap() + "/scripts/fixtures/native-local-cli"
  let input = local_intent_wire(root, local_run_original_operation(), child)
  let original = @run_host.prepare_client_submitted_intent(
    input, 65536, 8192, 64,
  ).unwrap()
  let wire = @run_host.client_submitted_intent_wire(original)
  // Independent canonical input: no new command field, nonce or attempt enters
  // the original submitted-content body. Reference validation remains with the
  // existing submission Owner, not this bounded input reader.
  assert_eq(
    wire,
    (
      #|{"input":{"format":"sql","text":"SELECT 1 AS id\n"},"kind":"aql","parameters":null}
    ),
  )
}

///|
test "Native Local run output preserves Unknown and the original JSON bytes" {
  let json = run_command_fixture(true).subcommand.unwrap().1
  let human = run_command_fixture(false).subcommand.unwrap().1
  let unknown = "SubmissionUnknown original-reference original-attempt"
  assert_eq(local_run_reply(json, unknown), unknown)
  assert_eq(
    local_run_reply(human, unknown),
    "Local run response (original Submission preserved):\n" + unknown,
  )
}

///|
test "confirmed Model stop refreshes Run state while retaining the file delivery report" {
  let before =
    #|{"version":"actql-run-state/0.1","run_id":"original","status":"succeeded","revision":0,"updated_at":"2026-10-17T00:00:00.000Z","next_action":{"kind":"none"},"result_available":false,"result_availability":{}}
  let confirmed =
    #|{"version":"actql-run-state/0.1","run_id":"original","status":"succeeded","revision":1,"updated_at":"2026-10-17T00:00:00.000Z","next_action":{"kind":"none"},"result_available":false,"result_availability":{},"control":{"physical_stop":"confirmed","revision":5,"cancellation_requested":false}}
  let stopped = Some(LocalStoppedRunReply::{
    delivery_run_id: Some("original"),
    wire: confirmed,
  })
  assert_eq(
    local_run_reply_after_cleanup(Some(RunJson), before, stopped),
    confirmed,
  )
  let human = local_run_reply_after_cleanup(Some(RunHuman), before, stopped)
  assert_true(human.contains("State revision: 1\n"))
  assert_true(human.contains("Control revision: 5\n"))
  let original_human = local_run_reply_after_cleanup(
    Some(RunHuman),
    before,
    None,
  )
  assert_true(original_human.contains("State revision: 0\n"))
  assert_eq(
    local_run_reply_after_cleanup(
      Some(RunRenderedHuman),
      "original Preview",
      None,
    ),
    "original Preview",
  )
  let deliveries =
    #|[{"name":"answer","path":"answer.jsonl"}]
  let reports = match @json.parse(deliveries) {
    Array(items) => items
    _ => fail("missing delivered files")
  }
  for pending in [false, true] {
    let report : LocalResultDeliveryReply = {
      run_id: "original",
      state: @json.parse(before),
      reports: reports.copy(),
      pending,
    }
    let unconfirmed = report.render()
    let format = Some(
      RunDeliveryJson(
        report.copy_to_command_control(),
        " originalRunId=original",
      ),
    )
    report.reports[0] = Json::null()
    let value = @json.parse(local_run_reply_after_cleanup(format, "", stopped))
    let control = if pending { "pending" } else { "delivered" }
    let expected = Json::object(
      Map::from_array([
        ("version", Json::string("actql-cli-run-response/0.1")),
        ("run", @json.parse(confirmed)),
        ("delivery_status", Json::string(control)),
        ("deliveries", @json.parse(deliveries)),
      ]),
    )
    assert_eq(value, expected)
    assert_eq(
      @json.parse(local_run_reply_after_cleanup(format, "", None)),
      @json.parse(unconfirmed),
    )
    for delivery_run_id in [None, Some("another-run")] {
      let unbound = Some(LocalStoppedRunReply::{
        delivery_run_id,
        wire: confirmed,
      })
      assert_true(
        try {
          report.render(stopped=unbound) |> ignore
          false
        } catch {
          ClientStop(issue) => issue == "LocalOriginalRunStateUnavailable"
        },
      )
    }
  }
}

///|
test "retained human Run after file delivery keeps its rendered state through cleanup" {
  let original =
    #|{"version":"actql-run-state/0.1","run_id":"retained-run","status":"succeeded","revision":2,"updated_at":"2026-12-22T00:00:00.000Z","next_action":{"kind":"read_result","results":["before_change","after_change"]},"result_available":true,"result_availability":{}}
  let rendered = local_run_state_display(original).unwrap()
  assert_true(
    rendered.has_prefix("Run: \"retained-run\"\nState: \"succeeded\"\n"),
  )
  assert_eq(
    local_run_reply_after_cleanup(Some(RunRenderedHuman), rendered, None),
    rendered,
  )
}
