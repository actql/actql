// Generated from scripts/local-sqlite-format.json.

///|
pub fn client_local_journal_state_directory() -> String {
  "state"
}

///|
pub fn client_local_journal_database_filename() -> String {
  "client.sqlite3"
}

///|
pub fn client_local_publication_results_directory() -> String {
  "results"
}

///|
pub fn client_local_publication_database_filename() -> String {
  ".actql-publication.sqlite3"
}

///|
const CLIENT_LOCAL_JOURNAL_ADOPTION_NAMESPACE : String = "client_local_adoption"

///|
const CLIENT_LOCAL_JOURNAL_ADOPTION_KEY : String = "adoption"

///|
const CLIENT_LOCAL_JOURNAL_CUSTODY_VERSION : String = "actql-native-local-journal-custody/0.1"

///|
pub const CLIENT_CONTENT_EVIDENCE_STARTUP_NAMESPACE : String = "client_content_evidence_startup"

///|
pub const CLIENT_CONTENT_EVIDENCE_STARTUP_KEY : String = "pending"

///|
pub const CLIENT_CONTENT_EVIDENCE_STARTUP_BYTES : Int32 = 32

///|
pub const CLIENT_CAPTURED_CONTENT_NAMESPACE : String = "captured_content"

///|
pub const CLIENT_MODEL_RESOURCE_CUT_NAMESPACE : String = "client_model_resource_cut"

///|
pub const CLIENT_MODEL_RESOURCE_CUT_MAX_WIRE_BYTES : Int32 = 3145728

///|
pub const CLIENT_SOURCE_CAPTURE_RESERVATION_NAMESPACE : String = "client_source_capture_reservations"

///|
pub const CLIENT_SOURCE_CAPTURE_RESERVATION_KEY_BYTES : Int32 = 36

///|
pub const CLIENT_SOURCE_CAPTURE_RESERVATION_BODY_BYTES : Int32 = 41

///|
const CLIENT_EFFECT_RUN_EXPLANATION_NAMESPACE : String = "client_effect_run_explanation"

///|
const CLIENT_LOCAL_SETTINGS_NAMESPACE : String = "client_local_settings"

///|
const CLIENT_LOCAL_SETTINGS_MANIFEST_KEY : String = "manifest"

///|
const CLIENT_LOCAL_SETTINGS_MANIFEST_VERSION : String = "actql-native-local-configuration-selection/0.1"

///|
const CLIENT_LOCAL_SETTINGS_FILE_KEY_PREFIX : String = "file:"

///|
const CLIENT_LOCAL_RUN_ID_INDEX_NAMESPACE : String = "client_run_id_index"

///|
fn client_local_run_id_index_ambiguous_body() -> Bytes {
  b"ambiguous"
}

///|
const CLIENT_LOCAL_RUN_REFERENCE_INDEX_NAMESPACE : String = "client_run_reference_index"

///|
fn client_local_run_reference_index_ambiguous_body() -> Bytes {
  b"ambiguous"
}
