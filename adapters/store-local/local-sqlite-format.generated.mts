// Generated from scripts/local-sqlite-format.json.
export const localSqliteFormat = {
  "applicationId": 1095846978,
  "ordinaryReservationLimit": 4096,
  "storeLocation": {
    "stateDirectory": "state",
    "journalDatabaseFile": "client.sqlite3"
  },
  "connectionProfile": {
    "journalMode": "wal",
    "lockingMode": "normal",
    "synchronous": 2
  },
  "keyColumns": {
    "records": [
      "namespace",
      "record_key"
    ],
    "capacity": [
      "namespace",
      "reservation_key"
    ],
    "claims": [
      "namespace",
      "claim_key"
    ],
    "claimOrder": [
      "namespace",
      "ordinal"
    ],
    "capacityUsage": [
      "namespace"
    ],
    "storeUsage": [
      "singleton"
    ]
  },
  "catalog": [
    {
      "kind": "table",
      "name": "actql_records",
      "table": "actql_records",
      "ddl": "CREATE TABLE actql_records(namespace TEXT NOT NULL,record_key TEXT NOT NULL,revision INTEGER NOT NULL CHECK(revision >= 0),body BLOB NOT NULL,PRIMARY KEY(namespace, record_key)) STRICT"
    },
    {
      "kind": "table",
      "name": "actql_capacity",
      "table": "actql_capacity",
      "ddl": "CREATE TABLE actql_capacity(namespace TEXT NOT NULL,reservation_key TEXT NOT NULL,reserved_bytes INTEGER NOT NULL CHECK(reserved_bytes >= 0),reserved_objects INTEGER NOT NULL CHECK(reserved_objects >= 0),PRIMARY KEY(namespace, reservation_key)) STRICT"
    },
    {
      "kind": "table",
      "name": "actql_claims",
      "table": "actql_claims",
      "ddl": "CREATE TABLE actql_claims(namespace TEXT NOT NULL,claim_key TEXT NOT NULL,ordinal INTEGER NOT NULL CHECK(ordinal > 0),PRIMARY KEY(namespace, claim_key),UNIQUE(namespace, ordinal)) STRICT"
    },
    {
      "kind": "table",
      "name": "actql_capacity_usage",
      "table": "actql_capacity_usage",
      "ddl": "CREATE TABLE actql_capacity_usage (\n    namespace TEXT PRIMARY KEY NOT NULL,\n    reservations INTEGER NOT NULL CHECK(reservations > 0),\n    reserved_bytes INTEGER NOT NULL CHECK(reserved_bytes >= 0),\n    reserved_objects INTEGER NOT NULL CHECK(reserved_objects >= 0)\n) STRICT, WITHOUT ROWID"
    },
    {
      "kind": "table",
      "name": "actql_store_usage",
      "table": "actql_store_usage",
      "ddl": "CREATE TABLE actql_store_usage (\n    singleton INTEGER PRIMARY KEY CHECK(singleton = 1),\n    reservations INTEGER NOT NULL CHECK(reservations >= 0),\n    records INTEGER CHECK(records >= 0),\n    payload_bytes INTEGER CHECK(payload_bytes >= 0),\n    CHECK((records IS NULL) = (payload_bytes IS NULL))\n) STRICT"
    },
    {
      "kind": "index",
      "name": "actql_client_run_definition_unique",
      "table": "actql_records",
      "ddl": "CREATE UNIQUE INDEX actql_client_run_definition_unique ON actql_records(json_extract(json_extract(CAST(body AS TEXT),'$.run_definition'),'$.run_definition_cid')) WHERE namespace='client_runs'"
    },
    {
      "kind": "index",
      "name": "actql_client_read_evidence_request",
      "table": "actql_records",
      "ddl": "CREATE INDEX actql_client_read_evidence_request ON actql_records(CASE WHEN json_valid(CAST(body AS TEXT)) THEN CASE WHEN revision=0 AND typeof(revision)='integer' AND typeof(body)='blob' AND length(body)>0 AND length(body)<=65536 AND json_type(CAST(body AS TEXT))='object' AND json_type(CAST(body AS TEXT),'$.authorization_context')='text' AND json_type(CAST(body AS TEXT),'$.data_ceiling')='text' AND json_type(CAST(body AS TEXT),'$.egress_admission')='text' AND json_type(CAST(body AS TEXT),'$.request')='text' AND length(CAST(json_extract(CAST(body AS TEXT),'$.request') AS BLOB)) BETWEEN 1 AND 4096 AND json_remove(CAST(body AS TEXT),'$.authorization_context','$.data_ceiling','$.egress_admission','$.request')='{}' THEN json_extract(CAST(body AS TEXT),'$.request') ELSE json('invalid read evidence') END ELSE json('invalid read evidence') END) WHERE namespace='client_local_read_evidence'"
    },
    {
      "kind": "trigger",
      "name": "actql_submission_names_insert",
      "table": "actql_records",
      "ddl": "CREATE TRIGGER actql_submission_names_insert AFTER INSERT ON actql_records WHEN NEW.namespace='client_submission_names' BEGIN UPDATE actql_records SET revision=revision+1,body=CAST(CAST(body AS INTEGER)+1 AS BLOB) WHERE namespace='client_submission_name_custody' AND record_key='retained' AND revision<9223372036854775807 AND CAST(body AS INTEGER)>=0 AND CAST(body AS INTEGER)<1024 AND CAST(CAST(body AS INTEGER) AS TEXT)=CAST(body AS TEXT);SELECT CASE WHEN changes()=1 THEN 1 ELSE RAISE(ABORT,'name retained custody unavailable') END;END"
    },
    {
      "kind": "trigger",
      "name": "actql_submission_names_delete",
      "table": "actql_records",
      "ddl": "CREATE TRIGGER actql_submission_names_delete AFTER DELETE ON actql_records WHEN OLD.namespace='client_submission_names' BEGIN UPDATE actql_records SET revision=revision+1,body=CAST(CAST(body AS INTEGER)-1 AS BLOB) WHERE namespace='client_submission_name_custody' AND record_key='retained' AND revision<9223372036854775807 AND CAST(body AS INTEGER)>0 AND CAST(body AS INTEGER)<=1024 AND CAST(CAST(body AS INTEGER) AS TEXT)=CAST(body AS TEXT);SELECT CASE WHEN changes()=1 THEN 1 ELSE RAISE(ABORT,'name retained custody unavailable') END;END"
    }
  ],
  "readCatalog": "SELECT type, CASE WHEN length(CAST(name AS BLOB)) <= 893 THEN name END, CASE WHEN length(CAST(tbl_name AS BLOB)) <= 893 THEN tbl_name END, CASE WHEN length(CAST(sql AS BLOB)) <= 893 THEN sql END FROM main.sqlite_schema WHERE name NOT GLOB 'sqlite_*' ORDER BY name COLLATE BINARY LIMIT 10",
  "readHeader": "SELECT revision, length(body) FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2",
  "readBoundedBody": "SELECT revision, length(body), CASE WHEN length(body) <= ?3 THEN body END FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2",
  "observeRecord": "SELECT record_key, revision, length(body) AS body_bytes FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2",
  "observeSingletonRecord": "SELECT revision, length(body) AS body_bytes FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2 AND NOT EXISTS (SELECT 1 FROM main.actql_records WHERE namespace = ?1 AND record_key <> ?2)",
  "observeNextRecord": "SELECT record_key, revision, length(body) AS body_bytes FROM main.actql_records WHERE namespace = ?1 AND record_key > ?2 ORDER BY record_key LIMIT 1",
  "copyExactRecord": "SELECT body FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2 AND revision = ?3 AND length(body) = ?4",
  "copyExactSingletonRecord": "SELECT body FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2 AND revision = ?3 AND length(body) = ?4 AND NOT EXISTS (SELECT 1 FROM main.actql_records WHERE namespace = ?1 AND record_key <> ?2)",
  "copyExactNextRecord": "SELECT body FROM main.actql_records WHERE namespace = ?1 AND record_key = ?3 AND revision = ?4 AND length(body) = ?5 AND record_key = (SELECT record_key FROM main.actql_records WHERE namespace = ?1 AND record_key > ?2 ORDER BY record_key LIMIT 1)",
  "matchExactRecord": "SELECT 1 FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2 AND revision = ?3 AND length(body) = length(?4) AND body = ?4",
  "removeExactRecord": "DELETE FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2 AND revision = ?3 AND length(body) = length(?4) AND body = ?4",
  "insertRecord": "INSERT INTO main.actql_records(namespace, record_key, revision, body) VALUES (?1, ?2, 0, ?3)",
  "insertRecordIfAbsent": "INSERT INTO main.actql_records(namespace, record_key, revision, body) VALUES (?1, ?2, 0, ?3) ON CONFLICT(namespace, record_key) DO NOTHING",
  "replaceRecord": "UPDATE main.actql_records SET revision = revision + 1, body = ?4 WHERE namespace = ?1 AND record_key = ?2 AND revision = ?3 AND revision < 9223372036854775807",
  "readRunDefinitionOwner": "SELECT record_key, revision, length(body) FROM main.actql_records INDEXED BY actql_client_run_definition_unique WHERE namespace = 'client_runs' AND json_extract(json_extract(CAST(body AS TEXT),'$.run_definition'),'$.run_definition_cid') = ?1",
  "readEvidenceForRequest": "SELECT length(body) FROM main.actql_records INDEXED BY actql_client_read_evidence_request WHERE namespace = 'client_local_read_evidence' AND (CASE WHEN json_valid(CAST(body AS TEXT)) THEN CASE WHEN revision=0 AND typeof(revision)='integer' AND typeof(body)='blob' AND length(body)>0 AND length(body)<=65536 AND json_type(CAST(body AS TEXT))='object' AND json_type(CAST(body AS TEXT),'$.authorization_context')='text' AND json_type(CAST(body AS TEXT),'$.data_ceiling')='text' AND json_type(CAST(body AS TEXT),'$.egress_admission')='text' AND json_type(CAST(body AS TEXT),'$.request')='text' AND length(CAST(json_extract(CAST(body AS TEXT),'$.request') AS BLOB)) BETWEEN 1 AND 4096 AND json_remove(CAST(body AS TEXT),'$.authorization_context','$.data_ceiling','$.egress_admission','$.request')='{}' THEN json_extract(CAST(body AS TEXT),'$.request') ELSE json('invalid read evidence') END ELSE json('invalid read evidence') END) = ?1 COLLATE BINARY LIMIT ?2",
  "readReservation": "SELECT reserved_bytes, reserved_objects FROM main.actql_capacity WHERE namespace = ?1 AND reservation_key = ?2",
  "readCapacityUsage": "SELECT reservations, reserved_bytes, reserved_objects FROM main.actql_capacity_usage WHERE namespace = ?1",
  "readStoreUsage": "SELECT reservations, records, payload_bytes FROM main.actql_store_usage WHERE singleton = ?1",
  "insertStoreUsage": "INSERT INTO main.actql_store_usage(singleton, reservations, records, payload_bytes) VALUES (?1, ?2, ?3, ?4)",
  "insertReservation": "INSERT INTO main.actql_capacity(namespace, reservation_key, reserved_bytes, reserved_objects) VALUES (?1, ?2, ?3, ?4)",
  "replaceReservation": "UPDATE main.actql_capacity SET reserved_bytes = ?5, reserved_objects = ?6 WHERE namespace = ?1 AND reservation_key = ?2 AND reserved_bytes = ?3 AND reserved_objects = ?4",
  "deleteReservation": "DELETE FROM main.actql_capacity WHERE namespace = ?1 AND reservation_key = ?2 AND reserved_bytes = ?3 AND reserved_objects = ?4",
  "insertCapacityUsage": "INSERT INTO main.actql_capacity_usage(namespace, reservations, reserved_bytes, reserved_objects) VALUES (?1, ?2, ?3, ?4)",
  "replaceCapacityUsage": "UPDATE main.actql_capacity_usage SET reservations = ?5, reserved_bytes = ?6, reserved_objects = ?7 WHERE namespace = ?1 AND reservations = ?2 AND reserved_bytes = ?3 AND reserved_objects = ?4",
  "deleteCapacityUsage": "DELETE FROM main.actql_capacity_usage WHERE namespace = ?1 AND reservations = ?2 AND reserved_bytes = ?3 AND reserved_objects = ?4",
  "replaceStoreUsage": "UPDATE main.actql_store_usage SET reservations = ?5, records = ?6, payload_bytes = ?7 WHERE singleton = ?1 AND reservations = ?2 AND records IS ?3 AND payload_bytes IS ?4",
  "readClaim": "SELECT ordinal FROM main.actql_claims WHERE namespace = ?1 AND claim_key = ?2",
  "readLastClaim": "SELECT ordinal FROM main.actql_claims WHERE namespace = ?1 ORDER BY ordinal DESC LIMIT 1",
  "insertClaim": "INSERT INTO main.actql_claims(namespace, claim_key, ordinal) VALUES (?1, ?2, ?3)",
  "replaceExactRecord": "UPDATE main.actql_records SET revision = ?5, body = ?6 WHERE namespace = ?1 AND record_key = ?2 AND revision = ?3 AND length(body) = length(?4) AND body = ?4 AND revision < ?5"
} as const;

