///|
// Closed Work-control overlap, distinct from Source acquisition and Common
// task/output geometry. H/R/S mean representation headers/reference slots/
// scalar words. Borrowed original trees, strings and contracts are not copied.
//
// * Work H1/R18/S2; no Resident wrapper. Its six additional optional
//   timing/publication/identity/basis/error references and grow latch add
//   R6/S1 (56 bytes), even when unpopulated on the existing Query path.
// * Existing Source-cut LedgerUsage H1/S13 retained beyond later mutable
//   replacements and Source logical close. ledger_usage itself only borrows;
//   this item funds the extended custody through Work physical retirement.
// Access/base/source originals are Read-owned. The routing-refusal frontier
// separately owns the terminal access-primary Some, so it is not counted twice.
// * Failure carrier, three field options and ResultErr H5/R8/S4.
// * Three closed source/plan match tuples H3/R7.
// * Funded Query selector H1/R5/S1 and retained Query plan H1/R1/S1.
// * Pre-Source read-cleanup continuation/closure/Some H3/R5/S1.
// * The selected result bridge's row/count pair H1/R1/S1.
//   These replace the former declaration/requirement/acquisition tuple;
//   the net fixed Query delta is H8/R16/S4 = 288 bytes.
// * Work closure expressions H7/R11: unstarted2, rejected Source cleanup1,
//   Source cleanup1, current2, live2, Common failure cleanup2, Work cleanup1.
// * Row-access call closures H4/R4: current0, lookup1, claim1, start-current2.
//   Include the zero-capture function value conservatively, without relying
//   on compiler lifting; all mutually exclusive call branches are counted.
// * Common requirements/live option arguments H2/R2/S2.
// * Successful Work Result and caller-retained option H2/R2/S2.
// * Work current-error mapping function H1/R0 and issue wrapper H1/R1/S1.
// * Two original prepared-binding cache hits and final map_err Unit product
//   H3/S6. Primitive exact-cache guards refuse before any business reseeding.
// * Original requirement stage lookup Some H1/R1/S1.
// * Direct Row capture-source Result and mapped CaptureIdentity H2/R2/S2.
// * Original publication-limit projection H9/R7/S20.
// * One retained Common result-export record + Result H2/R3/S2, then the
//   Work-owned retained Some and return Result H2/R2/S2. Its payload,
//   exporter and variable row/schema workspace retain their Common inventory.
// * Two growing arrays with one bridge and one export reference (H6/R32/S4).
//   Original publication funds additional slots before selecting plural export.
// * Original StoreOperation business pre-switch frontier H790/R374/S1498:
//   direct receiver/Read observers H353/R176/S676 and nested begin/leave
//   H437/R198/S822. This includes all 588 literal Ok(Unit) occurrences,
//   conservative zero-capture function values and actual Library Ok mapping.
//   It includes both separately produced host/original tuple+Ok pairs, not
//   copies of their borrowed payloads. Poll H428/R192/S812 fits this frontier
//   only after actual completed return has cleared the registered route Some
//   fields. Sticky failure prevents reusing it as a fresh normal-current cut.
// * Successful reference-return tail H7/R1/S11; the Unit variant H7/S12
//   has identical cost. Lower-current error overlay H34/R26/S42.
// * Routing refusal H16/R12/S11/U237 includes the actual terminal primary
//   Some and bounded SQLite diagnostic construction, not borrowed text.
// * Simultaneous preflight DATA H6/R3/S20: Source limit clone/addition and
//   original Common simultaneous-limit projection (280 bytes).
// * The caller's publication-refusal closure borrows this SAME Work (R1).
//   Its getter returns the stored Option directly: no new envelope/current.
// * Source failure with no acquired owner returns Ok(true) H1/S2 on cleanup.
// * Owner-backed Failure.close then Work.close/close_export: all three
//   allocating cleanup predicates H296/R95/S500, summed without reuse.
//   Primitive original/token/scope guards precede every accepted predicate.
// * Original business return/reentry frontier H86/R23/S149 (2752 bytes).
//   It preserves this same Work/token; separate Read and outer products remain
//   coordinator-owned. No unrelated reservation or replacement Run is issued.
// * Source's original business Ledger borrow including refusal H88/R26/S152,
//   and its metadata byte-token reserve H26/R20/S60, before that token exists.
// First-start and Account callback products belong to the entered original
// Read. Read-owned entry/token constructors have a distinct pre-admitted
// component. The Source caller inventory below separately owns its first
// mapping and quote evaluator, not the later Source-owned payload.
//
// Keep this complete peak reserved through original child cleanup. No phase,
// closed callback or GC success is treated as reusable capacity.
fn relation_file_work_control_bytes() -> Int64? {
  @execution.preparation_representation_cost({
    // The existing source field now retains its closed Single/Managed tag:
    // H1/R1/W1, without another physical Source owner.
    // The completion Some (H1/R1/S1) overlaps the Work and its Whole evidence slot (R1).
    record_headers: 6L +
    2L +
    1L +
    1L +
    5L +
    3L +
    7L +
    4L +
    2L +
    2L +
    1L +
    1L +
    2L +
    790L +
    7L +
    34L +
    16L +
    88L +
    26L +
    6L +
    1L +
    3L +
    1L +
    9L +
    2L +
    2L +
    296L +
    86L +
    6L,
    // One additional reference on the Work retains its completed Content holding.
    reference_slots: 1L +
    32L +
    19L +
    2L +
    8L +
    7L +
    11L +
    4L +
    2L +
    2L +
    1L +
    3L +
    374L +
    1L +
    26L +
    12L +
    26L +
    20L +
    3L +
    1L +
    7L +
    2L +
    2L +
    95L +
    23L +
    12L +
    1L,
    scalar_words: 4L +
    3L +
    1L +
    13L +
    4L +
    2L +
    2L +
    1L +
    2L +
    1498L +
    11L +
    42L +
    11L +
    152L +
    60L +
    20L +
    2L +
    6L +
    1L +
    20L +
    2L +
    2L +
    500L +
    149L +
    4L,
    owned_utf16_units: 237L,
    owned_wire_bytes: 0L,
  })
}

