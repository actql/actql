import {DatabaseSync} from 'node:sqlite';
import {join} from 'node:path';
import localSqliteFormat from '../local-sqlite-format.json' with {type: 'json'};

export function countSourceCredentialJournalEntries(installation: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const journal = new DatabaseSync(join(installation, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const counts = journal.prepare(`
      SELECT
        (SELECT count(*) FROM actql_records WHERE namespace = 'credential-source-read-grants-v1') AS grants,
        (SELECT count(*) FROM actql_records WHERE namespace GLOB 'native-credential-use:*') AS uses,
        (SELECT count(*) FROM actql_claims WHERE namespace GLOB 'native-credential-use:*') AS claims
    `).get()!;
    return {grants: counts.grants, uses: counts.uses, claims: counts.claims};
  } finally {
    journal.close();
  }
}
