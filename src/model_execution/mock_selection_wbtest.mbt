///|
fn mock_answer_task() -> @environment.PublicModelTaskDeclaration {
  @environment.read_public_model_task_document(
    (
      #|{"task":"model-task:original.v1","input":{"text":"string"},"output":{"enabled":"boolean"},"instructions":"original"}
    ),
    "json",
    {
      bodies: {
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 16,
        max_members: 100,
      },
      contracts: { max_nodes: 100, max_depth: 16, max_text_bytes: 1000, },
      max_work: 100000,
    },
  ).unwrap()
}

///|
fn mock_answer_limits() -> @mock_model.ModelMockAnswerLimits {
  {
    document: {
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 16,
      max_members: 100,
    },
    values: { max_nodes: 100, max_depth: 16, max_text_bytes: 1000, },
    max_entries: 10,
    max_work: 100000,
  }
}

///|
fn mock_answer_wire(body : String) -> String {
  "{\"task\":\"model-task:original.v1\",\"answers\":" + body + "}"
}

///|
fn mock_installation_test_original() -> ModelMockInstallation {
  let task = mock_answer_task()
  let limits : @environment.ModelTaskLimits = {
    bodies: mock_answer_limits().document,
    contracts: { max_nodes: 100, max_depth: 16, max_text_bytes: 1000, },
    max_work: 1000000,
  }
  let profile = @environment.install_model_mock_profile(limits).unwrap()
  let normalized = @environment.normalize_public_mock_model_task(
    task, profile, limits,
  ).unwrap()
  let answers = @mock_model.read_model_mock_answer_document(
    task,
    mock_answer_wire("{\"default\":{\"enabled\":true}}"),
    "json",
    mock_answer_limits(),
  ).unwrap()
  install_original_model_mock(profile, task, normalized, answers, () => {
    "2026-10-19T00:00:00.000Z"
  }).unwrap()
}

///|
test "mock installation refuses copied and foreign originals and retires its clock alias" {
  let original = mock_installation_test_original()
  let copied = { ..original, }
  assert_true(original_model_mock_provider(copied) is Err(ForeignOriginal))
  assert_true(retire_original_model_mock(copied) is Err(ForeignOriginal))
  let other = mock_installation_test_original()
  assert_true(
    install_original_model_mock(
      original.profile.unwrap(),
      original.declaration.unwrap(),
      original.normalized.unwrap(),
      other.answers.unwrap(),
      () => "unused",
    )
    is Err(Answers(ForeignOriginal)),
  )
  assert_eq(retire_original_model_mock(original), Ok(true))
  assert_true(original.now is None)
  assert_true(original_model_mock_provider(original) is Err(Retired))
  assert_eq(retire_original_model_mock(other), Ok(true))
}

///|
test "mock retired child DATA cannot prevent the original installation cleanup" {
  let original = mock_installation_test_original()
  @mock_model.retire_model_mock_answers(
    original.answers.unwrap(),
    original.declaration.unwrap(),
  ).unwrap()
  assert_true(original_model_mock_provider(original) is Err(Answers(Retired)))
  assert_eq(retire_original_model_mock(original), Ok(true))
  assert_true(original.now is None)
}