///|
/// Complete control constructor overlap for the original relation-file Work.
/// The installed coordinator composes this DATA before provisioning; the Work
/// entry reserves it on its actual retained execution Ledger before allocation.
pub fn native_relation_file_work_control_capacity(
  selection : @row_file.NativeRelationFileSelection,
  limits : @row_file.NativeRelationFileLimits,
) -> @execution.ExecutionCapacity? {
  guard @row_file.native_relation_file_caller_preparation_inventory(
      selection, limits,
    )
    is Some(source_inventory) &&
    @execution.preparation_representation_cost(source_inventory) is Some(source) &&
    relation_file_work_control_bytes() is Some(fixed) &&
    @execution.checked_preparation_add_product(fixed, source, 1L)
    is Some(native) &&
    @local.captured_local_tasks_control_capacity() is Some(common) &&
    @execution.checked_preparation_add_product(
      native,
      @execution.execution_capacity_retained_bytes(common),
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      native,
      @execution.execution_capacity_execution_bytes(common),
      1L,
    )
    is Some(executing) else {
    return None
  }
  @execution.execution_capacity(retained, executing)
}

///|
/// Native wrapper/source/task-loop overlap for the existing whole-input Plan.
/// Common module/DAG construction remains held by that same original Plan;
/// this adds no replacement controller, maximum startup or new allowance.
/// Exposing this original quote as DATA does not reserve its extent or issue
/// an entry, prepared-body original, current proof or physical acknowledgement.
pub fn native_relation_whole_file_work_control_capacity(
  selection : @row_file.NativeRelationFileSelection,
  limits : @row_file.NativeRelationFileLimits,
  provider : @row_file.NativeRelationFilePreparedProvider,
  graph : @strategy.CheckedDAG,
) -> @execution.ExecutionCapacity? {
  guard @row_file.native_relation_file_caller_preparation_inventory(
      selection,
      limits,
      prepared_provider=Some(provider),
    )
    is Some(source_units) &&
    @execution.preparation_representation_cost(source_units) is Some(source) &&
    relation_file_work_control_bytes() is Some(native) &&
    @local.source_input_local_tasks_control_capacity(graph) is Some(common) &&
    @execution.preparation_representation_cost({
      // The fixed SourceRead record/managed tuple/options and return quadruple;
      // selected-plan/cleanup closures and its immutable bridge geometry.
      // Original current/ledger/metadata frontiers retain the Row/Native
      // recipes above; graph/provider/module payloads retain the Core Plan.
      record_headers: 1L + 2L + 8L + 2L + 3L + 2L,
      reference_slots: 10L + 3L + 8L + 5L + 7L + 3L,
      scalar_words: 1L + 1L + 8L + 1L + 3L + 2L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(wrappers) &&
    native_relation_whole_file_clock_capacity() is Some(clock) &&
    @execution.checked_preparation_add_product(
      native,
      @execution.execution_capacity_retained_bytes(clock),
      1L,
    )
    is Some(native) &&
    @execution.checked_preparation_add_product(native, source, 1L) is Some(base) &&
    @execution.checked_preparation_add_product(base, wrappers, 1L) is Some(base) &&
    @execution.checked_preparation_add_product(
      base,
      @execution.execution_capacity_retained_bytes(common),
      1L,
    )
    is Some(r) &&
    @execution.checked_preparation_add_product(
      base,
      @execution.execution_capacity_execution_bytes(common),
      1L,
    )
    is Some(e) else {
    return None
  }
  @execution.execution_capacity(r, e)
}

///|
// The fixed Native CLI UTC sampler (local_start/stdout_stub), called twice.
// Each successful C sample writes exactly 24 ASCII bytes into Bytes(25).
// Its pinned non-JS UTF8 decoder allocates Bytes(24) and UInt16[24], retagged
// as the same String. Count its fallback too: at most 25 loop match tuples
// and 24 rest views; the Native intrinsic can only remove those allocations.
// Per sample: two byte buffers H2/B49, UTF16 H1/U24, four views H4/R4/S8,
// loop tuples H25/R25/S25, rest views H24/R24/S48 = H56/R53/S81.
// Two samples plus the callback/started Some/match/final pair/Some use
// H117/R112/S164/U48/B98. No allocator or phase reuse is assumed. The existing
// nonrecursive C call frames stay in the enclosing Native command stack basis.
fn native_relation_whole_file_clock_capacity() -> @execution.ExecutionCapacity? {
  guard @execution.preparation_representation_cost({
      record_headers: 117L,
      reference_slots: 112L,
      scalar_words: 164L,
      owned_utf16_units: 48L,
      owned_wire_bytes: 98L,
    })
    is Some(bytes) else {
    return None
  }
  @execution.execution_capacity(bytes, bytes)
}

///|
/// Complete finite-prefix control peak on the SAME prepared Work. Every
/// Source has its own already-quoted physical capture/provider debt. This
/// recipe adds the Native vectors, per-slot typed handoffs, partial-open
/// cleanup frontier and the existing Common captured-prefix executor.
pub fn native_relation_files_work_control_capacity(
  sources : Array[NativeRelationFileQuerySource],
  graph : @strategy.CheckedDAG,
) -> @execution.ExecutionCapacity? {
  let count = sources.length()
  if count <= 0 || count != @strategy.graph_captured_prefix(graph) {
    return None
  }
  let site_count = sources
    .iter()
    .filter(source => source.physical is SiteRow(_, _, _, _))
    .count()
    .to_int64()
  let catalog_count = sources
    .iter()
    .filter(source => source.physical is CatalogQuery(_))
    .count()
    .to_int64()
  let asynchronous_count = site_count + catalog_count
  let site_vectors = if asynchronous_count == 0L { 0L } else { 1L }
  let catalog_vectors = if catalog_count == 0L { 0L } else { 1L }
  guard relation_file_work_control_bytes() is Some(fixed) &&
    native_relation_whole_file_clock_capacity() is Some(clock) &&
    @local.installed_captured_local_tasks_control_capacity(graph)
    is Some(common) &&
    @execution.preparation_array_representation(
      12L + site_vectors + catalog_vectors,
      12L * count.to_int64() +
      asynchronous_count +
      catalog_vectors * count.to_int64(),
      true,
    )
    is Some(vector_units) &&
    @execution.preparation_representation_cost(vector_units) is Some(vectors) &&
    @execution.preparation_representation_cost({
      // Read/acquisition tuples, option/Result handoffs and per-slot Source
      // wrappers; the fixed partial failure/capture/clock/cleanup closures.
      // The same managed-owner/count route pair adds H1/R1/W1.
      // One additional original prepared-extent check after the once-only
      // Ledger take: backed-original and binding Ok(Unit), holder Ok,
      // extent pair/Ok, map_err closure and conservative mapped Ok.
      // H7/R3/W9 = 208 logical bytes, summed without cleanup/GC reuse.
      // The body Some is borrowed; owner-retired and scope checks are pure.
      record_headers: 33L +
      7L +
      12L * count.to_int64() +
      3L * asynchronous_count +
      8L * catalog_count,
      reference_slots: 65L +
      3L +
      20L * count.to_int64() +
      4L * asynchronous_count +
      18L * catalog_count,
      scalar_words: 49L +
      9L +
      12L * count.to_int64() +
      2L * asynchronous_count +
      8L * catalog_count,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(wrappers) else {
    return None
  }
  let mut retained = fixed
  for input in sources {
    guard input.physical is FileRow(provider, selection, limits) else {
      continue
    }
    guard @row_file.native_relation_file_caller_preparation_inventory(
        selection,
        limits,
        prepared_provider=Some(provider),
      )
      is Some(units) &&
      @execution.preparation_representation_cost(units) is Some(bytes) &&
      @execution.checked_preparation_add_product(retained, bytes, 1L)
      is Some(next) else {
      return None
    }
    retained = next
  }
  guard @execution.checked_preparation_add_product(retained, vectors, 1L)
    is Some(base) &&
    @execution.checked_preparation_add_product(base, wrappers, 1L) is Some(base) &&
    @execution.checked_preparation_add_product(
      base,
      @execution.execution_capacity_retained_bytes(clock),
      1L,
    )
    is Some(base) &&
    @execution.checked_preparation_add_product(
      base,
      @execution.execution_capacity_retained_bytes(common),
      1L,
    )
    is Some(r) &&
    @execution.checked_preparation_add_product(
      base,
      @execution.execution_capacity_execution_bytes(common),
      1L,
    )
    is Some(e) else {
    return None
  }
  @execution.execution_capacity(r, e)
}

///|
/// Original Read constructor and all selection snapshots, separate from the
/// one business Work debit. No capacity is acquired by this quantity DATA.
pub fn native_relation_files_entry_read_capacity(
  sources : Array[NativeRelationFileQuerySource],
  graph : @strategy.CheckedDAG,
) -> @execution.ExecutionCapacity? {
  guard native_relation_files_work_control_capacity(sources, graph)
    is Some(work) &&
    native_relation_whole_file_preback_read_capacity() is Some(backing) else {
    return None
  }
  let mut r = @execution.execution_capacity_retained_bytes(work)
  let mut e = @execution.execution_capacity_execution_bytes(work)
  for source in sources {
    guard source.physical is FileRow(_, selection, _) else { continue }
    guard native_relation_file_entry_read_control_capacity(
        selection,
        prepared_diagnostic=true,
      )
      is Some(entry) &&
      @execution.checked_preparation_add_product(
        r,
        @execution.execution_capacity_retained_bytes(entry),
        1L,
      )
      is Some(nr) &&
      @execution.checked_preparation_add_product(
        e,
        @execution.execution_capacity_execution_bytes(entry),
        1L,
      )
      is Some(ne) else {
      return None
    }
    r = nr
    e = ne
  }
  guard @execution.checked_preparation_add_product(
      r,
      @execution.execution_capacity_retained_bytes(backing),
      1L,
    )
    is Some(r) &&
    @execution.checked_preparation_add_product(
      e,
      @execution.execution_capacity_execution_bytes(backing),
      1L,
    )
    is Some(e) else {
    return None
  }
  @execution.execution_capacity(r, e)
}