export const localSqlitePublicationFormat = {
  "applicationId": 1095846992,
  "storeLocation": {
    "resultsDirectory": "results",
    "publicationDatabaseFile": ".actql-publication.sqlite3"
  },
  "connectionProfile": {
    "journalMode": "wal",
    "lockingMode": "normal",
    "synchronous": 2
  },
  "catalog": [
    {
      "kind": "table",
      "name": "actql_records",
      "table": "actql_records",
      "ddl": "CREATE TABLE actql_records(namespace TEXT NOT NULL,record_key TEXT NOT NULL,revision INTEGER NOT NULL CHECK(revision >= 0),body BLOB NOT NULL,PRIMARY KEY(namespace, record_key)) STRICT"
    },
    {
      "kind": "table",
      "name": "actql_capacity",
      "table": "actql_capacity",
      "ddl": "CREATE TABLE actql_capacity(namespace TEXT NOT NULL,reservation_key TEXT NOT NULL,reserved_bytes INTEGER NOT NULL CHECK(reserved_bytes >= 0),reserved_objects INTEGER NOT NULL CHECK(reserved_objects >= 0),PRIMARY KEY(namespace, reservation_key)) STRICT"
    },
    {
      "kind": "table",
      "name": "actql_claims",
      "table": "actql_claims",
      "ddl": "CREATE TABLE actql_claims(namespace TEXT NOT NULL,claim_key TEXT NOT NULL,ordinal INTEGER NOT NULL CHECK(ordinal > 0),PRIMARY KEY(namespace, claim_key),UNIQUE(namespace, ordinal)) STRICT"
    },
    {
      "kind": "table",
      "name": "actql_capacity_usage",
      "table": "actql_capacity_usage",
      "ddl": "CREATE TABLE actql_capacity_usage (\n    namespace TEXT PRIMARY KEY NOT NULL,\n    reservations INTEGER NOT NULL CHECK(reservations > 0),\n    reserved_bytes INTEGER NOT NULL CHECK(reserved_bytes >= 0),\n    reserved_objects INTEGER NOT NULL CHECK(reserved_objects >= 0)\n) STRICT, WITHOUT ROWID"
    },
    {
      "kind": "table",
      "name": "actql_store_usage",
      "table": "actql_store_usage",
      "ddl": "CREATE TABLE actql_store_usage (\n    singleton INTEGER PRIMARY KEY CHECK(singleton = 1),\n    reservations INTEGER NOT NULL CHECK(reservations >= 0),\n    records INTEGER CHECK(records >= 0),\n    payload_bytes INTEGER CHECK(payload_bytes >= 0),\n    CHECK((records IS NULL) = (payload_bytes IS NULL))\n) STRICT"
    },
    {
      "kind": "index",
      "name": "actql_publication_read_evidence_scope",
      "table": "actql_records",
      "ddl": "CREATE INDEX actql_publication_read_evidence_scope ON actql_records((json_extract((CASE WHEN json_valid(CAST(body AS TEXT)) THEN CASE WHEN revision=0 AND typeof(revision)='integer' AND typeof(body)='blob' AND length(body)>0 AND length(body)<=65536 AND json_type(CAST(body AS TEXT))='object' AND json_type(CAST(body AS TEXT),'$.authorization_context')='text' AND json_type(CAST(body AS TEXT),'$.data_ceiling')='text' AND json_type(CAST(body AS TEXT),'$.egress_admission')='text' AND json_type(CAST(body AS TEXT),'$.request')='text' AND length(CAST(json_extract(CAST(body AS TEXT),'$.request') AS BLOB)) BETWEEN 1 AND 4096 AND json_remove(CAST(body AS TEXT),'$.authorization_context','$.data_ceiling','$.egress_admission','$.request')='{}' THEN json_extract(CAST(body AS TEXT),'$.request') ELSE json('invalid read evidence') END ELSE json('invalid read evidence') END), '$.logical_request_scope_cid')) COLLATE BINARY) WHERE namespace='client_local_read_evidence'"
    },
    {
      "kind": "index",
      "name": "actql_private_effect_result_recovery",
      "table": "actql_records",
      "ddl": "CREATE INDEX actql_private_effect_result_recovery ON actql_records((CASE WHEN json_valid(CAST(body AS TEXT)) THEN CASE WHEN json_type(CAST(body AS TEXT), '$[2]') = 'text' AND length(CAST(json_extract(CAST(body AS TEXT), '$[2]') AS BLOB)) = 71 THEN json_extract(CAST(body AS TEXT), '$[2]') ELSE '' END ELSE '' END || ':' || record_key)) WHERE namespace = 'effect_result_payload_owner' AND NOT (revision = 1 AND body = X'72657469726564')"
    }
  ],
  "readCatalog": "SELECT type, CASE WHEN length(CAST(name AS BLOB)) <= 960 THEN name END, CASE WHEN length(CAST(tbl_name AS BLOB)) <= 960 THEN tbl_name END, CASE WHEN length(CAST(sql AS BLOB)) <= 960 THEN sql END FROM main.sqlite_schema WHERE name NOT GLOB 'sqlite_*' ORDER BY name COLLATE BINARY LIMIT 8",
  "readEvidenceForScope": "SELECT length(body) FROM main.actql_records INDEXED BY actql_publication_read_evidence_scope WHERE namespace = 'client_local_read_evidence' AND (json_extract((CASE WHEN json_valid(CAST(body AS TEXT)) THEN CASE WHEN revision=0 AND typeof(revision)='integer' AND typeof(body)='blob' AND length(body)>0 AND length(body)<=65536 AND json_type(CAST(body AS TEXT))='object' AND json_type(CAST(body AS TEXT),'$.authorization_context')='text' AND json_type(CAST(body AS TEXT),'$.data_ceiling')='text' AND json_type(CAST(body AS TEXT),'$.egress_admission')='text' AND json_type(CAST(body AS TEXT),'$.request')='text' AND length(CAST(json_extract(CAST(body AS TEXT),'$.request') AS BLOB)) BETWEEN 1 AND 4096 AND json_remove(CAST(body AS TEXT),'$.authorization_context','$.data_ceiling','$.egress_admission','$.request')='{}' THEN json_extract(CAST(body AS TEXT),'$.request') ELSE json('invalid read evidence') END ELSE json('invalid read evidence') END), '$.logical_request_scope_cid')) = ?1 COLLATE BINARY LIMIT ?2"
} as const;

