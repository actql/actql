///|
test "an asynchronous query advances only its admitted request and charged reply" {
  let job : AsyncQueryJob[String, String, Int32] = AsyncQueryJob::new(3)
  let foreign : AsyncQueryJob[String, String, Int32] = AsyncQueryJob::new(3)
  let prepare = fn(phase : AsyncQueryPhase[String]) -> Result[String, Unit] {
    Ok(
      match phase {
        SubmitQuery => "POST"
        PollQuery => "GET status"
        ReadQueryPage(cursor) => cursor
      },
    )
  }
  let charged = fn() -> Result[Int32, Unit] { Ok(7) }
  assert_true(job.before_submit())
  let submit = job.select(prepare).unwrap().unwrap()
  let other = foreign.select(prepare).unwrap().unwrap()
  assert_true(job.matches_unattempted_submit(submit))
  assert_false(job.matches_unattempted_submit(other))
  assert_true(job.select(prepare) is Err(Admission(PendingRequest)))
  assert_true(job.attempt(other) is Err(WrongRequest))
  assert_true(job.observe(submit, charged) is Err(Admission(NotAttempted)))
  assert_true(job.attempt(submit) is Ok(_))
  assert_true(job.attempt(submit) is Err(AlreadyAttempted))
  let submitted = job.observe(submit, charged).unwrap()
  assert_false(job.advance(submit, JobRunning))
  assert_true(foreign.consume(submitted) is Err(WrongResponse))
  assert_true(job.consume(submitted) is Ok(7))
  assert_true(job.consume(submitted) is Err(AlreadyObserved))
  assert_false(job.advance(other, JobRunning))
  assert_true(job.advance(submit, JobRunning))
  let poll = job.select(prepare).unwrap().unwrap()
  assert_true(poll.details() is (PollQuery, 1, "GET status"))
  assert_true(job.attempt(poll) is Ok(_))
  let polled = job.observe(poll, charged).unwrap()
  assert_true(job.consume(polled) is Ok(7))
  assert_true(job.advance(poll, FirstPageReady("token")))
  let page = job.select(prepare).unwrap().unwrap()
  assert_true(page.details() is (ReadQueryPage("token"), 2, "token"))
  assert_true(job.attempt(page) is Ok(_))
  let received = job.observe(page, charged).unwrap()
  assert_true(job.consume(received) is Ok(7))
  assert_true(job.advance(page, PagePending))
  assert_true(job.select(prepare) is Err(Admission(RequestLimit)))
}

///|
test "a lost original reply prevents another submit or a follow-up" {
  let job : AsyncQueryJob[Int32, Unit, Unit] = AsyncQueryJob::new(3)
  let prepare = fn(_ : AsyncQueryPhase[Int32]) -> Result[Unit, Unit] { Ok(()) }
  let submit = job.select(prepare).unwrap().unwrap()
  assert_true(job.lose_response(submit) is Err(NotAttempted))
  assert_true(job.attempt(submit) is Ok(_))
  assert_true(job.lose_response(submit) is Ok(_))
  assert_true(job.is_unknown())
  assert_false(job.advance(submit, FirstPageReady(1)))
  assert_true(job.select(prepare) is Ok(None))
}

///|
test "only a committed original admits an initial send and polls do not record it again" {
  for committed in [false, true] {
    let job : AsyncQueryJob[Int32, String, Unit] = AsyncQueryJob::new(2)
    let requests = []
    let prepare = fn(phase : AsyncQueryPhase[Int32]) -> Result[String, Unit] {
      Ok(if phase is SubmitQuery { "exact initial body" } else { "status" })
    }
    let record = fn(material : String) -> Result[Unit, Unit] {
      requests.push(material)
      if committed {
        Ok(())
      } else {
        Err(())
      }
    }
    let submit = job.select(prepare).unwrap().unwrap()
    let admission = job.attempt_with_original(submit, record)
    if committed {
      assert_true(admission is Ok(_))
      assert_true(
        job.attempt_with_original(submit, record)
        is Err(Admission(AlreadyAttempted)),
      )
      let reply = job
        .observe(submit, fn() -> Result[Unit, Unit] { Ok(()) })
        .unwrap()
      job.consume(reply).unwrap()
      assert_true(job.advance(submit, JobRunning))
      let poll = job.select(prepare).unwrap().unwrap()
      assert_true(job.attempt_with_original(poll, record) is Ok(_))
    } else {
      assert_true(admission is Err(Operation(_)))
      assert_true(job.is_idle())
      assert_false(job.before_submit())
      assert_true(job.select(prepare) is Ok(None))
    }
    assert_eq(requests, ["exact initial body"])
  }
}

///|
test "an inline first result can continue with numbered partitions" {
  let job : AsyncQueryJob[Int32, AsyncQueryPhase[Int32], Unit] = AsyncQueryJob::new(
    2,
  )
  let prepare = fn(
    phase : AsyncQueryPhase[Int32],
  ) -> Result[AsyncQueryPhase[Int32], Unit] {
    Ok(phase)
  }
  let charge = fn() -> Result[Unit, Unit] { Ok(()) }
  let submit = job.select(prepare).unwrap().unwrap()
  assert_true(job.attempt(submit) is Ok(_))
  let initial = job.observe(submit, charge).unwrap()
  assert_true(job.consume(initial) is Ok(_))
  assert_true(job.advance(submit, PageAccepted(Some(1))))
  let partition = job.select(prepare).unwrap().unwrap()
  assert_true(partition.details() is (ReadQueryPage(1), 1, ReadQueryPage(1)))
  assert_true(job.attempt(partition) is Ok(_))
  let reply = job.observe(partition, charge).unwrap()
  assert_true(job.consume(reply) is Ok(_))
  assert_false(job.advance(partition, JobRunning))
  assert_true(job.advance(partition, PageAccepted(None)))
  assert_true(job.is_idle())
}

///|
async test "the same async driver waits after BigQuery follow-ups or Snowflake pending responses" {
  let policies : Array[AsyncQueryWait] = [AfterFollowUp, WhilePending]
  for policy in policies {
    let calls : Array[String] = []
    let next = Ref(0)
    let result : Result[Unit, Unit] = drive_async_query_job(
      () => {
        let index = next.val
        next.val += 1
        Ok(if index < 3 { Some(index) } else { None })
      },
      fn(_) {
        calls.push("submit")
        Ok(ProviderPending)
      },
      fn(index) {
        calls.push(if index == 1 { "poll" } else { "page" })
        Ok(ProviderReceived)
      },
      policy,
      15,
      fn(ms) {
        calls.push(ms.to_string())
        Ok(())
      },
    )
    assert_true(result is Ok(_))
    assert_eq(
      calls,
      match policy {
        AfterFollowUp => ["submit", "poll", "15", "page", "15"]
        WhilePending => ["submit", "15", "poll", "page"]
      },
    )
  }
}
