///|
// Private routing only. The existing capture owns actual entry/current/SQL
// exchange and the first return failure. Retain the body issue independently;
// a failed scope return cannot turn a checked read into permission or success.
fn[T] read_binding_in_original_read(
  capture : NativeLocalJournalCapture,
  call : (NativeLocalHostConnection, NativeClientJournalOperationAccess) -> Result[
    T,
    NativeLocalReadBindingIssue,
  ],
) -> Result[T, NativeLocalReadBindingIssue] {
  read_binding_with_material_in_original_read(capture, (
    host,
    _material,
    operations,
  ) => call(host, operations))
}

///|
// The closed read-policy operation consumes this already-admitted material.
// Keep the original body/return error join identical to the other read routes.
fn[T] read_binding_with_material_in_original_read(
  capture : NativeLocalJournalCapture,
  call : (
    NativeLocalHostConnection,
    NativeLocalAdoptionMaterial,
    NativeClientJournalOperationAccess,
  ) -> Result[T, NativeLocalReadBindingIssue],
) -> Result[T, NativeLocalReadBindingIssue] {
  join_original_read_binding(keep => {
    capture.with_current_adoption_material_in_original_read((
      host,
      material,
      operations,
    ) => keep(call(host, material, operations)))
  })
}

///|
fn[T] join_original_read_binding(
  run : (
    (Result[T, NativeLocalReadBindingIssue]) -> Result[
      Unit,
      NativeLocalAdoptionIssue,
    ],
  ) -> Result[Unit, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalReadBindingIssue] {
  let output : Ref[Result[T, NativeLocalReadBindingIssue]?] = Ref(None)
  let captured = run(result => {
    output.val = Some(result)
    match result {
      Err(Journal(issue) | SubmittedResult(Journal(issue))) if issue.requires_transaction_reconciliation() =>
        Err(Journal(issue))
      Err(OriginalRead(_, issue)) if issue.requires_transaction_reconciliation() =>
        Err(issue)
      _ => Ok(())
    }
  })
  match (captured, output.val) {
    (Err(issue), result) =>
      Err(
        OriginalRead(
          match result {
            Some(Err(primary)) => Some(primary)
            _ => None
          },
          issue,
        ),
      )
    (Ok(_), Some(result)) => result
    (Ok(_), None) => Err(Adoption(OriginalResourceScopePending))
  }
}

///|
/// Bind one requested original Result after the SAME committed Run/Store/current
/// lookup. The optional independent sink file remains an exact adopted original.
/// The returned binding contains a finite one-name selection; templates cannot
/// reach read/egress code, and old finite selections are never widened.
pub fn NativeLocalJournalCapture::bind_requested_original_result_read_in_original_read(
  self : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  original : NativeClientOriginalRunSelection,
  store : @publication_store.Store?,
  namespace_id : String,
  result_name : String,
  now : Double,
  prepare : (Int64, Int64) -> Bool,
  material_file~ : String? = None,
  file_configuration~ : String? = None,
  https_authority~ : NativeLocalPolicyAuthority? = None,
  https_download~ : Int64? = None,
  describe~ : Bool = false,
) -> Result[NativeLocalReadPolicyBinding, NativeLocalReadBindingIssue] {
  // Synchronous wrapper closure1H9R1W; six optional input/result contexts
  // 6H9R5W; original predicate1H9R and primary cell1H1R; caught issue Some
  // 1H1R1W; final checked return/match2H2R2W. These controls coexist with the
  // separately admitted finite selection and original Store read (12H31R9W).
  // Retain conservatively until this SAME command Read actually retires.
  guard @execution.preparation_representation_cost({
      record_headers: 12L,
      reference_slots: 31L,
      scalar_words: 9L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(cost) &&
    prepare(cost, cost) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  join_original_read_binding(keep => {
    let bind = (
      host : NativeLocalHostConnection,
      operations : NativeClientJournalOperationAccess,
      store_read : NativeClientResultManifestSource?,
    ) => {
      keep(
        host
        .bind_result_read_policy_for_run_with_capture(
          policy,
          original.reference,
          original.request,
          now,
          capture=Some(self),
          material_file~,
          file_configuration~,
          requested_result=Some(
            (original, store_read, namespace_id, result_name),
          ),
          construction=Some(prepare),
          requested_operations=operations,
          https_authority~,
          https_download~,
          describe~,
        )
        .bind(binding => {
          match (store, binding.selection.sink, file_configuration) {
            (Some(_), _, _) | (None, Stdout, _) | (None, File, Some(_)) =>
              Ok(binding)
            _ => Err(SelectionMismatch)
          }
        }),
      )
    }
    match store {
      None =>
        self.with_current_adoption_material_in_original_read((
          host,
          _,
          operations,
        ) => bind(host, operations, None))
      Some(store) =>
        self.with_borrowed_journal_in_original_read(
          () => keep(Err(SelectionMismatch)),
          (host, _, operations, write) => {
            bind(host, operations, Some((store, write.manifest_read(store))))
          },
        )
    }
  })
}
