///|
test "the installed Decision selects its probability contract and question bounds" {
  let provider = portable_model_http_by_mode("typesafe-decision").unwrap()
  let definition = provider.decision().unwrap()
  assert_true(provider.generation() is None)
  assert_eq(
    @environment.decision_probability_profile_cid(definition.probability),
    "sha256:55dae6c0400f1d8da79714cd232f94c2fa05334078f86278244e1c6935ff3e7f",
  )
  let questions = definition.request.questions
  assert_eq(questions.question_type("boolean"), "noul")
  assert_eq(
    registered_sdk_decision_questions.question_type("boolean"),
    "boolean",
  )
  for codec in [questions, registered_sdk_decision_questions] {
    assert_true(codec.supports_criteria("choice", 255))
    assert_false(codec.supports_criteria("choice", 256))
    assert_true(codec.supports_criteria("score", 10))
    assert_false(codec.supports_criteria("score", 11))
    assert_eq(codec.question_type("choice"), "choice")
    assert_eq(codec.question_type("score"), "score")
  }
}

///|
test "a second Decision definition lends its own envelope, bounds and registered profile" {
  let probability = @environment.initial_jev_decision_profile()
  let provider : PortableModelHttp = Decision({
    route: {
      api_mode: "fixture-judgment",
      project_provider_kind: "fixture",
      builder_id: "actql/native-portable-http",
      codec_id: "fixture/judgment-envelope",
      headers: bearer_http_headers,
    },
    probability,
    request: {
      model_key: "agent",
      state_key: "input",
      questions_key: "prompts",
      questions: { boolean_type: "flag", max_choices: 3, max_levels: 16, },
    },
  })
  assert_true(provider.generation() is None)
  assert_eq(provider.completion_basis(), "native_decision")
  let selected = provider.decision().unwrap()
  assert_true(physical_equal(selected.probability, probability))
  let request = selected.request
  assert_true(request.questions.supports_criteria("choice", 3))
  assert_false(request.questions.supports_criteria("choice", 4))
  assert_true(request.questions.supports_criteria("score", 16))
  assert_false(request.questions.supports_criteria("score", 17))
  let expected =
    #|{"agent":"judge","input":{},"prompts":{"q0000000000":{"type":"flag"}}}
  let writer = @encode.writer(expected.length(), 32, 8)
  assert_eq(request.begin_request(writer, "judge", 13), 13)
  @encode.begin_object(writer)
  @encode.end_object(writer)
  request.begin_questions(writer)
  @encode.begin_object(writer)
  @encode.key(writer, "q0000000000")
  @encode.begin_object(writer)
  @encode.key(writer, "type")
  @encode.string_value(writer, request.questions.question_type("boolean"))
  @encode.end_object(writer)
  @encode.end_object(writer)
  @encode.end_object(writer)
  assert_eq(@encode.finish(writer), expected)
  let short = @encode.writer(expected.length(), 32, 8)
  let result = Ok(request.begin_request(short, "judge", 12)) catch {
    issue => Err(issue)
  }
  assert_true(result is Err(@encode.OutputLimit))
  assert_true(portable_model_http_by_mode("fixture-judgment") is None)
}
