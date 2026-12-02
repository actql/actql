///|
test "inherited text-time pins resolve a closed graph with explicit leaves" {
  let root = @check_environment.inherited_text_time_contract(
    "sha256:71d09bd1bfdf5da93ba04629cb21a50e6c6e075bb9c1a7e100c8bdea8e867ae6",
  ).unwrap()
  assert_eq(root, Base)
  let pending = [root]
  let seen : Array[@check_environment.InheritedTextTimeContract] = []
  let mut edges = 0
  while pending.pop() is Some(body) {
    if seen.contains(body) {
      continue
    }
    seen.push(body)
    assert_eq(
      @check_environment.inherited_text_time_contract(
        @check_environment.inherited_text_time_cid(body),
      ),
      Some(body),
    )
    let count = @check_environment.inherited_text_time_dependency_count(body)
    for index in 0..<count {
      let edge = @check_environment.inherited_text_time_dependency_at(
        body, index,
      ).unwrap()
      assert_true(edge.pointer.has_prefix("/"))
      pending.push(edge.target)
      edges += 1
    }
    for invalid in [-2147483648, -1, count, 2147483647] {
      assert_true(
        @check_environment.inherited_text_time_dependency_at(body, invalid)
        is None,
      )
    }
  }
  assert_eq(seen.length(), 11)
  assert_eq(edges, 12)
  assert_eq(
    @check_environment.inherited_text_time_dependency_count(UnicodeData),
    0,
  )
  assert_eq(
    @check_environment.inherited_text_time_dependency_count(RegexAst),
    0,
  )
}

///|
test "repeated Unicode dependencies retain their distinct source roles" {
  let nfkc = @check_environment.inherited_text_time_dependency_at(Base, 6).unwrap()
  let fold = @check_environment.inherited_text_time_dependency_at(Base, 7).unwrap()
  assert_eq(nfkc.pointer, "/bound_derivation/nfkc/unicode_data_cid")
  assert_eq(fold.pointer, "/bound_derivation/case_fold/unicode_data_cid")
  assert_eq(nfkc.target, fold.target)
  assert_eq(nfkc.target, UnicodeData)
  let descriptor = @check_environment.inherited_text_time_dependency_at(Base, 5).unwrap()
  assert_eq(descriptor.target, UnicodeSemantics)
  assert_true(
    @check_environment.inherited_text_time_cid(descriptor.target) !=
    @check_environment.inherited_text_time_cid(nfkc.target),
  )
  assert_eq(
    @check_environment.inherited_text_time_dependency_at(UnicodeSemantics, 0).unwrap().target,
    UnicodeData,
  )
}

///|
test "unknown contract pins are not interpreted as dependency-free leaves" {
  for
    cid in [
      "", "sha256:4a84a6d133b6282a5d50ba743ef8cab3fc87d4ccc91612663c5fc0d02f705dd5",
      "sha256:2D41f38bd3bf8217d9bc394b1ca2ed9dfe6695b0088cd6a489328dabdee61dcc",
      "sha256:800ab1eed12a3bcf98779493833081bc636c6ea108adbe1b57a57c01512b2f67",
    ] {
    assert_true(@check_environment.inherited_text_time_contract(cid) is None)
  }
}