export const localSqlitePhysicalObjectCatalog = {
  "physical_objects": {
    "kind": "table",
    "name": "physical_objects",
    "table": "physical_objects",
    "ddl": "CREATE TABLE physical_objects (\n  cid TEXT PRIMARY KEY, byte_count INTEGER NOT NULL CHECK(byte_count>=0),\n  device TEXT NOT NULL, inode TEXT NOT NULL\n) WITHOUT ROWID"
  },
  "physical_object_preparations": {
    "kind": "table",
    "name": "physical_object_preparations",
    "table": "physical_object_preparations",
    "ddl": "CREATE TABLE physical_object_preparations (\n  cid TEXT NOT NULL, byte_count INTEGER NOT NULL CHECK(byte_count>=0),\n  device TEXT NOT NULL, inode TEXT NOT NULL, semantic_cid TEXT,\n  PRIMARY KEY(cid,device,inode)\n) WITHOUT ROWID"
  },
  "physical_object_usage": {
    "kind": "table",
    "name": "physical_object_usage",
    "table": "physical_object_usage",
    "ddl": "CREATE TABLE physical_object_usage (\n  id INTEGER PRIMARY KEY CHECK(id=1), complete INTEGER NOT NULL CHECK(complete IN (0,1)),\n  objects INTEGER NOT NULL CHECK(objects>=0), bytes INTEGER NOT NULL CHECK(bytes>=0),\n  ack_revision INTEGER NOT NULL CHECK(ack_revision>=1 AND ack_revision<=9007199254740991)\n)"
  }
} as const;

