"""Independent wire fixtures shared by both facades. No execution simulation."""
from copy import deepcopy

AUTHORITY = 'sha256:' + 'a' * 64
RUN_REF = {'namespaceId': 'python-fixture', 'authorityScopeCid': AUTHORITY, 'runDefinitionCid': 'sha256:' + 'd' * 64}
EPOCH = {'version': 'actql-submission-epoch/0.1', 'authorityScopeCid': AUTHORITY,
         'epochNonce': 'b' * 64, 'notBefore': 1800000000000, 'expiresAt': 1800000001000, 'authenticator': 'c' * 64}
PROFILE = {'version': 'actql-client-host/0.1', 'mode': 'remote', 'owner': 'remote', 'durability': 'durable',
           'scopeRef': 'python-fixture', 'submissionEpoch': EPOCH, 'capabilities': [], 'limits': {
               'maxReadWireBytes': 4096, 'maxRowWireBytes': 1024, 'maxRowRetainedValueBytes': 2048,
               'maxRetainedValueBytes': 4096, 'maxRows': 100, 'maxBatchRows': 10, 'maxBatchRetainedValueBytes': 2048}}
ADMISSION = {'ref': RUN_REF, 'durability': 'durable', 'revision': 0}
STATIC_EXPLANATION = {
    'version': 'actql-static-explanation/0.1',
    'plan': {'version': 'actql-plan-view/0.1'},
    'facts': {'version': 'actql-explanation-facts/0.1'},
    'context': {},
}
RUN_EXPLANATION = {
    'version': 'actql-run-explanation-view/0.1',
    'run_ref': RUN_REF,
    'explanation': {'state': 'not_projected', 'reason': 'not_retained'},
    'plan_view': STATIC_EXPLANATION['plan'],
    'execution_attempts': [{
        'task': 0, 'attempt': 0, 'strategy_revision': 1, 'site': 'local',
        'logical_step_ids': [], 'candidates': [], 'quantities': [],
    }],
}
RUN_CHECKPOINT = {
    'checkpointId': 'review',
    'checkpointCid': 'sha256:' + 'e' * 64,
    'kind': 'effect_set',
    'phase': 'commit',
    'subject': {'kind': 'run_unit', 'runId': 'run-a', 'runDefinitionCid': RUN_REF['runDefinitionCid']},
    'requiredArtifact': {'type': 'effect_set_preview', 'cid': 'sha256:' + 'f' * 64},
    'reviewProjectionCid': 'sha256:' + 'a' * 64,
    'requirements': ['effect_scope_approved'],
    'createdAt': '2026-09-26T00:00:00.000Z',
    'expiresAt': '2026-09-27T00:00:00.000Z',
    'humanSummary': 'Stored Effect preview',
}
REVISION = 'rev:' + '1' * 64
SELECTED = {'mode': 'remote', 'owner': 'remote', 'durability': 'durable', 'consentRefs': [], 'runners': []}


def check_report(*, kind='text', byte_length=10, pointer='', start=0, end=4):
    location = ({'kind': 'text', 'document_id': 'source', 'revision': REVISION, 'precision': 'exact', 'start_byte': start, 'end_byte': end}
                if kind == 'text' else {'kind': 'structured', 'document_id': 'program', 'revision': REVISION, 'pointer': pointer})
    return {'version': 'actql-check-outcome/0.1',
            'reason_schema_cid': 'sha256:9dcec51989b05b2bee26426b1fdb1764a48318eed93c30a0860c45d8e7f2c50d',
            'outcome_schema_cid': 'sha256:001cd283c2d900a46d390b5daccc129eff52b64478b33b8bf3ba4eaf1d919ee7',
            'outcome': 'completed', 'report': {'context_ref': 'ctx:independent-python', 'scope': {'kind': 'bound_input'},
                'verdict': 'invalid', 'runnable': {'verdict': 'no', 'reasons': [{'code': 'query_lexical_invalid' if kind == 'text' else 'program_structure_invalid'}]}, 'inputs': [{'document_id': location['document_id'], 'revision': REVISION,
                    'kind': location['kind'], 'byte_length': byte_length}],
                'reasons': [{'code': 'query_lexical_invalid' if kind == 'text' else 'program_structure_invalid',
                             'facts': {'issue': 'unexpected_token' if kind == 'text' else 'wrong_type'}, 'location': location}],
                'requirements': [], 'coverage': {'limits': [], 'unresolved': []}}}


def reference(nonce='original'):
    return {'epoch': deepcopy(EPOCH), 'nonce': nonce}


def ready(request):
    return {'kind': 'recorded', 'attemptRef': request['attemptRef'], 'outcome': {
        'kind': 'ready', 'submissionRef': request['submissionRef'], 'intentCid': request['intentCid'], 'admission': deepcopy(ADMISSION)}}
