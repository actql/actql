///|
fn kintone_read_request(
  read : ManagedRecordRead,
  target : KintoneHttpTarget,
  profile : KintoneSourceReadProfile,
) -> Result[
  @local.InstalledHttpSourceRequest,
  @local.InstalledHttpSourceCodecIssue,
] {
  let form = target.operation == "kintone:form:read"
  let body = if form {
    managed_record_form_request(read, profile.max_request_bytes)
  } else {
    managed_record_page_request(read, profile.max_request_bytes)
  }
  body
  .map_err(_ => @local.InstalledHttpSourceCodecIssue::InvalidResponse)
  .map(body => {
    operation: target.operation,
    path: target.path,
    body: @utf8.encode(body),
  })
}

///|
fn kintone_source_codec(
  profile : KintoneSourceReadProfile,
  original : RecordDeclaration,
  selection : @local.InstalledHttpSourceReadSelection,
  form : KintoneHttpTarget,
  records : KintoneHttpTarget,
  capacity : @execution.ExecutionCapacity,
) -> Result[
  @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue],
  @local.InstalledHttpSourceCodecIssue,
] {
  let read = match
    managed_record_read(
      original,
      Installed(selection),
      profile.page,
      profile.values,
      profile.max_contract_pairs,
      profile.page.max_rows,
    ) {
    Ok(read) => read
    Err(_) => return Err(InvalidResponse)
  }
  let previous = Ref(capacity)
  Ok({
    request: (_, _) => {
      kintone_read_request(
        read,
        if read.needs_form {
          form
        } else {
          records
        },
        profile,
      ).map(request => Some(request))
    },
    retire: None,
    reject_response: None,
    response_capacity: Some((request, reply) => {
      match
        managed_record_response_construction_capacity(
          read,
          previous.val,
          reply.body().length(),
          request.operation == form.operation,
          profile.form,
        ) {
        Some(capacity) => {
          previous.val = capacity
          Ok(capacity)
        }
        None => Err(ResponseCapacity)
      }
    }),
    consume: (request, reply, _) => {
      let body = reply.body()
      if request.operation == form.operation {
        managed_record_recheck_form(read, body, profile.form)
        .map_err(_ => @local.InstalledHttpSourceCodecIssue::InvalidResponse)
        .map(_ => if read.page is None { Observation } else { Verified })
      } else {
        let rows = match managed_record_project_page(read, body) {
          Ok(rows) => rows
          Err(_) => return Err(InvalidResponse)
        }
        kintone_read_request(read, form, profile).map(request => {
          let after = if read.terminal_page {
            @reader.VerificationContinuation::FinishAfterVerification
          } else {
            @reader.VerificationContinuation::NextAfterVerification(read.cursor)
          }
          @local.TypedRows({
            columns: read.columns,
            rows,
            row_keys: @catalog.record_page_records(read.page.unwrap()).map(record => {
              record.record_id
            }),
            position: Verify(request, after),
          })
        })
      }
    },
  })
}
