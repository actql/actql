///|
test "compiler manifests require exact pinned bodies" {
  let grammar = @environment.compiler_grammar_manifest_wire()
  let barrier = @environment.compiler_barrier_contract_manifest_wire()
  let admitted = @run_publication_host.admit_client_compilation_manifests(
    grammar, barrier, 10000, 1000, 20,
  )
  guard admitted is Ok(manifests) else { fail("pinned manifests rejected") }
  assert_eq(
    @run_publication_host.client_compilation_grammar_manifest_cid(manifests),
    @environment.compiler_grammar_manifest_cid(),
  )
  assert_eq(
    @run_publication_host.client_compilation_barrier_manifest_cid(manifests),
    @environment.compiler_barrier_contract_manifest_cid(),
  )
  assert_true(
    @run_publication_host.admit_client_compilation_manifests(
      @environment.program_source_grammar_cid(),
      barrier,
      10000,
      1000,
      20,
    )
    is Err(
      @run_publication_host.ClientCompilationManifestIssue::InvalidGrammarManifest,
    ),
  )
  assert_true(
    @run_publication_host.admit_client_compilation_manifests(
      grammar.replace(old="\"values\"", new="\"ValueS\""),
      barrier,
      10000,
      1000,
      20,
    )
    is Err(
      @run_publication_host.ClientCompilationManifestIssue::GrammarManifestMismatch,
    ),
  )
  assert_true(
    @run_publication_host.admit_client_compilation_manifests(
      grammar,
      barrier.replace(old="content_barrier", new="other_barrier"),
      10000,
      1000,
      20,
    )
    is Err(
      @run_publication_host.ClientCompilationManifestIssue::BarrierManifestMismatch,
    ),
  )
  // Structural grammar and lowering rules are current manifest obligations.
  // An otherwise intact old or substituted body cannot issue a current Plan.
  for
    field in ["structural_text_grammar_sha256", "structural_text_rules_sha256"] {
    assert_true(
      @run_publication_host.admit_client_compilation_manifests(
        grammar.replace(old=field, new="unrecognized_structural_pin"),
        barrier,
        10000,
        1000,
        20,
      )
      is Err(
        @run_publication_host.ClientCompilationManifestIssue::GrammarManifestMismatch,
      ),
    )
  }
}
