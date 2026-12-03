// Typed physical projection only. Existing Core, Store and credential owners
// retain Content custody, approved claims, send/ACK and Unknown responsibility.

///|
#export_name("gcsUploadFailureCode")
pub fn gcs_upload_failure_code(issue : @catalog.ObjectUploadIssue) -> String {
  match issue {
    InvalidBinding => "GcsInvalidUploadBinding"
    InvalidInput => "GcsInvalidUploadInput"
    ForeignBinding => "GcsForeignUploadBinding"
    ContentMismatch => "GcsUploadContentMismatch"
    TargetExists => "GcsUploadTargetExists"
    StaleObservation => "GcsStaleUploadObservation"
    CapacityExceeded => "GcsUploadCapacityExceeded"
    RequiresResumable => "GcsUploadRequiresResumable"
  }
}

///|
pub fn gcs_upload_binding(
  collection : @catalog.ObjectCollectionBinding,
  command_cid : String,
  permissions : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_entries : Int32,
  max_content_bytes : Int32,
  max_body_bytes : Int32,
  max_path_bytes : Int32,
  max_identity_bytes : Int32,
) -> Result[@catalog.ObjectUploadBinding, @catalog.ObjectUploadIssue] {
  @catalog.prepare_object_upload_binding(collection, command_cid, permissions, {
    metadata: {
      max_bytes,
      max_nodes,
      max_depth,
      max_metadata_entries: max_entries,
    },
    max_content_bytes,
    max_body_bytes,
    max_path_bytes,
    max_identity_bytes,
  })
}

///|
#export_name("gcsUploadMetadataPath")
pub fn gcs_upload_metadata_path(
  binding : @catalog.ObjectUploadBinding,
  name : String,
) -> Result[String, @catalog.ObjectUploadIssue] {
  @catalog.object_upload_metadata_path(binding, name)
}

///|
#export_name("gcsUploadMetadataMaxBytes")
pub fn gcs_upload_metadata_max_bytes(
  binding : @catalog.ObjectUploadBinding,
) -> Int32 {
  @catalog.object_upload_metadata_max_bytes(binding)
}

///|
#export_name("gcsUploadObservation")
pub fn gcs_upload_observation(
  binding : @catalog.ObjectUploadBinding,
  name : String,
  status : Int32,
  bytes : Bytes,
) -> Result[@catalog.ObjectUploadObservation, @catalog.ObjectUploadIssue] {
  @catalog.admit_object_upload_observation(binding, name, status, bytes)
}

///|
pub fn gcs_upload_target_observation(
  binding : @catalog.ObjectUploadBinding,
  name : String,
  status : Int32,
  bytes : Bytes,
  headers : Array[(String, String)],
) -> Result[@catalog.ObjectUploadObservation, @catalog.ObjectUploadIssue] {
  @catalog.admit_object_upload_target_observation(
    binding, name, status, bytes, headers,
  )
}

///|
#export_name("gcsUploadPrepareMultipart")
pub fn gcs_upload_prepare_multipart(
  binding : @catalog.ObjectUploadBinding,
  before : @catalog.ObjectUploadObservation,
  content : Bytes,
  content_ref_cid : String,
  content_cid : String,
  media_type : String,
  overwrite_presence : String,
  marker : String,
) -> Result[@catalog.ObjectUploadRequest, @catalog.ObjectUploadIssue] {
  // The private physical ABI carries a closed DATA spelling, not compiler
  // Option<Bool> layout. Never collapse absent into an explicit false.
  let overwrite : Bool? = match overwrite_presence {
    "absent" => None
    "false" => Some(false)
    "true" => Some(true)
    _ => return Err(InvalidInput)
  }
  @catalog.prepare_object_multipart_upload(
    binding, before, content, content_ref_cid, content_cid, media_type, overwrite,
    marker,
  )
}

///|
#export_name("gcsUploadBody")
pub fn gcs_upload_body(
  binding : @catalog.ObjectUploadBinding,
  request : @catalog.ObjectUploadRequest,
) -> Result[Bytes, @catalog.ObjectUploadIssue] {
  @catalog.object_upload_body_for(binding, request)
}

///|
#export_name("gcsUploadProjection")
pub fn gcs_upload_projection(
  binding : @catalog.ObjectUploadBinding,
  request : @catalog.ObjectUploadRequest,
  max_bytes : Int32,
) -> Result[String, @catalog.ObjectUploadIssue] {
  @catalog.object_upload_projection_json(binding, request, max_bytes)
}

///|
#export_name("gcsUploadRecheck")
pub fn gcs_upload_recheck(
  binding : @catalog.ObjectUploadBinding,
  request : @catalog.ObjectUploadRequest,
  current : @catalog.ObjectUploadObservation,
) -> Result[Unit, @catalog.ObjectUploadIssue] {
  @catalog.recheck_object_upload(binding, request, current)
}

///|
#export_name("gcsUploadResponseMatches")
pub fn gcs_upload_response_matches(
  binding : @catalog.ObjectUploadBinding,
  request : @catalog.ObjectUploadRequest,
  response : @catalog.ObjectMetadata,
) -> Bool {
  @catalog.object_upload_response_matches(binding, request, response)
}

///|
#export_name("gcsUploadResponseProjection")
pub fn gcs_upload_response_projection(
  binding : @catalog.ObjectUploadBinding,
  request : @catalog.ObjectUploadRequest,
  status : Int32,
  body : Bytes,
  max_bytes : Int32,
) -> Result[String, @catalog.ObjectUploadIssue] {
  @catalog.object_upload_response_projection_json(
    binding, request, status, body, max_bytes,
  )
}

///|
#export_name("gcsUploadBinding")
pub fn gcs_upload_binding__js(
  js_arg_0 : @catalog.ObjectCollectionBinding,
  js_arg_1 : String,
  js_arg_2 : FixedArray[String],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
) -> Result[@catalog.ObjectUploadBinding, @catalog.ObjectUploadIssue] {
  let js_boundary_export_result = gcs_upload_binding(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
  )
  js_boundary_export_result
}

///|
#export_name("gcsUploadTargetObservation")
pub fn gcs_upload_target_observation__js(
  js_arg_0 : @catalog.ObjectUploadBinding,
  js_arg_1 : String,
  js_arg_2 : Int32,
  js_arg_3 : Bytes,
  js_arg_4 : FixedArray[(String, String)],
) -> Result[@catalog.ObjectUploadObservation, @catalog.ObjectUploadIssue] {
  let js_boundary_export_result = gcs_upload_target_observation(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    Array::from_fixed_array(js_arg_4),
  )
  js_boundary_export_result
}
