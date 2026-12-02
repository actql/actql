///|
fn pattern_limits() -> @pipeline_check_context.PatternLimits {
  {
    max_work: 1000000,
    max_text_bytes: 1000000,
    max_ast_bytes: 1000000,
    max_ast_nodes: 100000,
    max_regex_depth: 100,
  }
}

///|
test "pattern closure preserves one owner and original mixed occurrence order" {
  let expression = "[regex_match(NULL, '(a)'), parse_timestamp(NULL, 'yyyy-MM-dd') IS NULL, regex_replace(NULL, '(b)', '$1') IS NULL]"
  let context = regex_fixture(expression)
  let checked = @pipeline_check_context.check_patterns(
    context,
    pattern_limits(),
  ).unwrap()
  assert_true(
    physical_equal(@pipeline_check_context.pattern_context(checked), context),
  )
  assert_eq(@pipeline_check_context.pattern_count(checked), 9)
  assert_eq(@pipeline_check_context.expression_validation_count(context), 27)
  let mut next = 0
  for i in 0..<@pipeline_check_context.expression_validation_count(context) {
    let source = @pipeline_check_context.expression_validation_at(context, i).unwrap()
    if @pipeline_check_context.validation_site_requirement(source).obligation.kind
      is PatternValidation(op) {
      let result = @pipeline_check_context.pattern_at(checked, next).unwrap()
      let site = @pipeline_check_context.pattern_site(result)
      assert_true(
        physical_equal(
          @pipeline_check_context.validation_site_context(site),
          context,
        ),
      )
      assert_eq(
        @pipeline_check_context.validation_site_location(site),
        @pipeline_check_context.validation_site_location(source),
      )
      assert_true(
        physical_equal(
          @pipeline_check_context.validation_site_requirement(site).expression,
          @pipeline_check_context.validation_site_requirement(source).expression,
        ),
      )
      match result {
        Timestamp(v) => {
          assert_eq(op, "parse_timestamp")
          assert_eq(
            @timestamp.value_width(
              @pipeline_check_context.timestamp_pattern_ast(v),
            ),
            10,
          )
        }
        Regex(v) => {
          assert_true(op == "regex_match" || op == "regex_replace")
          assert_eq(
            @regex.capture_count(@pipeline_check_context.regex_pattern_ast(v)),
            1,
          )
        }
        Like(_) => fail("unexpected LIKE resolution")
      }
      next += 1
    }
  }
  assert_eq(next, @pipeline_check_context.pattern_count(checked))
  assert_true(@pipeline_check_context.pattern_at(checked, -1) is None)
  assert_true(
    @pipeline_check_context.pattern_at(
      checked,
      @pipeline_check_context.pattern_count(checked),
    )
    is None,
  )
  let other = @pipeline_check_context.check_patterns(
    regex_fixture(expression),
    pattern_limits(),
  ).unwrap()
  assert_false(
    physical_equal(@pipeline_check_context.pattern_context(other), context),
  )
}

///|
test "combined pattern budgets subtract shared context once and accumulate both AST families" {
  let context = regex_fixture(
    "[regex_match(NULL, 'é'), parse_timestamp(NULL, 'yyyy-MM-dd') IS NULL]",
  )
  let checked = @pipeline_check_context.check_patterns(
    context,
    pattern_limits(),
  ).unwrap()
  let used = @pipeline_check_context.pattern_usage(checked)
  let base = @pipeline_check_context.expression_validation_usage(context)
  let t = @pipeline_check_context.timestamp_pattern_usage(
    @pipeline_check_context.check_timestamp_patterns(
      context,
      timestamp_limits(),
    ).unwrap(),
  )
  let r = @pipeline_check_context.regex_pattern_usage(
    @pipeline_check_context.check_regex_patterns(context, regex_limits()).unwrap(),
  )
  assert_eq(
    used.work,
    t.work +
    (r.work - base.work) +
    3 * @pipeline_check_context.expression_validation_count(context),
  )
  assert_eq(used.text_bytes, t.text_bytes + (r.text_bytes - base.text_bytes))
  assert_eq(used.ast_bytes, t.ast_bytes + r.ast_bytes)
  assert_eq(used.ast_nodes, t.ast_nodes + r.ast_nodes)
  let exact : @pipeline_check_context.PatternLimits = {
    max_work: used.work,
    max_text_bytes: used.text_bytes,
    max_ast_bytes: used.ast_bytes,
    max_ast_nodes: used.ast_nodes,
    max_regex_depth: 100,
  }
  assert_true(@pipeline_check_context.check_patterns(context, exact) is Ok(_))
  for
    short in [
      { ..exact, max_work: used.work - 1, },
      { ..exact, max_text_bytes: used.text_bytes - 1, },
      { ..exact, max_ast_bytes: used.ast_bytes - 1, },
      { ..exact, max_ast_nodes: used.ast_nodes - 1, },
    ] {
    assert_true(
      @pipeline_check_context.check_patterns(context, short)
      is Err(BudgetExceeded),
    )
  }
  assert_true(
    @pipeline_check_context.check_patterns(context, {
      ..exact,
      max_ast_nodes: -1,
    })
    is Err(InvalidLimits),
  )
}

///|
test "pattern closure is atomic and does not discharge unrelated obligation kinds" {
  let context = regex_fixture(
    "[parse_timestamp(NULL, 'yyyy-MM-dd') IS NULL, regex_replace(NULL, 'a', '$1') IS NULL]",
  )
  assert_true(
    @pipeline_check_context.check_patterns(context, pattern_limits())
    is Err(Regex(UnknownCapture(5))),
  )
  let context = regex_fixture(
    "[regex_match(NULL, 'a'), parse_timestamp(NULL, 'bad') IS NULL]",
  )
  assert_true(
    @pipeline_check_context.check_patterns(context, pattern_limits())
    is Err(Timestamp(Pattern(5, @timestamp.InvalidComponent(0)))),
  )
  let context = regex_fixture("nfkc(NULL)", profile=capacity_profile(false))
  let checked = @pipeline_check_context.check_patterns(
    context,
    pattern_limits(),
  ).unwrap()
  assert_eq(@pipeline_check_context.pattern_count(checked), 0)
  assert_eq(
    @pipeline_check_context.expression_validation_count(
      @pipeline_check_context.pattern_context(checked),
    ),
    6,
  )
  let context = regex_fixture(
    "regex_match(NULL, 'a')",
    profile=capacity_profile(false),
  )
  assert_true(
    @pipeline_check_context.check_patterns(context, pattern_limits())
    is Err(Regex(MissingPolicy(2))),
  )
}