export const localSqliteObservationFormat = {
  "version": "actql-client-observation-custody/0.1",
  "catalog": [
    {
      "kind": "table",
      "name": "client_observation_format",
      "table": "client_observation_format",
      "ddl": "CREATE TABLE client_observation_format (\n        singleton INTEGER PRIMARY KEY CHECK (singleton = 1),\n        version TEXT NOT NULL\n      ) STRICT"
    },
    {
      "kind": "table",
      "name": "client_observation_runs",
      "table": "client_observation_runs",
      "ddl": "CREATE TABLE client_observation_runs (\n        namespace_id TEXT NOT NULL, authority_scope_cid TEXT NOT NULL,\n        run_definition_cid TEXT NOT NULL, caller_request_id TEXT NOT NULL,\n        scope TEXT NOT NULL, configuration_revision TEXT NOT NULL,\n        context_json TEXT, records INTEGER NOT NULL CHECK (records >= 0),\n        bytes INTEGER NOT NULL CHECK (bytes >= 0), owner_fact_key TEXT,\n        PRIMARY KEY (namespace_id, authority_scope_cid, run_definition_cid)\n      ) STRICT"
    }
  ],
  "seed": "INSERT INTO client_observation_format VALUES (1, 'actql-client-observation-custody/0.1')",
  "readRunRequest": "SELECT CASE WHEN length(CAST(json_extract(CAST(body AS TEXT),'$.request') AS BLOB)) <= 4096 THEN json_extract(CAST(body AS TEXT),'$.request') END AS request FROM main.actql_records INDEXED BY actql_client_run_definition_unique WHERE namespace = 'client_runs' AND json_extract(json_extract(CAST(body AS TEXT),'$.run_definition'),'$.run_definition_cid') = ?1 AND json_extract(json_extract(CAST(body AS TEXT),'$.run_definition'),'$.scope_id') = ?2",
  "readRunDefinition": "SELECT CASE WHEN length(CAST(json_extract(CAST(body AS TEXT),'$.run_definition') AS BLOB)) <= 65536 THEN json_extract(CAST(body AS TEXT),'$.run_definition') END AS definition FROM main.actql_records INDEXED BY actql_client_run_definition_unique WHERE namespace = 'client_runs' AND json_extract(json_extract(CAST(body AS TEXT),'$.run_definition'),'$.run_definition_cid') = ?1 AND json_extract(json_extract(CAST(body AS TEXT),'$.run_definition'),'$.scope_id') = ?2"
} as const;

