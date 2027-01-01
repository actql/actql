///|
test "original request execution returns a body refusal and a read resume failure separately" {
  let calls : Array[String] = []
  let outcome = with_original_request_execution(
    suspend=() => {
      calls.push("suspend")
      Ok(())
    },
    resume_read=() => {
      calls.push("resume")
      Err("read lost")
    },
    () => {
      calls.push("enter")
      Ok(())
    },
    () => {
      calls.push("prepare")
      let body : Result[Unit, String] = Err("body refused")
      body
    },
    () => {
      calls.push("leave")
      let result : Result[Unit, String] = Ok(())
      result
    },
  )
  assert_true(
    outcome is Ok((Err("body refused"), Err(ResumePreparation("read lost")))),
  )
  assert_eq(calls, ["suspend", "enter", "prepare", "leave", "resume"])
}

///|
test "original request execution keeps failed entry or leave with the original owner" {
  for stage in ["enter", "leave"] {
    let calls : Array[String] = []
    let outcome = with_original_request_execution(
      suspend=() => {
        calls.push("suspend")
        let result : Result[Unit, String] = Ok(())
        result
      },
      resume_read=() => {
        calls.push("resume")
        Ok(())
      },
      () => {
        calls.push("enter")
        if stage == "enter" {
          Err("entry unconfirmed")
        } else {
          Ok(())
        }
      },
      () => {
        calls.push("prepare")
        let body : Result[Int32, String] = Ok(42)
        body
      },
      () => {
        calls.push("leave")
        Err("return unconfirmed")
      },
    )
    if stage == "enter" {
      assert_true(outcome is Err(EnterPreparation("entry unconfirmed")))
      assert_eq(calls, ["suspend", "enter"])
    } else {
      assert_true(
        outcome is Ok((Ok(42), Err(LeavePreparation("return unconfirmed")))),
      )
      assert_eq(calls, ["suspend", "enter", "prepare", "leave"])
    }
  }
}
