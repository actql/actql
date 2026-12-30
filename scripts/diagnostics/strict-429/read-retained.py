"""Project the single mock Run's retained Journal into closed facts."""
import json
import pathlib
import sqlite3
import sys

root = pathlib.Path(sys.argv[1])
ref = json.loads((root / 'effect-ref.json').read_text())
checkpoint = json.loads((root / 'model-approval-checkpoint.json').read_text())
db = root / 'rce-infer-rate-limit-pure-local' / 'state' / 'client.sqlite3'
assert db.is_file()
reference = ref['runDefinitionCid']
subject = checkpoint.get('subject', {})
facts = {'refMatchesCheckpointDefinition': reference is not None and reference == subject.get('runDefinitionCid'),
         'mockCompletedCalls': 0}
calls = root / 'model-calls.jsonl'
if calls.exists():
    facts['mockCompletedCalls'] = sum(bool(line.strip()) for line in calls.read_text().splitlines())
with sqlite3.connect(db.as_uri()+'?mode=ro', uri=True) as connection:
    observed = {}
    for namespace, count in connection.execute('SELECT namespace,count(*) FROM actql_records GROUP BY namespace'):
        if namespace in {'client_runs', 'client_submitted_intents', 'client_model_call_scopes',
                         'client_model_call_originals', 'client_model_call_settlements',
                         'client_model_call_ordinals', 'model_evidence_custody'} or namespace.startswith('client_run_'):
            observed[namespace] = count
    facts['records'] = observed
    facts['selectedModel'] = {}
    for namespace in ['client_model_call_originals', 'client_model_call_settlements']:
        rows = connection.execute(
            "SELECT CAST(body AS TEXT) FROM actql_records "
            "WHERE namespace=? AND json_extract(CAST(body AS TEXT), '$.run_definition_cid')=?",
            (namespace, reference)).fetchall()
        selected = [json.loads(row) for row, in rows]
        facts['selectedModel'][namespace] = {'count': len(rows), 'slot': [row['slot'] for row in selected]}
        if namespace == 'client_model_call_settlements':
            facts['selectedModel'][namespace]['evidenceCounts'] = [len(row.get('evidence', ())) for row in selected]
            facts['selectedModel'][namespace]['settlementTimesPresent'] = ['settled_at' in row for row in selected]
    terminal_attempt = None
    def observe(value):
        if not isinstance(value, dict):
            return {}
        closed = {}
        for key in ('status', 'phase', 'physical_stop', 'stop_observation', 'revision',
                    'generation', 'run_state_revision', 'physical_start_claimed', 'dispatch_reserved',
                    'physical_close_confirmed', 'result_available'):
            field = value.get(key)
            if type(field) in (bool, int) or field in ('queued', 'waiting_checkpoint', 'resuming', 'failed',
                    'needs_reconciliation', 'confirmed', 'unknown', 'succeeded', 'cancelled', 'ready', 'held'):
                closed[key] = field
        if isinstance(value.get('terminal_error'), dict):
            code = value['terminal_error'].get('code')
            if isinstance(code, str) and code.startswith('ACTQL_E_') and code.replace('_','').isalnum():
                closed['terminal_error'] = code
        if 'run_id' in value:
            closed['matchesCheckpointRun'] = value['run_id'] == subject.get('runId')
        for key in ('run_state_original', 'state', 'run_state_key', 'run_state_observation', 'model_failure', 'checkpoint',
                    'cancellation_head', 'result_publication', 'manifest', 'model_failure_raw_cid',
                    'model_failure_attempt_cid', 'verified_wire', 'resume_intent', 'resolution_cid'):
            if key in value:
                field = value[key]
                nested = observe(field)
                if isinstance(field, str) and field.startswith('{'):
                    nested = observe(json.loads(field))
                closed[key] = {'present': field is not None, **nested}
        return closed
    for namespace in ('client_runs', 'client_submitted_intents'):
        facts[namespace] = []
        for revision, raw in connection.execute(
                "SELECT revision, CAST(body AS TEXT) FROM actql_records WHERE namespace=?", (namespace,)):
            value = json.loads(raw)
            facts[namespace].append({'rowRevision': revision, 'observed': observe(value)})
            if namespace == 'client_submitted_intents' and isinstance(value.get('run_state_original'), str):
                terminal_value = json.loads(value['run_state_original'])
                assert terminal_value['run_definition_cid'] == reference
                terminal_attempt = terminal_value.get('model_failure_attempt_cid')
    if terminal_attempt is not None:
        facts['terminalAttemptMatchesSaved'] = dict(connection.execute(
            "SELECT namespace, count(*) FROM actql_records WHERE record_key=? "
            "AND namespace IN ('client_model_call_originals', 'client_model_call_settlements') GROUP BY namespace",
            (terminal_attempt,)).fetchall())
print(json.dumps(facts, indent=2))