export const localSqliteCombinedFormat = {
  ...localSqliteFormat,
  applicationId: 1095846995,
  catalog: [...localSqliteFormat.catalog, {"kind":"index","name":"actql_publication_read_evidence_scope","table":"actql_records","ddl":"CREATE INDEX actql_publication_read_evidence_scope ON actql_records((json_extract((CASE WHEN json_valid(CAST(body AS TEXT)) THEN CASE WHEN revision=0 AND typeof(revision)='integer' AND typeof(body)='blob' AND length(body)>0 AND length(body)<=65536 AND json_type(CAST(body AS TEXT))='object' AND json_type(CAST(body AS TEXT),'$.authorization_context')='text' AND json_type(CAST(body AS TEXT),'$.data_ceiling')='text' AND json_type(CAST(body AS TEXT),'$.egress_admission')='text' AND json_type(CAST(body AS TEXT),'$.request')='text' AND length(CAST(json_extract(CAST(body AS TEXT),'$.request') AS BLOB)) BETWEEN 1 AND 4096 AND json_remove(CAST(body AS TEXT),'$.authorization_context','$.data_ceiling','$.egress_admission','$.request')='{}' THEN json_extract(CAST(body AS TEXT),'$.request') ELSE json('invalid read evidence') END ELSE json('invalid read evidence') END), '$.logical_request_scope_cid')) COLLATE BINARY) WHERE namespace='client_local_read_evidence'"}, {"kind":"index","name":"actql_captured_content_pending","table":"actql_records","ddl":"CREATE INDEX actql_captured_content_pending ON actql_records(record_key) WHERE namespace = 'captured_content' AND revision = 0"}, {"kind":"index","name":"actql_effect_source_holding_pending","table":"actql_records","ddl":"CREATE INDEX actql_effect_source_holding_pending ON actql_records(record_key) WHERE namespace = 'effect_source_custody' AND revision = 0 AND length(CAST(record_key AS BLOB)) = 71"}, {"kind":"index","name":"actql_private_effect_result_recovery","table":"actql_records","ddl":"CREATE INDEX actql_private_effect_result_recovery ON actql_records((CASE WHEN json_valid(CAST(body AS TEXT)) THEN CASE WHEN json_type(CAST(body AS TEXT), '$[2]') = 'text' AND length(CAST(json_extract(CAST(body AS TEXT), '$[2]') AS BLOB)) = 71 THEN json_extract(CAST(body AS TEXT), '$[2]') ELSE '' END ELSE '' END || ':' || record_key)) WHERE namespace = 'effect_result_payload_owner' AND NOT (revision = 1 AND body = X'72657469726564')"}, ...Object.values(localSqlitePhysicalObjectCatalog), ...localSqliteObservationFormat.catalog, {"kind":"trigger","name":"actql_client_effect_run_explanation_delete","table":"actql_records","ddl":"CREATE TRIGGER actql_client_effect_run_explanation_delete AFTER DELETE ON actql_records WHEN OLD.namespace='client_runs' BEGIN DELETE FROM actql_records WHERE namespace='client_effect_run_explanation' AND record_key=OLD.record_key;END"}],
  readCatalog: "SELECT type, CASE WHEN length(CAST(name AS BLOB)) <= 960 THEN name END, CASE WHEN length(CAST(tbl_name AS BLOB)) <= 960 THEN tbl_name END, CASE WHEN length(CAST(sql AS BLOB)) <= 960 THEN sql END FROM main.sqlite_schema WHERE name NOT GLOB 'sqlite_*' ORDER BY name COLLATE BINARY LIMIT 20",
  seed: "INSERT INTO physical_object_usage VALUES(1,1,0,0,1);INSERT INTO client_observation_format VALUES (1, 'actql-client-observation-custody/0.1')",
  readPrivateEffectResultRecovery: "SELECT record_key, revision, body, typeof(body) = 'blob' FROM main.actql_records INDEXED BY actql_private_effect_result_recovery WHERE namespace = 'effect_result_payload_owner' AND NOT (revision = 1 AND body = X'72657469726564') AND namespace = ?1 AND (CASE WHEN json_valid(CAST(body AS TEXT)) THEN CASE WHEN json_type(CAST(body AS TEXT), '$[2]') = 'text' AND length(CAST(json_extract(CAST(body AS TEXT), '$[2]') AS BLOB)) = 71 THEN json_extract(CAST(body AS TEXT), '$[2]') ELSE '' END ELSE '' END || ':' || record_key) > ?2 ORDER BY (CASE WHEN json_valid(CAST(body AS TEXT)) THEN CASE WHEN json_type(CAST(body AS TEXT), '$[2]') = 'text' AND length(CAST(json_extract(CAST(body AS TEXT), '$[2]') AS BLOB)) = 71 THEN json_extract(CAST(body AS TEXT), '$[2]') ELSE '' END ELSE '' END || ':' || record_key) LIMIT 1",
  physicalObjectRecovery: {"read":"PRAGMA user_version","sealed":0,"unsealed":1,"owner":"node-keyed-raw","nativeOpen":"preserve","seal":"PRAGMA user_version=0","begin":"PRAGMA user_version=1"},
  readPendingContent: "SELECT record_key, CASE WHEN length(body) <= ? THEN body END AS body FROM main.actql_records INDEXED BY actql_captured_content_pending WHERE namespace = 'captured_content' AND revision = 0 AND record_key >= ? ORDER BY record_key LIMIT 1",
  readPendingEffectHoldings: "SELECT record_key FROM main.actql_records INDEXED BY actql_effect_source_holding_pending WHERE namespace = 'effect_source_custody' AND revision = 0 AND length(CAST(record_key AS BLOB)) = 71 AND record_key > ? ORDER BY record_key LIMIT ?",
  readPendingCheckpointExtent: "WITH checkpoint_links AS (\nSELECT p.record_key, p.revision, p.body AS pointer, link.key AS position,\n  o.namespace AS owner_namespace, o.record_key AS owner_key,\n  o.revision AS owner_revision, o.body AS owner_body\nFROM (\n  SELECT record_key, revision, body FROM main.actql_records\n  WHERE namespace = ? AND record_key > ? ORDER BY record_key LIMIT ?\n) AS p\nLEFT JOIN json_each(CASE WHEN length(p.body) <= 4096 AND json_valid(CAST(p.body AS TEXT))\n  THEN CASE WHEN json_array_length(CAST(p.body AS TEXT)) BETWEEN 1 AND 5 THEN CAST(p.body AS TEXT) END END) AS link\nLEFT JOIN main.actql_records AS o\n  ON o.namespace = CASE WHEN link.type = 'array' THEN json_extract(link.value, '$[0]') END\n AND o.record_key = CASE WHEN link.type = 'array' THEN json_extract(link.value, '$[1]') END\n), checkpoint_rows AS (\n  SELECT * FROM checkpoint_links\n  UNION ALL\n  SELECT p.record_key, p.revision, NULL, 5,\n    e.namespace, e.record_key, e.revision, e.body\n  FROM checkpoint_links AS p\n  JOIN main.actql_records AS e ON e.namespace = 'client_effect_ledger_entries'\n    AND e.record_key >= p.owner_key || '/' || substr(p.record_key, -71) || '/'\n    AND e.record_key < p.owner_key || '/' || substr(p.record_key, -71) || '0'\n  WHERE p.position = 0 AND p.owner_namespace = 'client_runs'\n)\nSELECT count(*) AS rows, count(owner_key) AS owners,\n  coalesce(sum(length(CAST(record_key AS BLOB)) + coalesce(length(pointer), 0) +\n               length(CAST(owner_namespace AS BLOB)) +\n               length(CAST(owner_key AS BLOB)) + length(owner_body)), 0) AS bytes\nFROM checkpoint_rows",
  readPendingCheckpointBodies: "WITH checkpoint_links AS (\nSELECT p.record_key, p.revision, p.body AS pointer, link.key AS position,\n  o.namespace AS owner_namespace, o.record_key AS owner_key,\n  o.revision AS owner_revision, o.body AS owner_body\nFROM (\n  SELECT record_key, revision, body FROM main.actql_records\n  WHERE namespace = ? AND record_key > ? ORDER BY record_key LIMIT ?\n) AS p\nLEFT JOIN json_each(CASE WHEN length(p.body) <= 4096 AND json_valid(CAST(p.body AS TEXT))\n  THEN CASE WHEN json_array_length(CAST(p.body AS TEXT)) BETWEEN 1 AND 5 THEN CAST(p.body AS TEXT) END END) AS link\nLEFT JOIN main.actql_records AS o\n  ON o.namespace = CASE WHEN link.type = 'array' THEN json_extract(link.value, '$[0]') END\n AND o.record_key = CASE WHEN link.type = 'array' THEN json_extract(link.value, '$[1]') END\n), checkpoint_rows AS (\n  SELECT * FROM checkpoint_links\n  UNION ALL\n  SELECT p.record_key, p.revision, NULL, 5,\n    e.namespace, e.record_key, e.revision, e.body\n  FROM checkpoint_links AS p\n  JOIN main.actql_records AS e ON e.namespace = 'client_effect_ledger_entries'\n    AND e.record_key >= p.owner_key || '/' || substr(p.record_key, -71) || '/'\n    AND e.record_key < p.owner_key || '/' || substr(p.record_key, -71) || '0'\n  WHERE p.position = 0 AND p.owner_namespace = 'client_runs'\n)\nSELECT record_key, revision, pointer, owner_namespace, owner_key, owner_revision, owner_body\nFROM checkpoint_rows ORDER BY record_key, position, owner_key",
  readEvidenceForScope: localSqlitePublicationFormat.readEvidenceForScope,
} as const;
