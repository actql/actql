"""Retain structural SQLite replay positions from the staged ordinary release wheel."""
import argparse
import ast
from base64 import urlsafe_b64encode
from collections import Counter, defaultdict
from contextlib import ExitStack, closing, contextmanager
from hashlib import sha256
from itertools import chain
import json
import os
from pathlib import Path
import re
import resource
import runpy
import shutil
import sqlite3
import stat
import subprocess
import sys
import threading
import time
import zlib
from tempfile import TemporaryDirectory
from types import MappingProxyType

from importlib import util
from importlib.metadata import version

scripts = Path(__file__).resolve().parent
if not sys.flags.isolated or sys.flags.optimize or not sys.dont_write_bytecode:
    raise ValueError('Run original SQLite owner diagnostics with the staged isolated Python -I -B')
sys.path.insert(0, str(scripts))
from python_sqlite_owner_installation import check_unchanged, stage_sdk, verify_installation
import python_sqlite_owner_capture as capture
from benchmark_python_sqlite_status import EPOCH_KEY, namespace_prefix

operation = 'warm-select'
casebook = json.loads((scripts/'fixtures/python-ordinary-operation-cases.json').read_bytes())
fresh_operations = (operation, *casebook['queries'])
expected = casebook['seed']['expected']
result_name = casebook['resultName']
sealed = json.dumps(expected, separators=(',', ':'), ensure_ascii=False).encode()
status_sample_clock = 'python.perf_counter_ns'
release_sqlite_sample_count = 100
result_terminal_marker = b'\x1e'
status_sample_counts = {'diagnostic': 3, 'release-control': release_sqlite_sample_count}
result_host_boundaries = ('before-carrier', 'before-first-commit', 'before-terminal-commit', 'after-carrier-close')


def digest(raw):
    return sha256(raw).hexdigest()


def encode_public_mapping(value):
    if type(value) is not MappingProxyType:
        raise TypeError(f'Unexpected public receipt value {type(value).__name__}')
    return dict(value)


def encode_owner_replay(report, operation):
    compact = operation == 'warm-result' or report.get('purpose') == 'release-population'
    body = (json.dumps(report, default=encode_public_mapping, indent=None if compact else 2,
                       separators=(',', ':') if compact else None) + '\n').encode('utf-8')
    require(len(body) <= 4 * 1024**2, 'SQLite owner replay exceeds the bounded RC artifact')
    return body


def pack_fresh_read_groups(groups, wire):
    expanded = wire(groups)
    require(0 < len(expanded) <= 512 * 1024, 'Unbounded original SQLite fresh read groups')
    compressed = zlib.compress(expanded, level=6, wbits=-15)
    require(0 < len(compressed) <= 32 * 1024, 'Unbounded packed SQLite fresh read groups')
    return dict(encoding='deflate-raw/base64url', bytes=len(expanded), sha256=digest(expanded),
                body=urlsafe_b64encode(compressed).rstrip(b'=').decode('ascii'))


def require(condition,message):
    if not condition:
        raise ValueError(message)


def no_hooks():
    require(all(hook is None for hook in (sys.getprofile(),sys.gettrace(),threading.getprofile(),threading.gettrace())),
            'Original structural public operation requires no runtime hooks')


def admit(staging, projected, *, result_precommit=False, publication_commit=False):
    no_hooks()
    paths, pins, verified, _ = verify_installation(staging)
    manifest, cohort, _ = verified
    project = {'actql_sdk/_local_storage_physical.py': lambda raw: capture.stage_physical_owner(raw, extended=True),
               'actql_sdk/_local_files.py': capture.stage_file_owner,
               'actql_sdk/_local_host_files.py': capture.stage_host_file_owner,
               'actql_sdk/_local_sdk_response.py': capture.stage_result_transport,
               'actql_sdk/_reader.py': capture.stage_result_reader}
    if result_precommit:
        project['actql_sdk/_local_sdk_delivery_storage.py'] = capture.stage_result_precommit_owner
    if publication_commit:
        project['actql_sdk/_local_host_binding.py'] = capture.stage_publication_commit_owner
    owners = stage_sdk(verified, paths['manifest'], projected, project)
    sys.path.insert(0, str(projected))
    installed = Path(sys.prefix)
    require(Path(util.find_spec('actql_sdk').origin).parent == projected/'actql_sdk' and
            Path(util.find_spec('actql').origin).is_relative_to(installed) and
            Path(util.find_spec('actql_local_runtime').origin).is_relative_to(installed),
            'Projected owners, facade or runtime escaped the selected ordinary install')
    stage_bytes = json.dumps({'originalEvidence': pins, 'projectedOwners': owners},
                             sort_keys=True,separators=(',', ':')).encode()
    facts = dict(source=manifest['source_sha'], platform=manifest['platform'], cohortSha256=cohort,
                 moduleSha256=manifest['module_sha256'], imageSha256=manifest['image_sha256'],
                 stageSha256=digest(stage_bytes))
    return facts, paths, pins, verified


def run_public(client, fixture, wire):
    options = dict(fixture['options'])
    if 'parameterDeclarations' in options:
        options['parameter_declarations'] = options.pop('parameterDeclarations')
    query = client.sql(fixture['text'], result=fixture['resultName'], **options)
    result = wire(query.all())
    require(query.execution is not None and result == wire(fixture['expected']),
            'Original public result differs from the selected SQL fixture')
    return dict(run=dict(query.execution.ref), rowsSha256=digest(result))


def physical_program(timeline, published):
    selected = (published.stat().st_dev, published.stat().st_ino)
    parent = published.parent.stat()
    result_root = (parent.st_dev, parent.st_ino)
    file_events = (event[1:] for event in timeline if event[0] == 'file')
    handoffs = [tuple(map(tuple, detail['roots'])) for identity, action, detail in file_events
                if tuple(identity)==selected and action=='link' and detail['site']=='advance_adoption']
    require(len(handoffs)==1 and handoffs[0][1]==result_root and handoffs[0][0]!=result_root,
            'Original cross-directory payload transfer is missing')
    roles = {result_root:'results', handoffs[0][0]:'allocation'}
    selected_events, program, sink, precommit, publication_authority = [], [], [], [], []
    inventory_boundaries = set()
    authority_boundaries = set()
    current = defaultdict(Counter)
    prewrite_current = defaultdict(Counter)
    commits = 0
    selected_write = staged_write = False
    publisher_boundary = None
    delivery_boundaries = []
    post_commit_boundary = None
    carrier_closed = False
    for family, physical, action, *rest in timeline:
        if family=='sqlite':
            group, event = physical, action
            if event == ['begin']:
                selected_write, staged_write = bool(group), False
            if not group:
                inventory_boundaries.add(len(program))
                continue
            if event==['commit']:
                commits += 1
                selected_write = False
                post_commit_boundary = None
            elif event != ['begin']:
                staged_write = True
            program.append(event)
            continue
        if family=='owned-read':
            program.append(action)
            continue
        # Host file checks and other events recorded separately still interrupt
        # the original SQLite cursor. Record their position in the replay tape.
        inventory_boundaries.add(len(program))
        if family in ('result-precommit', 'publication-authority', 'result-sink'):
            authority_boundaries.add(len(program))
        if family == 'current-file':
            current[commits, action][physical] += 1
            if post_commit_boundary is not None and action == 'write':
                post_commit_boundary['afterFiles'][physical] += 1
            if action == 'write' and selected_write and not staged_write:
                prewrite_current[str(commits)][physical] += 1
            continue
        if family == 'result-sink':
            sink.append(dict(kind=physical, afterCommits=commits, afterCarrierClose=carrier_closed, **action))
            continue
        if family == 'result-precommit':
            origin, = rest
            precommit.append(dict(phase=physical, priorCommits=commits, preparedWrites=action, origin=origin))
            require(post_commit_boundary is None, 'Fresh SQLite selected more than one validation per write')
            post_commit_boundary = dict(index=len(program), afterFiles=Counter())
            delivery_boundaries.append(post_commit_boundary)
            continue
        if family == 'publication-authority':
            require(publisher_boundary is None, 'Fresh SQLite publisher authorized twice')
            publisher_boundary = dict(index=len(program), afterFiles=Counter())
            post_commit_boundary = publisher_boundary
            publication_authority.append(dict(priorCommits=commits, preparedWrites=physical, fact=action))
            continue
        require(family=='file', 'Foreign original owner tape family')
        physical = tuple(physical)
        if physical!=selected and physical not in roles:
            continue
        detail, = rest
        if physical == selected and action == 'close' and detail['site'] == 'close_original':
            require(not carrier_closed, 'Fresh Run closed its original Result reader twice')
            carrier_closed = True
        observation = {'action':action,'afterCommits':commits,'owner':'payload' if physical==selected else 'directory',
                       **{key:value for key,value in detail.items() if key not in ('descriptor','roots')}}
        if physical in roles:
            observation['directory']=roles[physical]
        if 'roots' in detail:
            observation['roots']=[roles[tuple(root)] for root in detail['roots']]
        selected_events.append(observation)
        program.append(['file',observation])
    checks = [dict(afterCommits=commits, transactionScope=scope, source=counts['source'], state=counts['state'])
              for (commits, scope), counts in current.items()]
    return (program, selected_events, checks, sink, precommit, publication_authority,
            sorted(inventory_boundaries), sorted(authority_boundaries),
            {group: dict(counts) for group, counts in prewrite_current.items()}, publisher_boundary, delivery_boundaries)


def summarize_original_reads(reads):
    counts=defaultdict(lambda: {'calls':0,'bodyBytes':0,'bodyReads':0})
    for read in reads:
        namespaces=tuple(sorted({key['role'] for key in read['keys']}))
        returned=read.get('returnKey')
        result_role=returned['role'] if returned is not None else None
        facts=counts[read['kind'],read['transactionScope'],read['afterCommits'],namespaces,result_role]
        facts['calls']+=1
        facts['bodyBytes']+=read['bodyBytes']
        if read['bodyMaterialized']:
            facts['bodyReads']+=1
    return [dict(kind=kind,transactionScope=scope,afterCommits=commits,requestedRoles=roles,returnedRole=returned,**facts)
            for (kind,scope,commits,roles,returned),facts in sorted(counts.items(),key=lambda item:str(item[0]))]


def sqlite_conditions(connection, stage):
    # The original installed Local storage file is byte-verified by admit().
    # Read the exact immutable sqlite3.connect call selected by this source.
    import benchmark_python_sqlite_status as settings
    from actql_sdk import _local_storage_physical as owner
    module=ast.parse((stage/'actql_sdk/_local_storage.py').read_bytes())
    options, = (tuple((keyword.arg,ast.unparse(keyword.value)) for keyword in call.keywords)
                for call in ast.walk(module) if isinstance(call,ast.Call) and ast.unparse(call.func)=='sqlite3.connect')
    require(options == (('isolation_level','None'),('timeout','1.0'),('check_same_thread','False'),
                        ('factory','_TrackedSQLiteConnection'),('cached_statements','_SQLITE_STATEMENT_CACHE'),
                        ('uri','retained is not None'),(None,'transaction_mode')),
            'Original installed SQLite open options changed')
    return dict(settings=settings.read_settings(connection),connectionConditions=settings.original_connection_conditions(
        connection,(),dict(isolation_level=None,timeout=1.0,check_same_thread=False,
                           cached_statements=owner._SQLITE_STATEMENT_CACHE,autocommit=sqlite3.LEGACY_TRANSACTION_CONTROL)))


def closed_ack_evidence(state, database, references, counts, verify, expected_rows=None, *, current_authority=None,
                        request_fixtures=None):
    """Require exact original Run and delivery custody after first close."""
    journals = [Path(str(database)+suffix) for suffix in ('-wal','-shm','-journal')]
    original = digest(database.read_bytes())
    require(not any(path.exists() for path in journals), 'Expected original closed SQLite Store')
    require(len(references)==len(counts) and len({ref['runDefinitionCid'] for ref in references})==len(references),
            'Expected distinct original public Runs')
    require(current_authority is None or all(ref['authorityScopeCid'] == current_authority['authorityScopeCid']
                                             for ref in references), 'Result authority must bind every original Run scope')
    roles = ('client_runs','client_run_reference_index','client_submitted_intents')
    delivery_roles = ('client_local_read_evidence','delivery_attempt','delivery_record_head')
    result = []
    with closing(sqlite3.connect(database.as_uri()+'?mode=ro&immutable=1',uri=True)) as store:
        run_rows = verify['selected_run_rows'](store,roles,len(references),total_byte_limit=16 * 1024**2)
        require(all(len(rows)==len(references) for rows in run_rows.values()), 'Physical public Run population differs')
        by_definition = {json.loads(json.loads(row[2])['run_definition'])['run_definition_cid']:row
                         for row in run_rows['client_runs']}
        require(set(by_definition)=={ref['runDefinitionCid'] for ref in references}, 'Foreign Run in control Store')
        locators = {row[0]:row for row in run_rows['client_run_reference_index']}
        submissions = {row[0]:row for row in run_rows['client_submitted_intents']}
        delivery = verify['selected_run_rows'](store,delivery_roles,sum(counts),total_byte_limit=16 * 1024**2)
        require(all(len(rows)==sum(counts) for rows in delivery.values()), 'Terminal ACK population differs')
        by_run = verify['priority_delivery_groups'](delivery,references)
        rows = [expected] * len(references) if expected_rows is None else expected_rows
        fixtures = [None] * len(references) if request_fixtures is None else request_fixtures
        for ref, count, result_rows, fixture in zip(references,counts,rows,fixtures,strict=True):
            definition = ref['runDefinitionCid']
            original_delivery = by_run[definition]
            require(all(len(rows)==count for rows in original_delivery.values()),
                    'Foreign or incomplete terminal ACK for original Run')
            run_row = by_definition[definition]
            lineage = verify['priority_lineage'](ref,run_row,locators,submissions)
            authority = (None if current_authority is None else
                         verify['retained_result_authority'](run_row[2], ref, current_authority))
            attempts, carrier = verify['retained_delivery_attempts'](
                state, store, original_delivery, ref, expected_rows=result_rows, authority=authority)
            require(len(attempts)==count and carrier['physicalBytes']==len(verify['wire'](result_rows)),
                    'Sealed public payload or terminal ACK differs')
            item = dict(ref=ref,lineage=lineage,attempts=attempts,carrier=carrier)
            if fixture is not None:
                run = json.loads(run_row[2])
                submission = json.loads(submissions[lineage['submission']['key']][2])
                request = fresh_request_construction(fixture, ref['authorityScopeCid'], run, submission)
                _, binding = verify['retained_publication_contract'](store, carrier['bindingCid'], 'durable_result_binding_cid')
                require(binding['result_definition_cid'] == fresh_request_cid(dict(
                            program_definition_cid=request['checkedProgramDefinitionCid'], result_name=fixture['resultName'],
                            version='actql-result-definition/0.1')),
                        'Fresh SQLite checked Program differs from the original published named Result')
                item['requestConstruction'] = request
            if authority is not None:
                item['authority'] = authority
                current_rows, origin = result_current_authority_rows(store, ref, lineage, carrier, authority, verify)
                item.update(currentAuthorityRows=current_rows, storedPublication=origin)
            result.append(item)
    require(digest(database.read_bytes())==original and not any(path.exists() for path in journals),
            'Readback changed the closed original SQLite Store')
    attempt_ids = {attempt['attemptCid'] for row in result for attempt in row['attempts']}
    require(len(attempt_ids)==sum(counts), 'Repeated terminal ACK for distinct public deliveries')
    return { 'databaseSha256':original, 'originals':result, 'terminalAcknowledgements':len(attempt_ids) }


def fresh_request_wire(value):
    # These preimages use the closed SQL casebook, integer milliseconds and checked CIDs.
    return json.dumps(value, sort_keys=True, separators=(',', ':'), ensure_ascii=False).encode('utf-8')


def fresh_request_cid(value):
    return 'sha256:' + digest(fresh_request_wire(value))


def fresh_request_construction(fixture, authority, run, submission):
    request_wire = run['request'].encode('utf-8')
    checked = json.loads(request_wire)
    reference = json.loads(submission['reference'])
    epoch = reference['epoch']
    expires, issued = epoch['expiresAt'], epoch['notBefore']
    require(epoch['authorityScopeCid'] == authority and epoch['version'] == 'actql-submission-epoch/0.1'
            and type(issued) is type(expires) is int and 0 <= issued < expires <= 2**53-1,
            'Fresh SQLite request changed the original Submission epoch')
    epoch_cid = fresh_request_cid(dict(authority_scope_cid=authority, epoch_nonce=epoch['epochNonce'],
        expires_at=expires, not_before=issued, version=epoch['version']))
    caller = fresh_request_cid(dict(caller_nonce=reference['nonce'], epoch_cid=epoch_cid,
                                   version='actql-submission-identity/0.1'))
    options = fixture['options']
    require(set(options) <= {'parameterDeclarations', 'parameters'}, 'Unsupported original SQL request options')
    sql_input = {'format': 'sql', 'text': fixture['text']}
    if 'parameterDeclarations' in options:
        sql_input['parameterDeclarations'] = options['parameterDeclarations']
    intent = dict(input=sql_input, kind='aql', parameters=options.get('parameters'), readOnly=True)
    intent_wire = fresh_request_wire(intent)
    require(intent_wire == submission['intent'].encode('utf-8'),
            'Fresh SQLite request changed the original submitted SQL or Parameters')
    program = checked['program_definition_cid']  # Selected by the original checked Run, not a SQLite compiler output.
    require(len(program) == 71 and program.startswith('sha256:') and set(program[7:]) <= set('0123456789abcdef'),
            'Fresh SQLite request lost the original checked Program definition')
    parameters = fresh_request_cid(dict(values=intent['parameters'] or {}, version='actql-parameter-values/0.1'))
    input_intent = fresh_request_cid(dict(selection='none', version='actql-caller-input-intent/0.1'))
    scope = fresh_request_cid(dict(authority_scope_cid=authority, caller_request_id=caller,
                                  version='actql-logical-request/0.1'))
    fingerprint = fresh_request_cid(dict(caller_input_intent_cid=input_intent, parameter_values_cid=parameters,
                                         program_definition_cid=program, version='actql-logical-request-intent/0.1'))
    reconstructed = fresh_request_wire(dict(authority_scope_cid=authority, caller_input_intent_cid=input_intent,
        caller_request_id=caller, intent_fingerprint_cid=fingerprint, logical_request_scope_cid=scope,
        parameter_values_cid=parameters, program_definition_cid=program))
    require(reconstructed == request_wire, 'Fresh SQLite reconstructed Request differs from the original checked Run')
    return dict(callerRequestId=caller, scopeCid=scope, checkedProgramDefinitionCid=program,
                requestSha256=digest(reconstructed), submissionIntentSha256=digest(intent_wire))


def open_replay_owner(connection, owner_module, retained_limits, ordinary_catalog):
    connection._qualify_encoding()
    replay_owner = owner_module._SQLiteByteDatabase(connection, retained_limits=retained_limits)
    replay_owner.begin_read()
    replay_owner._journal_schema()
    replay_owner.require_usage_mode(retained_limits is not None)
    replay_owner.finish_read()
    replay_owner._ordinary_catalog = ordinary_catalog
    return replay_owner


def replay_status_reads(owner, timeline):
    scope = 'outside'
    calls = Counter()
    transactions = 0
    for family, _, event, *_ in timeline:
        require(family == 'owned-read', 'Status replay selected a non-read operation')
        kind, *operands = event
        if kind == 'begin-read' and scope == 'outside' and not operands:
            owner.begin_read()
            scope = 'read'
            transactions += 1
        elif kind == 'end-read' and scope == 'read' and not operands:
            owner.finish_read()
            scope = 'outside'
        elif kind == 'owned-read':
            capture.replay_owned_read(owner, capture.validate_owned_read(operands, scope))
            calls[scope] += 1
        else:
            raise ValueError('Foreign status read or SQLite transaction order')
    require(scope == 'outside' and not owner._connection.in_transaction and transactions > 0 and calls['read'] > 0,
            'Status replay did not close its original read transactions')
    return dict(ownedReadCallsByScope=dict(calls), ownedReadTransactions=transactions)


def metadata_fence_members_match(members, fences):
    observed = {name: dict(generation=str(revision), length=len(body), sha256=digest(body))
                for name, revision, body in members}
    return len(observed) == len(members) and observed == fences


def status_inventory_bindings_match(binding, members, fences, status):
    lower, upper, rows, _ = binding
    return (members is not None and upper == status.namespace_upper(lower)
            and tuple(key for key, _, _ in rows) == tuple(members)
            and all(fences[key]['generation'] == '0' and len(body) == fences[key]['length']
                    and digest(body) == fences[key]['sha256'] and len(body) <= limit
                    for key, body, limit in rows))


def require_installation_fence_observation(arguments, proof, fences, status):
    members, limit, adoption_bounds, settings_bounds, settings_count = arguments
    adoption, settings = status.ADOPTION_PREFIX, status.SETTINGS_PREFIX
    inventory = status.current_inventory(fences)
    require(metadata_fence_members_match(members, fences)
            and all(len(body) <= limit for _, _, body in members)
            and adoption_bounds == (adoption, status.namespace_upper(adoption))
            and settings_bounds == (settings, status.namespace_upper(settings))
            and settings_count == len(inventory[settings])
            and proof == capture._physical_read_digest((None, True)),
            'SQLite installation fence did not prove the original metadata and complete namespaces')


def select_needed_status_reads(timeline, target_keys, task_keys, fences, status):
    selected = {}
    targets = {key: role for role, key in (target_keys | task_keys).items()}
    member_keys = status.current_inventory(fences)
    expected_inventory = {}
    for prefix, keys in member_keys.items():
        for lower, upper_member in zip((prefix, *keys), (*keys, None), strict=True):
            expected_inventory[lower] = (status.namespace_upper(prefix), upper_member)
    for _, _, event, *_ in timeline:
        kind, *operands = event
        if kind != 'owned-read':
            continue  # Full replay independently proves the original transaction boundaries.
        scope, method, args, options, proof = capture.validate_owned_read(operands, operands[0])
        if scope == 'outside':
            require(method == 'read_row' and args[0] == status.EPOCH_KEY,
                    'Foreign SQLite read outside the completed status snapshot')
            continue  # The same epoch row must also be confirmed in the owned snapshot.
        require(scope == 'read', 'Needed SQLite status control cannot select a write scope')
        key = args[0]
        if method == 'observe_installation_fences':
            require_installation_fence_observation(args, proof, fences, status)
            identity = ('installation-fences', None)
        elif method == 'exact_installation_inventory':
            prefixes = {binding[0] for binding in args}
            require(prefixes == member_keys.keys() and all(
                    status_inventory_bindings_match(binding, member_keys[binding[0]], fences, status)
                    for binding in args) and proof == capture._physical_read_digest(None),
                    'SQLite installation inventory differs from the original bounded Host namespaces')
            identity = ('installation-inventory', None)
        elif method == 'exact_ordered_inventory':
            require(status_inventory_bindings_match(args, member_keys.get(key), fences, status)
                    and proof == capture._physical_read_digest(None),
                    'SQLite ordered inventory differs from the original bounded Host namespace')
            role = 'adoption-inventory' if key == status.ADOPTION_PREFIX else 'settings-inventory'
            identity = (role, key)
        elif method == 'first_metadata_fence_difference':
            require(metadata_fence_members_match(key, fences),
                    'Physical SQLite metadata check differs from the original Host fences')
            identity = ('metadata-batch', None)
        elif method == 'read_row' and key in fences:
            identity = ('metadata-point', key)
        elif method == 'read_row' and key in targets:
            identity = ('target', key)
        elif method == 'scan_range' and options['exact'] and key in targets and args[1] == status.namespace_upper(key):
            identity = ('target', key)
        elif (method == 'scan_range' and not options['exact'] and key in expected_inventory
                and args[1] == expected_inventory[key][0]
                and options['inclusive'] == key.endswith(':') and (key.endswith(':') or key in fences)):
            identity = ('inventory', key)
        else:
            raise ValueError(f'Unclassified original SQLite status read ({method})')
        selected.setdefault(identity, (scope, method, tuple(args), options, proof))
    present = {key for role, key in selected if role == 'target'}
    require(present == set(targets), 'Original SQLite status did not supply every required target')
    if ('installation-fences', None) in selected:
        return [(identity, operands) for identity, operands in selected.items()
                if identity[0] in ('target', 'installation-fences')], expected_inventory

    points = {key for role, key in selected if role == 'metadata-point'}
    batched = ('metadata-batch', None) in selected
    require(batched or points == set(fences), 'Original SQLite status did not supply every metadata fence')
    calls = {key for role, key in selected if role == 'inventory'}
    ordered = {key for role, key in selected if role in ('adoption-inventory', 'settings-inventory')}
    combined = ('installation-inventory', None) in selected
    require(combined or all(prefix in ordered or calls.issuperset((prefix, *keys))
                            for prefix, keys in member_keys.items()),
            'Original SQLite status did not supply every required inventory read')
    needed = []
    for identity, operands in selected.items():
        role, key = identity
        if role == 'metadata-point' and batched:
            continue
        if role == 'inventory' and (combined or any(key.startswith(prefix) for prefix in ordered)):
            continue
        if role in ('adoption-inventory', 'settings-inventory') and combined:
            continue
        needed.append((identity, operands))
    return needed, expected_inventory


def observe_needed_status(owner, selected, inventory, target_keys, task_keys, fences, reference, status,
                          *, read=capture.replay_owned_read, expected_fence_rows=None, current=None):
    def bound_body(key, row):
        if row is None:
            return None
        if len(row) == 4:
            row = (key, *row)
        require(len(row) == 5 and row[0] == key and type(row[1]) is int and row[1] >= 0
                and type(row[2]) is bytes and row[3] == 'blob' and len(row[2]) == row[4],
                'SQLite status read did not yield a bounded original row')
        return row

    def check_fence(key, row):
        original = fences[key]
        bounded = bound_body(key, row)
        require(bounded is not None and str(bounded[1]) == original['generation'] and
                bounded[4] == original['length'] and (
                    digest(bounded[2]) == original['sha256'] if expected_fence_rows is None else
                    bounded[2] == expected_fence_rows[key]),
                'SQLite status metadata or inventory changed')

    originals = {}
    counts = Counter()
    owner.begin_read()
    try:
        run_read = current() if current is not None else None
        for (role, key), operands in selected:
            value = read(owner, operands)
            counts[role] += 1
            if role == 'target':
                originals[key] = bound_body(key, value)
            elif role == 'installation-fences':
                require(value == (None, True), 'SQLite status did not confirm complete installation fences')
            elif role in ('metadata-batch', 'installation-inventory', 'adoption-inventory', 'settings-inventory'):
                require(value is None, 'SQLite status metadata or inventory differs from the original')
            elif role == 'metadata-point':
                check_fence(key, value)
            else:
                _, expected = inventory[key]
                if expected is None:
                    require(value is None, 'SQLite status inventory has a foreign row')
                else:
                    check_fence(expected, value)
        rows = (originals[target_keys[role]] for role in status.STATUS_ROLES)
        submission, run, definition = status.check_status_original_rows(*rows, reference)
        require('cancellation_head' in run and run['cancellation_head'] is None,
                'Read-only status control requires the exact original empty cancellation head')
        status.check_original_task_materials((originals[key] for key in task_keys.values()), run['task_materials_cid'])
        result, revision = status.materialize_checked_status(submission, definition, reference)
    finally:
        owner.finish_read()
    return result, revision, counts, run_read


def capture_status(projected, workspace, facts, *, sample_matched=False, release_control=False):
    from actql import Client
    from actql_sdk import _local_storage_physical as owner_module
    import benchmark_python_sqlite_status as status

    collector = runpy.run_path(str(scripts/'collect-python-sqlite-controls.py'))
    verify = runpy.run_path(str(scripts/'benchmark-ordinary-processes.py'))
    replay = runpy.run_path(str(scripts/'benchmark-python-sqlite-fresh-run.py'))
    fixture = verify['python_operation_case']('warm-status')
    state = workspace/'state'
    snapshot = workspace/'status-replay.sqlite3'
    positions = []
    with Client.open(state_dir=state) as client:
        installation, connection, database = collector['ordinary_storage'](client, state)
        original_owner = installation._store._physical
        require(Path(owner_module.__file__).is_relative_to(projected) and
                owner_module._TrackedSQLiteConnection._actql_structural_capture is capture and
                type(original_owner) is owner_module._SQLiteByteDatabase and
                original_owner._connection is connection and original_owner._ordinary_catalog is True,
                'Expected the exact staged ordinary SQLite ByteDatabase')
        execution = collector['completed_seed'](client, verify['python_operation_case'](operation))
        reference = dict(execution.ref)
        seed_status = execution.status()
        require({'status': seed_status.status} == fixture['expected'] and type(seed_status.revision) is int and
                0 <= seed_status.revision <= 2**53 - 1, 'Expected the original completed public status')
        conditions = sqlite_conditions(connection, projected)
        fences = status.current_fence_metadata(connection, installation.binding)
        file_custody = host_file_custody(installation.binding, status) if sample_matched else None
        scope = None
        if sample_matched:
            scope, _ = observed_authority_scope(installation.binding, reference)
        target_rows = status.select_status_originals(connection, reference)
        target_keys = {role: key for role, (key, _) in target_rows.items()}
        task_keys = status.task_slot_keys(target_rows)
        before = replay['durable_state_digest'](connection)
        with closing(sqlite3.connect(snapshot)) as saved:
            connection.backup(saved)
        for _ in range(2):
            timeline, reads = [], []
            changes = connection.total_changes
            with capture.read_statements(connection) as statements, capture.write_groups(
                    connection, timeline, reads=reads, replay_reads=True, read_only=True,
                    current_binding=installation.binding) as (groups, current):
                observed = execution.status()
            current_files, file_identities = current
            require(not groups and connection.total_changes == changes and
                    replay['durable_state_digest'](connection) == before and dict(execution.ref) == reference and
                    observed.status == seed_status.status and observed.revision == seed_status.revision,
                    'Public status changed its original Run or durable SQLite state')
            read_tape = [event for event in timeline if event[0] == 'owned-read']
            files = [event for event in timeline if event[0] == 'file']
            current_checks = sum(group['observations'] for group in current_files['groups'].values())
            require(len(read_tape) + len(files) + current_checks == len(timeline) and
                    all(event[2] == 'pread' for event in files),
                    'Read-only public status selected a write or foreign tape event')
            status.bind_current_file_reads(current_files, file_identities, files)
            if file_custody is not None:
                require(host_file_custody(installation.binding, status) == file_custody
                        and current_files['bodyReadCalls'] == current_files['bodyReadBytes'] == 0,
                        'Original status Host files changed or required a body read')
            positions.append((read_tape, reads, statements.facts(), files, current_files))
    collector['require_closed_connection'](connection)
    closed = closed_ack_evidence(state, database, [reference], [1], verify)
    with closing(sqlite3.connect(database.as_uri()+'?mode=ro&immutable=1', uri=True)) as original:
        lineage = closed['originals'][0]['lineage']
        original_run = json.loads(original.execute(status.READ, (lineage['run']['key'],)).fetchone()[1])
        submission = json.loads(original.execute(status.READ, (lineage['submission']['key'],)).fetchone()[1])
        value, revision = status.materialize_checked_status(submission, json.loads(original_run['run_definition']), reference)
        require(json.loads(value) == fixture['expected'] and revision == seed_status.revision,
                'Closed original does not bind the returned status and revision')
    readbacks = []
    control = None
    physical, _ = status.open_under_observed_settings(snapshot, conditions, readonly=False,
                                                      factory=owner_module._TrackedSQLiteConnection)
    with closing(physical):
        owner = open_replay_owner(physical, owner_module, original_owner._retained_limits, original_owner._ordinary_catalog)
        require(replay['durable_state_digest'](physical) == before, 'Foreign SQLite status snapshot')
        for index, (timeline, reads, statements, files, current_files) in enumerate(positions):
            changes = physical.total_changes
            with capture.read_statements(physical) as replayed:
                facts_for_reads = replay_status_reads(owner, timeline)
            require(physical.total_changes == changes and replay['durable_state_digest'](physical) == before and
                    replayed.facts() == statements and statements['count'] > 0 and
                    dict(Counter(row['transactionScope'] for row in reads)) == facts_for_reads['ownedReadCallsByScope'],
                    'Replayed SQLite status reads differ from the original position')
            selected, inventory = select_needed_status_reads(timeline, target_keys, task_keys, fences, status)
            with capture.read_statements(physical) as needed:
                result, revision, counts, _ = observe_needed_status(owner, selected, inventory, target_keys, task_keys,
                                                                  fences, reference, status)
            necessary_reads = needed.facts()
            require(json.loads(result) == fixture['expected'] and revision == seed_status.revision and
                    necessary_reads['count'] == len(selected) and physical.total_changes == changes and
                    replay['durable_state_digest'](physical) == before,
                    'Needed SQLite reads did not materialize the unchanged original status')
            if sample_matched:
                # Both original status reads must select the same typed SQL
                # plan and facts before the first plan can serve as a control.
                plan = serialize_needed_status(selected)
                if control is None:
                    control = dict(plan=plan, inventory=inventory, targetKeys=target_keys, taskKeys=task_keys,
                                   fences=fences, reference=reference, expectedSha256=digest(result), revision=revision)
                else:
                    require(plan == control['plan'], 'Original SQLite status control changed between positions')
            readbacks.append(dict(iteration=index, originalOwnerReadGroups=summarize_original_reads(reads),
                                  readStatementCensus=statements, fileReadCalls=len(files), currentFiles=current_files,
                                  neededSQLite=dict(durableWrites=0, ownedReadTransactions=1,
                                    roleCounts=counts, readStatementCensus=necessary_reads,
                                    materializedSha256=digest(result), revision=revision), **facts_for_reads))
    collector['require_closed_connection'](physical)
    require(status.digest(database) == closed['databaseSha256'], 'Original closed status evidence changed')
    no_hooks()
    report = dict(kind='ordinary-python-owned-status-replay/2', **facts, interpreter=sys.executable,
                operation='warm-status', fixtureSha256=digest(verify['wire'](fixture)),
                mode='untimed owner observation', acceptanceEligible=False, firstClose=True, replayFirstClose=True,
                closedDatabaseSha256=closed['databaseSha256'], durableStateSha256=before, durableWrites=0,
                originalRun=reference, status=seed_status.status, statusRevision=seed_status.revision,
                terminalAcknowledgements=closed['terminalAcknowledgements'],
                seedAcknowledgementSha256=closed['originals'][0]['attempts'][0]['custodySha256'],
                sqliteVersion=sqlite3.sqlite_version, connectionConditions=conditions, currentFences=fences,
                positions=readbacks)
    if control is not None:
        control.update(fileCustody=file_custody, closedDatabaseSha256=closed['databaseSha256'],
                       database=str(database.relative_to(state)), scope=scope,
                       purpose='release-control' if release_control else 'diagnostic')
        timing, receipt = run_needed_status_control(snapshot, workspace, control, conditions, facts, fixture,
                                                    original_owner._retained_limits, status)
        require(receipt['roleCounts'] == readbacks[0]['neededSQLite']['roleCounts'] and
                receipt['originalStateSha256'] == before and receipt['hostCurrent']['files'] == file_custody,
                'Measured SQLite status control differs from its exact replay')
        report['currentFileOwnersSha256'] = file_custody['ownerSha256']
        report['currentScope'] = scope
        report['matchedStatusControl'] = timing
    return report


def status_binding_bytes(value):
    require(type(value) is bytes, 'Foreign SQLite status plan binding')
    return {'blob': value.hex()}


def read_status_binding_bytes(value):
    if set(value) != {'blob'} or type(value['blob']) is not str:
        raise ValueError('Foreign SQLite status plan byte binding')
    return bytes.fromhex(value['blob'])


def serialize_needed_status(selected):
    plan = []
    for (role, key), (scope, method, args, options, proof) in selected:
        if method == 'first_metadata_fence_difference':
            members, limit = args
            args = [[(name, generation, body.hex()) for name, generation, body in members], limit]
        elif method in ('observe_installation_fences', 'exact_installation_inventory', 'exact_ordered_inventory'):
            args = json.loads(json.dumps(args, default=status_binding_bytes))
        plan.append([[role, key], [scope, method, args, options, proof]])
    return plan


def restore_needed_status(plan):
    selected = []
    for identity, (scope, method, args, options, proof) in plan:
        if method == 'first_metadata_fence_difference':
            members, limit = args
            args = [tuple((name, revision, bytes.fromhex(body)) for name, revision, body in members), limit]
        elif method in ('observe_installation_fences', 'exact_installation_inventory', 'exact_ordered_inventory'):
            args = json.loads(json.dumps(args), object_hook=read_status_binding_bytes)
        scope, method, args, options, proof = capture.validate_owned_read((scope, method, args, options, proof), 'read')
        selected.append((tuple(identity), (scope, method, tuple(args), options, proof)))
    require(0 < len(selected) <= 32, 'Unbounded SQLite status comparison plan')
    return selected


def host_file_custody(binding, status):
    members, physical = status.current_file_members(binding)
    owners = sorted((role, name, str(device), str(inode))
                    for (device, inode), (role, name) in physical.items())
    return dict(memberSha256=digest(json.dumps(members, separators=(',', ':'), ensure_ascii=False).encode()),
                ownerSha256=digest(json.dumps(owners, separators=(',', ':'), ensure_ascii=False).encode()))


def check_installed_host_files(installation):
    binding = installation.binding
    source_values = (binding._account, *binding._selected)
    state_values = (binding._staged_account, binding._initialization, binding._configuration, binding._journal)
    installation._require_current_host_files(binding._source, source_values, binding._state, state_values)


def observed_authority_scope(binding, reference):
    core = binding._core
    selected = []

    def observe(current):
        core.produce_host_current(current)
        body = json.loads(core.read_host_current(current))
        require(set(body) == {'account', 'account_configuration_cid', 'authority_scope_cid'}
                and body['authority_scope_cid'] == reference['authorityScopeCid']
                and type(body['account']) is str
                and body['account_configuration_cid'] == 'sha256:' + digest(body['account'].encode('utf-8')),
                'SQLite control changed its exact current Account and scope')
        selected.append((dict(authorityScopeCid=body['authority_scope_cid'],
                              accountConfigurationCid=body['account_configuration_cid']), body['account']))

    with core._host_operation():
        binding.inspect(observe)
    scope, = selected
    return scope


def current_result_authority(installation, reference, fences, status):
    binding = installation.binding
    scope, account = observed_authority_scope(binding, reference)
    members, _ = status.current_file_members(binding)
    source = members['source']
    raw_selection, = (binding._source.original_bytes(value) for value in binding._selected if value.name == 'sdk-read.json')
    selection = json.loads(raw_selection)
    policy_cid, read_cid = ('sha256:' + value['sha256'] for value in (source['result-policy.json'], source['sdk-read.json']))
    require(scope['accountConfigurationCid'] == 'sha256:' + source['account.json']['sha256'] and
            members['state']['account.json'] == source['account.json'] and 'sha256:' + digest(raw_selection) == read_cid and
            all(source[name] == {key:fences['namespace:21:client_local_settings:file:' + name][key] for key in ('length','sha256')}
                for name in ('sdk-read.json', 'result-policy.json')) and
            selection['data_policy_cids'] == [policy_cid] and selection['formats'] == ['jsonl'] and selection['sink'] == 'sdk-rows' and
            selection['result_selection'] == {'authority':'original_result_read', 'kind':'requested_original_result'} and
            type(selection['max_bytes']) is int and selection['max_bytes'] > 0 and
            type(selection['max_uses']) is int and selection['max_uses'] == 1 and selection['purpose'] == 'python-local-read',
            'SQLite Result current authority does not match the original source-free Account and read selection')
    authority = dict(**scope, adoptionCid='sha256:' + fences['namespace:21:client_local_adoption:adoption']['sha256'],
                     readOriginalCid=read_cid, policyCid=policy_cid, format='jsonl', sink=selection['sink'],
                     principalId=selection['principal'], connection=selection['connection'], purpose=selection['purpose'],
                     maxBytes=selection['max_bytes'], maxUses=selection['max_uses'])
    return authority, account


def standard_source_free_account_entries():
    selector = {'principal': {'any_of': ['local-cli']}, 'connection': {'any_of': ['local']}, 'exclusions': []}
    read = {**selector, 'entry_id': 'local-result-original-read', 'resource': {'any_of': ['result']},
            'operation': {'any_of': ['read']}, 'outcome': 'allow'}
    run = {**selector, 'entry_id': 'local-run-control', 'resource': {'any_of': ['run']},
           'operation': {'any_of': ['cancel', 'publish', 'read', 'submit']}, 'outcome': 'allow'}
    return read, run


def standard_source_free_account(raw, account_cid):
    account = json.loads(raw)
    require(type(account) is dict and set(account) == {'account_id', 'entries', 'version'}
            and account['account_id'] == 'local-cli' and account['version'] == 'actql-execution-account-config/0.1'
            and raw == json.dumps(account, ensure_ascii=False, separators=(',', ':'), sort_keys=True)
            and account_cid == 'sha256:' + digest(raw.encode('utf-8')),
            'Unsupported original Account for the standard source-free SQL fixture')
    return account['entries']


def prepare_standard_saved_result_account(raw, authority, name):
    require(authority['principalId'] == 'local-cli' and authority['connection'] == 'local' and name == result_name,
            'Unsupported Account for the standard saved SQL Result')
    entries = standard_source_free_account(raw, authority['accountConfigurationCid'])
    read, run = standard_source_free_account_entries()
    explicit = {**read, 'entry_id': 'deny-selected-sql-answer', 'resource': {'any_of': [f'result/{name}']},
                'outcome': 'deny'}
    # The comparator uses the standard source-free fixture and its exact
    # named-denial control. Other policies require their own measured fixture.
    require(entries in ([read, run], [explicit, read, run]),
            'Unsupported Account entries for the standard saved SQL Result')
    return tuple(entries)


def authorize_standard_saved_result(entries, name):
    # Common's installed-original route refuses an explicit named Deny before
    # consulting the separately matched generic Result role.
    require(entries[0]['outcome'] != 'deny', f'Current Account denies result/{name}/read')
    return {'runRead': entries[1]['entry_id'], 'namedResult': 'no_match', 'originalResultRead': entries[0]['entry_id']}



def prepare_standard_status_account(binding, scope, account):
    # The binding's current output supplies the admitted Account and scope.
    # Both file pins must be the originals checked again inside each sample.
    raw = account.encode('utf-8')
    entries = standard_source_free_account(account, scope['accountConfigurationCid'])
    require(entries == list(standard_source_free_account_entries())
            and binding._account.body == binding._staged_account.body == raw,
            'SQLite status control did not select the standard pinned Account')
    return entries


def authorize_standard_run(entries, operation):
    # The admitted fixed two-entry Account has no exclusions or delegation.
    for entry in entries:
        if ('local-cli' in entry['principal']['any_of'] and 'local' in entry['connection']['any_of']
                and 'run' in entry['resource']['any_of'] and operation in entry['operation']['any_of']):
            require(entry['outcome'] == 'allow', f'Current Account denies run/{operation} in the SQLite control')
            return entry['entry_id']
    raise ValueError(f'Current Account has no run/{operation} grant in the SQLite control')


def wait_sqlite_control(operation, specification, output, snapshot, envelope, status, receipt_limit):
    with specification.open('x') as result:
        json.dump(envelope, result, separators=(',', ':'))
    before = status.digest(specification)
    command = [sys.executable, '-I', '-B', __file__, '--measure-owned-' + operation, str(specification), str(output)]
    started = time.perf_counter_ns()
    with subprocess.Popen(command) as child:
        try:
            code = child.wait(timeout=60)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()
            raise
        ended = time.perf_counter_ns()
    if code != 0:
        raise subprocess.CalledProcessError(code, command)
    with output.open('rb') as file:
        raw = file.read(receipt_limit + 1)
    require(0 < len(raw) <= receipt_limit, f'Unbounded SQLite {operation} child receipt')
    receipt_text = raw.decode('utf-8', errors='strict')
    receipt = json.loads(receipt_text)
    require(receipt['specificationSha256'] == before == status.digest(specification)
            and receipt['snapshotSha256'] == envelope['snapshotSha256'] == status.digest(snapshot)
            and receipt['pid'] == child.pid and receipt['clock'] == status_sample_clock,
            f'SQLite {operation} control changed its frozen input')
    wait = dict(pid=child.pid, code=code, clock=status_sample_clock, executable=sys.executable,
                startedNs=str(started), endedNs=str(ended), receiptSha256=digest(raw))
    return wait, receipt_text, receipt


def run_needed_status_control(snapshot, workspace, control, conditions, facts, fixture, retained_limits, status):
    envelope = dict(**control, **conditions, **facts, fixtureSha256=digest(
        json.dumps(fixture, separators=(',', ':'), ensure_ascii=False).encode()),
        environment=status.measured_environment(), sqliteVersion=sqlite3.sqlite_version,
        retainedLimits=retained_limits, snapshot=snapshot.name, snapshotSha256=status.digest(snapshot))
    wait, text, receipt = wait_sqlite_control('status', workspace/'needed-status.json',
        workspace/'needed-status-receipt.json', snapshot, envelope, status, 64 * 1024)
    return dict(kind='ordinary-python-needed-sqlite-status-control/2', wait=wait, receiptText=text), receipt


@contextmanager
def reopen_installed_host(root):
    from actql_sdk._local_product import InstalledLocalHost

    # Use the installed Host's normal physical setup. Public Client.connect
    # also issues an epoch, which is a write outside the retained status work.
    host = InstalledLocalHost.installed(state_dir=root)
    try:
        yield host._installation
    except BaseException as original:
        try:
            require(host.close() is True, 'SQLite control Host first close is incomplete')
        except BaseException as close_error:
            original.add_note('SQLite status Host first close failed: ' + type(close_error).__name__)
        raise
    else:
        require(host.close() is True, 'SQLite control Host first close is incomplete')


def measure_owned_status_control(specification, output):
    """Measure necessary SQLite reads and original Host files in the installed process."""
    import benchmark_python_sqlite_status as status
    from actql_sdk import _local_storage_physical as sdk

    no_hooks()
    directory = specification.parent
    require(specification == directory/'needed-status.json' and output == directory/'needed-status-receipt.json'
            and specification.resolve(strict=True) == specification and not output.exists(),
            'Expected the original private SQLite status control paths')
    with specification.open('rb') as file:
        raw = file.read(1024**2 + 1)
    require(0 < len(raw) <= 1024**2, 'Unbounded SQLite status control input')
    control = json.loads(raw)
    purpose = control['purpose']
    population = status_sample_counts[purpose]
    package_version = version('actql')
    require(purpose != 'release-control' or package_version == '0.0.3',
            'Release SQLite status control requires the selected v0.0.3 installation')
    snapshot = directory/'status-replay.sqlite3'
    require(control['snapshot'] == snapshot.name and snapshot.resolve(strict=True) == snapshot
            and status.digest(snapshot) == control['snapshotSha256']
            and control['environment'] == status.measured_environment()
            and control['sqliteVersion'] == sqlite3.sqlite_version
            and Path(sdk.__file__).is_relative_to(Path(sys.prefix))
            and not hasattr(sdk._TrackedSQLiteConnection, '_actql_structural_capture'),
            'SQLite status timing did not select the original uninstrumented installation or snapshot')
    selected = restore_needed_status(control['plan'])
    targets, tasks, fences = control['targetKeys'], control['taskKeys'], control['fences']
    reads = [(None, None, ('owned-read', *operands)) for _, operands in selected]
    verified_plan, verified_inventory = select_needed_status_reads(reads, targets, tasks, fences, status)
    require(selected == verified_plan and
            control['inventory'] == {key: list(value) for key, value in verified_inventory.items()},
            'SQLite status plan no longer proves its exact original reads')
    retained = control['retainedLimits']
    state_root = directory/'state'
    original_database = state_root/control['database']
    require(state_root.resolve(strict=True) == state_root
            and original_database.is_relative_to(state_root) and original_database.resolve(strict=True) == original_database
            and status.digest(original_database) == control['closedDatabaseSha256'],
            'Expected the original private SQLite status state')
    collector = runpy.run_path(str(scripts/'collect-python-sqlite-controls.py'))
    replay = runpy.run_path(str(scripts/'benchmark-python-sqlite-fresh-run.py'))
    samples = []
    with reopen_installed_host(state_root) as installation:
        connection = installation._store._connection
        owner = installation._store._physical
        binding = installation.binding
        database = next(Path(path).resolve(strict=True) for _, name, path in connection.execute('PRAGMA database_list')
                        if name == 'main')
        files = host_file_custody(binding, status)
        conditions = sqlite_conditions(connection, Path(sdk.__file__).parent.parent)
        require(type(connection) is sdk._TrackedSQLiteConnection and connection._closed_eligible()
                and type(owner) is sdk._SQLiteByteDatabase and owner._connection is connection
                and owner._ordinary_catalog is True
                and owner._retained_limits == (None if retained is None else tuple(retained)),
                'SQLite status timing requires the same uninstrumented owner and retention bounds')
        require(conditions == {field: control[field] for field in conditions},
                'SQLite status timing changed the original connection conditions')
        require(database == original_database and status.digest(database) == control['closedDatabaseSha256'],
                'SQLite status timing changed the original closed Store during reopen')
        require(files['memberSha256'] == control['fileCustody']['memberSha256'],
                'SQLite status timing changed original Host member bytes during reopen')
        require(files['ownerSha256'] == control['fileCustody']['ownerSha256'],
                'SQLite status timing changed original Host file identities during reopen')
        require(status.current_fence_metadata(connection, binding) == control['fences'],
                'SQLite status timing changed the original Host journal fences during reopen')
        scope, account = observed_authority_scope(binding, control['reference'])
        require(scope == control['scope'] and connection.total_changes == 0,
                'SQLite status timing changed the effective Account or stored state before sampling')
        account_entries = prepare_standard_status_account(binding, scope, account)
        state = replay['durable_state_digest'](connection)
        bodies = {key: connection.execute(status.READ, (key,)).fetchone()[1] for key in fences}
        require(all(digest(bodies[key]) == value['sha256'] for key, value in fences.items()),
                'Original SQLite status metadata bytes changed')
        reference = control['reference']
        def current():
            require(connection.in_transaction and binding._store._physical is owner,
                    'SQLite status Account check escaped the original read transaction')
            check_installed_host_files(installation)
            return authorize_standard_run(account_entries, 'read')

        def read_direct(database, operands):
            _, method, arguments, options, _ = operands
            return getattr(database, method)(*arguments, **options)

        def run(read):
            return observe_needed_status(owner, selected, verified_inventory, targets, tasks, fences, reference, status,
                                         read=read, expected_fence_rows=bodies, current=current)

        expected, revision, roles, run_read = run(capture.replay_owned_read)
        require(digest(expected) == control['expectedSha256'] and revision == control['revision'],
                'SQLite timing fixture differs from the observed status')
        for iteration in range(population):
            cpu_before = resource.getrusage(resource.RUSAGE_SELF)
            started = time.perf_counter_ns()
            value, observed_revision, counts, decision = run(read_direct)
            ended = time.perf_counter_ns()
            wall = ended - started
            cpu_after = resource.getrusage(resource.RUSAGE_SELF)
            require(value == expected and observed_revision == revision and counts == roles and wall > 0
                    and decision == run_read, 'SQLite timing did not complete the same matched status')
            samples.append(dict(iteration=iteration, startedNs=str(started), endedNs=str(ended),
                                wallNs=wall, revision=revision, runRead=decision,
                                cpuUserUs=round((cpu_after.ru_utime - cpu_before.ru_utime) * 1e6),
                                cpuSystemUs=round((cpu_after.ru_stime - cpu_before.ru_stime) * 1e6),
                                materializedSha256=digest(value)))
        require(connection.total_changes == 0 and not connection.in_transaction and connection._closed_eligible()
                and replay['durable_state_digest'](connection) == state and host_file_custody(binding, status) == files,
                'SQLite status timing changed durable state or trace conditions')
    collector['require_closed_connection'](connection)
    require(status.digest(snapshot) == control['snapshotSha256']
            and status.digest(database) == control['closedDatabaseSha256']
            and not any(Path(str(database)+suffix).exists() for suffix in ('-wal', '-shm', '-journal')),
            'SQLite status timing changed closed original bytes')
    no_hooks()
    receipt = dict(kind='ordinary-python-needed-sqlite-status-child/2', purpose=purpose, acceptanceEligible=False,
                   pid=os.getpid(), clock=status_sample_clock, stageSha256=control['stageSha256'],
                   originalRun=control['reference'], packageVersion=package_version, currentScope=scope,
                   source=control['source'], cohortSha256=control['cohortSha256'], platform=control['platform'],
                   moduleSha256=control['moduleSha256'], imageSha256=control['imageSha256'],
                   fixtureSha256=control['fixtureSha256'], environment=control['environment'],
                   sqliteVersion=control['sqliteVersion'], settings=control['settings'],
                   connectionConditions=control['connectionConditions'], specificationSha256=digest(raw),
                   originalStateSha256=state, snapshotSha256=control['snapshotSha256'], profiled=False,
                   closed=True, durableWrites=0, readTransactionsPerPosition=1,
                   hostCurrent=dict(files=files, sourceChecksPerPosition=1, stateChecksPerPosition=1, firstClose=True,
                                    closedDatabaseSha256=control['closedDatabaseSha256'],
                                    runRead=dict(principalId='local-cli', connection='local', resource='run',
                                                 operation='read', transactionScope='read', entryId=run_read)),
                   roleCounts=roles, samples=samples)
    with output.open('x') as file:
        json.dump(receipt, file, indent=2)


def retained_delivery_program(timeline, carrier, area_identity):
    identity = (int(carrier['device']), int(carrier['inode']))
    program, files = [], []
    readers = {}
    active = set()
    commits = 0
    closed_area = False
    boundary = 'before-carrier'
    current, sink, precommit = defaultdict(Counter), [], []
    for family, physical, action, *rest in timeline:
        if family == 'sqlite':
            if physical:
                if action == ['commit']:
                    commits += 1
                    boundary = ('before-terminal-commit' if commits == 1 else 'before-carrier-close')
                program.append(action)
        elif family == 'owned-read':
            program.append(action)
        elif family == 'current-file':
            current[boundary, action][physical] += 1
        elif family == 'result-precommit':
            origin, = rest
            precommit.append(dict(phase=physical, priorCommits=commits, preparedWrites=action, origin=origin))
        elif family == 'result-sink':
            sink.append(dict(kind=physical, afterCommits=commits, afterCarrierClose=closed_area, **action))
        else:
            require(family == 'file', 'Foreign Saved Result replay event')
            detail, = rest
            if (physical == area_identity and action == 'close' and detail['site'] == 'close'
                    and not active and not closed_area):
                closed_area = True
                boundary = 'after-carrier-close'
                observation = dict(action='close', afterCommits=commits, stream='allocation', site='close')
                files.append(observation)
                program.append(['file', observation])
                continue
            require(physical == identity and action in ('pread', 'close') and not closed_area,
                    'Saved Result selected a foreign or mutable file owner')
            descriptor = detail['descriptor']
            if action == 'pread':
                require(descriptor not in active and detail['readBytes'] == len(sealed) and
                        detail['requestedBytes'] >= len(sealed) and detail['offset'] == 0,
                        'Saved Result did not read its exact bounded sealed file')
                if not files:
                    boundary = 'before-first-commit'
                readers[descriptor] = f'retained-{len(files)}'
                active.add(descriptor)
            else:
                require(descriptor in active, 'Saved Result closed a foreign reader')
                active.remove(descriptor)
            observation = {key: value for key, value in detail.items() if key not in ('descriptor', 'roots')}
            observation.update(action=action, afterCommits=commits, stream=readers[descriptor])
            files.append(observation)
            program.append(['file', observation])
    require(files and not active and files[0]['action'] == 'pread' and files[0]['afterCommits'] == 0 and
            closed_area and len(files) % 2 == 1 and files[-1]['afterCommits'] == commits,
            'Saved Result did not confirm its sealed file through the final delivery')
    checks = [dict(boundary=stage, transactionScope=scope, source=counts['source'], state=counts['state'])
              for (stage, scope), counts in current.items()]
    return program, files, checks, sink, precommit


def observed_result_sink(events, original_attempt, wire, *, rows=expected, prior_commits=0):
    from benchmark_python_fresh_payload import result_payloads

    require(4 <= len(events) <= 64, 'Original public Result has incomplete sink boundaries')
    data, terminal, confirmed, returned = events[:-3], *events[-3:]
    payload = result_payloads(rows)[1]
    require(sum(event['bytes'] for event in data) == len(payload) and data[-1]['sha256'] == digest(payload)
            and all(event['kind'] == 'data' and event['afterCommits'] == prior_commits + 1
                    and not event['afterCarrierClose'] for event in data)
            and terminal == dict(kind='marker', afterCommits=prior_commits + 2, afterCarrierClose=False,
                                 sha256=digest(result_terminal_marker), bytes=1)
            and confirmed == dict(kind='current-confirmed', afterCommits=prior_commits + 2, afterCarrierClose=True,
                                  attemptIdSha256=original_attempt['attemptIdSha256'], rows=len(rows))
            and type(returned.get('retainedBytes')) is int and returned['retainedBytes'] > 0
            and returned == {**confirmed, 'kind':'aggregate-return', 'rowsSha256':digest(wire(rows)),
                             'retainedBytes':returned['retainedBytes']},
            'Original public Result did not deliver and confirm the same bytes after the required commits and close')
    return dict(data=data, terminal=terminal, confirmed=confirmed, returned=returned)


def materialize_result_sink(stored, expected_delivery, *, expected_rows=expected):
    from actql_sdk._values import _decode_result_value
    from benchmark_python_fresh_payload import result_payloads

    _, payload = result_payloads(json.loads(stored))
    require(payload == expected_delivery and payload.endswith(b'\n'),
            'SQLite Result sink did not encode the expected public rows')
    rows, retained_bytes = [], 0
    for line in payload[:-1].split(b'\n'):
        row, retained = _decode_result_value(line)
        require(type(row) is dict and type(retained) is int and retained > 0,
                'SQLite Result sink reached a different installed SDK row decoder')
        rows.append(row)
        retained_bytes += retained
    require(rows == expected_rows, 'SQLite Result sink did not decode the original typed rows')
    return dict(wireBytes=len(payload), wireSha256=digest(payload), rows=len(rows),
                rowsSha256=digest(result_payloads(rows)[0]), retainedBytes=retained_bytes)


def retained_allocation_area(database, path, carrier, status):
    key = status.namespace_prefix('publication_payload_allocation') + carrier['materialCid']
    with closing(sqlite3.connect(database.as_uri()+'?mode=ro&immutable=1', uri=True)) as connection:
        original = connection.execute(status.READ, (key,)).fetchone()
    require(original is not None and type(original[0]) is int and original[0] >= 0 and
            type(original[1]) is bytes and 0 < len(original[1]) <= 65536,
            'Retained allocation is not from the selected sealed material')
    name, device, inode = original[1].decode('ascii').split('|')
    prefix = 'alloc-' + carrier['materialCid'][7:] + '-'
    ordinal = name.removeprefix(prefix)
    require(name.startswith(prefix) and all(0 < len(value) <= 16 and value.isascii() and value.isdecimal()
                                            for value in (ordinal, device, inode)),
            'Original Saved payload allocation name or physical identity changed')
    identity = (int(device), int(inode))
    area = path.parent / name
    metadata = area.lstat()
    require(stat.S_ISDIR(metadata.st_mode) and (metadata.st_dev, metadata.st_ino) == identity,
            'Retained allocation area does not match the original')
    return area, identity


def replay_retained_delivery(owner, program, path, carrier, area, area_identity, replay_event, *, before_carrier=None,
                             materialize=None):
    from benchmark_python_fresh_payload import materialize_original_result, result_payloads

    connection = owner._connection
    expected_delivery = result_payloads(expected)[1]
    readers = {}
    stored = delivered = None
    completed_commits = 0
    area_fd = None
    try:
        for kind, *parts in program:
            if kind != 'physical-file-owner':
                replay_event(connection, kind, parts, owner)
                if kind == 'commit':
                    completed_commits += 1
                    if completed_commits == 1:
                        require(stored is not None and not connection.in_transaction,
                                'SQLite Result did not commit delivery admission before materialization')
                        decode = materialize_original_result if materialize is None else materialize
                        delivered = decode(stored, expected_delivery)
                continue
            observation, = parts
            stream = observation['stream']
            if observation['action'] == 'pread':
                if area_fd is None:
                    if before_carrier is not None:
                        before_carrier()
                    area_fd = os.open(area, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
                    metadata = os.fstat(area_fd)
                    require((metadata.st_dev, metadata.st_ino) == area_identity,
                            'SQLite replay acquired a different original Saved allocation area')
                fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
                readers[stream] = fd
                physical = os.fstat(fd)
                require((str(physical.st_dev), str(physical.st_ino), physical.st_size) ==
                        (carrier['device'], carrier['inode'], carrier['physicalBytes']),
                        'SQLite replay acquired a different original Saved carrier')
                body = os.pread(fd, observation['requestedBytes'], observation['offset'])
                require(len(body) == observation['readBytes'] and digest(body) == carrier['physicalSha256'],
                        'SQLite replay read different Saved bytes')
                stored = body
            elif stream == 'allocation':
                require(area_fd is not None and not readers and completed_commits == 2,
                        'Saved replay retired its area before terminal retention')
                os.close(area_fd)
                area_fd = None
            else:
                os.close(readers.pop(stream))
        require(not readers and area_fd is None and completed_commits == 2 and not connection.in_transaction and
                delivered == digest(expected_delivery),
                'SQLite replay did not materialize and retire the original delivered Result')
    finally:
        for fd in readers.values():
            os.close(fd)
        if area_fd is not None:
            os.close(area_fd)
    return delivered


def retained_delivery_count(connection, status):
    prefix = status.namespace_prefix('delivery_record_head')
    return connection.execute('SELECT count(*) FROM core_bytes WHERE key >= ? AND key < ?',
                              (prefix, prefix[:-1] + ';')).fetchone()[0]


def omit_repeated_owned_reads(program, *, boundary_events=()):
    selected = []
    seen = {}
    removed = Counter()
    for event in program:
        if id(event) in boundary_events:
            seen.clear()
        kind, *operands = event
        if kind != 'owned-read':
            # An observed write, transaction boundary or carrier operation ends
            # the read sequence. The next observation must run independently.
            seen.clear()
        else:
            scope, method, arguments, options, proof = capture.validate_owned_read(operands, operands[0])
            if scope != 'outside':
                selector = (scope, method, tuple(arguments), tuple(sorted(options.items())))
                if selector in seen:
                    require(seen[selector] == proof, 'Repeated SQLite lookup changed within an unchanged read sequence')
                    removed[scope] += 1
                    continue
                seen[selector] = proof
        selected.append(event)
    return selected, dict(removed)


def fresh_exact_read_keys(method, args, options):
    if method in ('read_row', 'read_header') or (method == 'scan_range' and options['exact']):
        return args[:1]
    if method == 'read_target_headers':
        return args[0]
    if method == 'first_metadata_fence_difference':
        return tuple(row[0] for row in args[0])
    return ()


def omit_stable_fresh_write_reads(program, writes, *, boundary_events=()):
    from benchmark_python_sqlite_status import prepare_physical_capacity_write

    selected, removed = [], Counter()
    commit = staged = 0
    revisions, seen = Counter(), {}
    for event in program:
        if id(event) in boundary_events:
            seen.clear()
        kind, *parts = event
        if kind == 'owned-read' and parts[0] == 'write':
            scope, method, args, options, proof = capture.validate_owned_read(parts, 'write')
            keys = fresh_exact_read_keys(method, args, options)
            if keys:
                # Keep each placement before, during and after writes. Only a
                # write to a selected key can change these primary-key reads.
                phase = 'after' if staged == writes[commit] else 'during' if staged else 'before'
                identity = (phase, method, tuple(args), tuple(sorted(options.items())), tuple(revisions[key] for key in keys))
                previous = seen.setdefault(identity, (proof, staged))
                require(previous[0] == proof, 'Fresh SQLite exact read changed without a write to its selected rows')
                if previous[1] != staged:
                    removed[commit, phase, method] += 1
                    continue
        elif kind in ('insert', 'compare-replace'):
            revisions[parts[0]] += 1
            staged += 1
        elif kind == 'commit':
            require(staged == writes[commit], 'Fresh SQLite exact reads changed the original write group')
            commit += 1
            staged = 0
            revisions.clear()
            seen.clear()
        elif prepare_physical_capacity_write(kind, parts) is not None:
            staged += 1
        elif kind != 'owned-read':
            seen.clear()
        selected.append(event)
    require(commit == len(writes), 'Fresh SQLite exact read selector did not close its original write groups')
    return selected, [dict(priorCommits=commit, phase=phase, method=method, count=count)
                      for (commit, phase, method), count in sorted(removed.items())]


def retained_program_digest(program):
    return digest(json.dumps(program, default=lambda body: {'blobSha256': digest(body), 'bytes': len(body)}).encode())


def fresh_outside_epoch_read(scope, method, args):
    return scope == 'outside' and method == 'read_row' and args[0] == EPOCH_KEY


def fresh_read_snapshot_scopes(program):
    # Each physical BEGIN sees its own snapshot regardless of whether this
    # uncontended observation returned the same bytes as a preceding one.
    groups = Counter()
    prior_commits = epoch_reads = 0
    scope = 'outside'
    for kind, *parts in program:
        if kind in ('begin-read', 'begin'):
            require(not parts and scope == 'outside', 'Fresh SQLite read or write opened inside another transaction')
            scope = 'read' if kind == 'begin-read' else 'write'
        elif kind == 'end-read':
            require(not parts and scope == 'read', 'Fresh SQLite read closed outside its original snapshot')
            groups[prior_commits] += 1
            scope = 'outside'
        elif kind == 'commit':
            require(not parts and scope == 'write', 'Fresh SQLite COMMIT lost its original write transaction')
            prior_commits += 1
            scope = 'outside'
        elif kind == 'owned-read':
            require(parts and parts[0] == scope, 'Fresh SQLite read moved outside its original transaction scope')
            epoch_reads += int(fresh_outside_epoch_read(*parts[:3]))
    require(scope == 'outside', 'Fresh SQLite tape did not close its original transaction')
    return [dict(priorCommits=commit, count=count) for commit, count in groups.items()], epoch_reads


def fresh_owner_boundaries(program, boundaries):
    require(type(boundaries) is list and all(type(index) is int and 0 <= index <= len(program) for index in boundaries)
            and boundaries == sorted(set(boundaries)), 'Invalid original SQLite inventory boundaries')
    return {id(program[index]) for index in boundaries if index < len(program)}


def select_fresh_comparison_reads(program, work, boundaries):
    # Publication authorization, prepared delivery validation and public
    # output are outside the SQL tape. A replay must retain a matching read
    # on each side when the original separately observed those boundaries.
    boundary_events = fresh_owner_boundaries(program, boundaries)
    original_scopes = fresh_read_snapshot_scopes(program)
    adjacent, removed = omit_repeated_owned_reads(program, boundary_events=boundary_events)
    writes = [sum(group.values()) for phase in ('issuance', 'publication', 'delivery') for group in work[phase]]
    selected, extra = omit_stable_fresh_write_reads(adjacent, writes, boundary_events=boundary_events)
    read_scopes, epoch_reads = fresh_read_snapshot_scopes(selected)
    require((read_scopes, epoch_reads) == original_scopes and
            sum(group['count'] for group in read_scopes) == work['ownedReadTransactions'],
            'Fresh SQLite changed the original read transaction population')
    write_selection = dict(adjacentProgramSha256=retained_program_digest(adjacent), adjacentRemovedByScope=removed, writeGroups=extra)
    snapshot_selection = dict(writeSelectedProgramSha256=retained_program_digest(selected), readMethods={},
                              removedTransactions=[], retainedTransactions=read_scopes, retainedEpochReads=epoch_reads)
    totals = Counter(removed) + Counter(write=sum(group['count'] for group in extra))
    return selected, dict(totals), write_selection, snapshot_selection


def plan_fresh_inventory_batches(original, selected, boundaries, replay):
    fresh_owner_boundaries(original, boundaries)
    original_positions = {id(event): index for index, event in enumerate(original)}
    cuts = set(boundaries)
    batches, counts = [], defaultdict(lambda: defaultdict(Counter))
    start = 0
    group = []
    last_original = -1
    last_selector = None

    def retain_group():
        if not group or replay['fresh_inventory_binding'](group) is None:
            return
        scope, prefix, _ = replay['fresh_inventory_selector'](group[0])
        counts[scope][replay['FRESH_INVENTORIES'][prefix]].update(batches=1, reads=len(group))
        batches.append([start, len(group)])

    for index, event in enumerate(selected):
        original_index = original_positions[id(event)]
        selector = replay['fresh_inventory_selector'](event)
        if group and (selector != last_selector or original_index != last_original + 1 or original_index in cuts
                      or event[4]['inclusive']):
            retain_group()
            group = []
        if selector is not None:
            if not group:
                start = index
            group.append(event)
        last_original, last_selector = original_index, selector
    retain_group()
    proof = dict(groupsByScope={scope: {role: dict(count) for role, count in roles.items()} for scope, roles in counts.items()},
                 planSha256=digest(fresh_request_wire(batches)), boundariesSha256=digest(fresh_request_wire(boundaries)))
    return batches, proof


def require_fresh_plain_store(connection):
    for schema in ('main', 'temp'):
        trigger = connection.execute(f"SELECT 1 FROM {schema}.sqlite_schema WHERE type = 'trigger' LIMIT 1").fetchone()
        require(trigger is None, 'Fresh SQLite exact-key comparison requires the original trigger-free Store')


def fresh_current_read_batches(original, selected, inventories, replay):
    boundary_events = fresh_owner_boundaries(original['program'], original['authorityBoundaries'])
    boundaries = [index for index, event in enumerate(selected) if id(event) in boundary_events]
    before_commit = len(original['work']['issuance'])
    batches = replay['plan_current_read_batches'](selected, inventories, boundaries, before_commit=before_commit)
    ranges = [[first, end] for first, (end, _, _) in batches.items()]
    return batches, dict(priorCommits=before_commit, count=len(ranges),
                         planSha256=digest(fresh_request_wire(ranges)))


def read_result_acknowledgement(owner, selected, reference, clock_key, locator_key, original, authority, *,
                                rows=expected, batch_rows=False):
    owner.begin_read()
    try:
        return selected(owner._connection, reference, clock_key, locator_key, original, expected_rows=rows,
                        authority=authority, batch_rows=batch_rows)
    finally:
        owner.finish_read()


def read_fresh_terminal_ack(owner, selected, position, prior_commits, rows):
    """Measure the comparison's separate committed ACK read on the existing owner."""
    connection = owner._connection
    require(not connection.in_transaction, 'Fresh SQLite ACK read requires a closed write transaction')
    before = connection._transaction_epoch
    changes = connection.total_changes
    started = time.perf_counter_ns()
    ack = read_result_acknowledgement(owner, selected, position['ref'], position['clockKey'],
        position['locatorKey'], position['terminalAck'], position['resultAuthority'], rows=rows, batch_rows=True)
    ended = time.perf_counter_ns()
    boundaries = connection._transaction_epoch - before
    require(boundaries == 2 and not connection.in_transaction and connection.total_changes == changes,
            'Fresh SQLite ACK read did not close one read-only transaction')
    return ack, dict(priorCommits=prior_commits, transactionBoundaries=boundaries,
                     startedNs=str(started), endedNs=str(ended))


def prepare_retained_result_program(replay, raw, calls, transactions, files, needed_groups):
    from benchmark_python_fresh_payload import PHYSICAL_FILE_OWNER_TAPE

    return replay['prepare_replay'](raw, dict(issuance=[], publication=[], delivery=needed_groups, payloadOperations=files,
        fileOwnerTape=PHYSICAL_FILE_OWNER_TAPE, ownedReadTape=capture.OWNED_READ_TAPE, ownedReadTransactions=transactions,
        ownedReadCallsByScope=calls), sealed, retained_delivery=True)


_RESULT_WRITE_FENCE_RETURNS = {
    'first_metadata_fence_difference': None,
    'observe_installation_fences': (None, True),
}


def result_write_fence_plan(program, fences, writes):
    import benchmark_python_sqlite_status as status

    selected = [dict(checks=0, afterWrites=0) for _ in writes]
    group = written = 0
    for kind, *parts in program:
        if kind in ('insert', 'compare-replace', 'physical-capacity'):
            written += 1
        elif kind == 'commit':
            require(written == writes[group] and selected[group]['afterWrites'] > 0,
                    'Original Result group lacks a complete current fence after its writes')
            group += 1
            written = 0
        elif kind == 'owned-read' and parts[0] == 'write' and parts[1] in _RESULT_WRITE_FENCE_RETURNS:
            _, method, arguments, _, proof = capture.validate_owned_read(parts, 'write')
            if method == 'observe_installation_fences':
                require_installation_fence_observation(arguments, proof, fences, status)
            else:
                members, _ = arguments
                require(metadata_fence_members_match(members, fences) and proof == capture._physical_read_digest(None),
                        'Original Result write fence differs from the complete current Host binding')
            selected[group]['checks'] += 1
            selected[group]['afterWrites'] += int(written == writes[group])
    require(group == len(writes), 'Original Result fence plan did not cover both writes')
    return selected


def result_current_authority_rows(connection, reference, lineage, carrier, authority, verify):
    """Own fresh bounded metadata for the already verified original publication."""
    from benchmark_python_sqlite_status import READ, namespace_prefix

    scope = dict(authority_scope_cid=reference['authorityScopeCid'], namespace_id=reference['namespaceId'],
                 run_definition_cid=reference['runDefinitionCid'])
    index_key = digest(verify['wire'](dict(scope, version='actql-public-index-key/0.1')))
    _, index = verify['retained_publication_contract'](connection, carrier['indexCid'], 'public_index_entry_cid')
    request_id, attempt_id = (index[f'publication_{role}_cid'] for role in ('request', 'attempt'))
    _, request = verify['retained_publication_contract'](connection, request_id, 'publication_request_cid')
    _, attempt = verify['retained_publication_contract'](connection, attempt_id, 'publication_attempt_cid')
    _, binding = verify['retained_publication_contract'](connection, carrier['bindingCid'], 'durable_result_binding_cid')
    require(all(request[field] == value and index[field] == value for field, value in scope.items())
            and attempt['publication_request_cid'] == request_id
            and attempt['run_definition_cid'] == scope['run_definition_cid']
            and request['publication_policy_cid'] == authority['accountConfigurationCid']
            and request['publication_target_cid'] == binding['store_authority_cid']
            and request['inventory'] == [{'result_name': result_name,
                                          'result_definition_cid': binding['result_definition_cid']}],
            'Saved Result publication changed its committed scope, Account, target or named Result')
    origin = dict(publicationRequestCid=request_id, publicationAttemptCid=attempt_id,
                  publicationPolicyCid=request['publication_policy_cid'], publicationTargetCid=request['publication_target_cid'],
                  publicIndexEntryCid=carrier['indexCid'])
    keys = dict(run=lineage['run']['key'], submission=lineage['submission']['key'],
                indexPointer=namespace_prefix('public_index') + index_key,
                index=namespace_prefix('publication_contract') + carrier['indexCid'],
                runReceipt=namespace_prefix('publication_contract') + carrier['runReceiptCid'],
                binding=namespace_prefix('publication_contract') + carrier['bindingCid'],
                manifest=namespace_prefix('publication_contract') + carrier['manifestCid'],
                artifact=namespace_prefix('publication_contract') + carrier['artifactCid'],
                publicationRequest=namespace_prefix('publication_contract') + request_id,
                publicationAttempt=namespace_prefix('publication_contract') + attempt_id,
                payload=namespace_prefix('payload_record') + carrier['materialCid'])
    witnesses = {}
    for role, key in keys.items():
        row = connection.execute(READ, (key,)).fetchone()
        require(row is not None, f'Missing exact current SQLite Result authority row: {role}')
        generation, body = row
        require(type(generation) is int and generation >= 0 and type(body) is bytes and 0 < len(body) <= 1048576,
                'Invalid exact current SQLite Result authority row')
        witness = dict(key=key, generation=str(generation), bytes=len(body), bodySha256=digest(body),
                       exactReadSha256=result_row_digest(key, generation, body, 'scan_range'),
                       pointReadSha256=result_row_digest(key, generation, body, 'read_row'))
        witnesses[role] = witness
        if role == 'run':
            namespace, target, device, inode = json.loads(json.loads(body)['publication_binding'])
            require(namespace == reference['namespaceId'] and target == request['publication_target_cid']
                    and all(type(item) is str and item.isascii() and item.isdecimal() for item in (device, inode)),
                    'Saved Result original Run retained a different publication Store')
            origin['storeIdentity'] = dict(device=device, inode=inode)
    for name in ('run', 'submission'):
        witness = witnesses[name]
        require(witness['generation'] == lineage[name]['generation'] and witness['bodySha256'] == lineage[name]['sha256'],
                'Current Result authority changed its nominal Run or Submission')
    require(witnesses['indexPointer']['bodySha256'] == digest(carrier['indexCid'].encode('ascii'))
            and witnesses['payload']['bodySha256'] == carrier['sealedRecordSha256'],
            'Current Result authority changed its public index or sealed payload')
    return witnesses, origin


def result_row_digest(key, generation, body, method):
    row = (generation, body, 'blob', len(body))
    return capture._physical_read_digest((key, *row) if method == 'scan_range' else row)


_SAVED_COMPARISON_VALUES = {
    'matches_saved_delivery_source': (True, False),
    'first_publication_fence_difference': (None, 'changed', 'malformed'),
}


def require_saved_source_rows(arguments, authority_rows, *, exact):
    run, index = authority_rows['run'], authority_rows['indexPointer']
    run_binding, index_binding = arguments
    require(run_binding[:2] == (run['key'], int(run['generation']))
            and index_binding[:2] == (index['key'], int(index['generation']))
            and len(index_binding[2]) == index['bytes'] and digest(index_binding[2]) == index['bodySha256'],
            'Saved SQLite source check selected a foreign Run or index')
    if exact:
        require(len(run_binding[2]) == run['bytes'] and digest(run_binding[2]) == run['bodySha256'],
                'Saved SQLite source check changed the exact retained Run body')
    else:
        require(run_binding[2] == run['bytes'], 'Saved SQLite source check changed the retained Run extent')


def bind_saved_comparison_reads(events, authority_rows, publication_available):
    """Bind atomic Saved checks to the original positions and independent closed rows."""
    by_key = {row['key']: row for row in authority_rows.values()}
    contract_prefix = namespace_prefix('publication_contract')
    commits = 0
    selected = {}
    for kind, *parts in events:
        if kind == 'commit':
            commits += 1
        if kind != 'owned-read' or (parts[1] not in _SAVED_COMPARISON_VALUES
                                   and parts[1] != 'read_saved_target_body_bundle'):
            continue
        scope, method, arguments, _, proof = parts
        require(commits >= publication_available and scope in ('read', 'write'),
                'Saved SQLite comparison escaped its original published Run transaction')
        if method == 'read_saved_target_body_bundle':
            require_saved_source_rows(arguments[0], authority_rows, exact=True)
            continue  # The separately bound bundle return proves whether the source matched.
        if method == 'matches_saved_delivery_source':
            exact = len(arguments) == 1
            require_saved_source_rows(arguments[0] if exact else arguments, authority_rows, exact=exact)
        else:
            members, max_bytes = arguments
            keys = {key for key, _, _ in members}
            require(2 <= len(members) == len(keys) <= 16
                    and sum(83 + len(body) for _, _, body in members) <= 16384
                    and all(len(body) <= max_bytes and key.startswith(contract_prefix)
                            and re.fullmatch(r'sha256:[0-9a-f]{64}', key[len(contract_prefix):])
                            for key, _, body in members),
                    'Saved SQLite publication comparison changed its original bounded contract keys')
            for key, generation, body in members:
                closed = by_key.get(key)
                if closed is not None:
                    require(generation == int(closed['generation']) and len(body) == closed['bytes']
                            and digest(body) == closed['bodySha256'],
                            'Saved SQLite publication comparison changed a retained contract row')
        values = [value for value in _SAVED_COMPARISON_VALUES[method]
                  if capture._physical_read_digest(value) == proof]
        require(len(values) == 1, 'Foreign Saved SQLite comparison result proof')
        selected[method, proof] = values[0]
    return selected


def bind_body_bundle_returns(program, recorded):
    expected = {}
    require(type(recorded) is dict, 'Foreign original SQLite bundle returns')
    for kind, *parts in program:
        if kind != 'owned-read' or parts[1] not in capture.BODY_BUNDLE_METHODS:
            continue
        _, method, arguments, _, proof = capture.validate_owned_read(parts, parts[0])
        require(proof in recorded, 'Missing original SQLite bundle rows')
        original = recorded[proof]
        require((original is None and method == 'read_saved_target_body_bundle')
                or (type(original) in (list, tuple) and all(type(row) in (list, tuple) for row in original)),
                'Missing original SQLite bundle rows')
        rows = None if original is None else [tuple(row) for row in original]
        require(capture._owned_read_digest(method, rows, arguments) == proof,
                'Original SQLite bundle return does not match its recorded digest')
        expected[proof] = None if rows is None else tuple(sorted(rows, key=lambda row: row[0]))
    require(expected.keys() == recorded.keys(), 'Foreign or unused original SQLite bundle rows')
    return expected


def require_body_bundle_return(connection, method, observed, arguments, original):
    require(connection.in_transaction, 'SQLite bundle returned outside its original transaction')
    capture._bundled_read_evidence(method, observed, arguments)
    rows = None if observed is None else tuple(sorted(observed, key=lambda row: row[0]))
    require(rows == original,
            'SQLite bundle returned different original rows')


def require_saved_comparison_return(connection, observed, original):
    require(connection.in_transaction and type(observed) is type(original) and observed == original,
            'Saved SQLite comparison returned different original authority')


def result_write_readback_key(method, arguments, options):
    if method == 'scan_range' and options['exact']:
        return arguments[0]
    if method == 'read_row':
        return arguments[0]
    return None


def materialized_bundle_rows(arguments, rows):
    targets = arguments[-2]
    for ordinal, disposition, generation, _, _, body in (() if rows is None else rows):
        if disposition == 1 and body is not None:
            yield targets[ordinal][0], generation, body


def delivery_read_witnesses(method, arguments, options, proof, bundle_returns):
    if method in capture.BODY_BUNDLE_METHODS:
        for key, generation, body in materialized_bundle_rows(arguments, bundle_returns[proof]):
            yield key, result_row_digest(key, generation, body, 'read_row')
    else:
        key = result_write_readback_key(method, arguments, options)
        if key is not None:
            yield key, proof


_MATCHED_SAVED_SOURCE = capture._physical_read_digest(True)


def exact_saved_source_rows(method, arguments, proof, bundle_returns):
    # These two operations prove both original BLOB equalities at the SQLite
    # boundary without returning either source BLOB. The older extent check
    # and either operation's refused return prove no current source row.
    if method == 'matches_saved_delivery_source' and len(arguments) == 1 and proof == _MATCHED_SAVED_SOURCE:
        return arguments[0]
    if method == 'read_saved_target_body_bundle' and bundle_returns[proof] is not None:
        return arguments[0]
    return ()


def record_delivery_readback(connection, observed, parts, bundle_returns, readbacks, authority,
                             verified_rows, verified_authority):
    _, method, arguments, options, proof = parts
    if method in capture.BODY_BUNDLE_METHODS or method == 'matches_saved_delivery_source':
        if method in capture.BODY_BUNDLE_METHODS:
            # The executor has already compared the exact physical bundle.
            # Only materialized targets can discharge a staged row witness.
            for key, _, _ in materialized_bundle_rows(arguments, bundle_returns[proof]):
                if readbacks.get(key) == proof:
                    verified_rows.add(key)
                if authority.get(key) == (method, proof):
                    verified_authority.add(key)
        for key, _, _ in exact_saved_source_rows(method, arguments, proof, bundle_returns):
            if authority.get(key) == (method, proof):
                require(connection.in_transaction, 'Saved SQLite current source returned outside its original transaction')
                require(observed is True if method == 'matches_saved_delivery_source' else observed is not None,
                        'Saved SQLite current source refused its original Run or index')
                verified_authority.add(key)
        return
    key = result_write_readback_key(method, arguments, options)
    if readbacks.get(key) == proof and key not in verified_rows:
        require_result_write_readback(connection, observed, proof)
        verified_rows.add(key)
    if authority.get(key) == (method, proof) and key not in verified_authority:
        require_current_result_authority(connection, observed, proof)
        verified_authority.add(key)


def result_terminal_record_shared_with_head(staged):
    from benchmark_python_sqlite_status import namespace_prefix

    head_key, = (key for key in staged if key.startswith(namespace_prefix('delivery_record_head')))
    head_generation, body = staged[head_key]
    record = json.loads(body)
    record_key = namespace_prefix('publication_contract') + record['delivery_record_cid']
    require(head_generation == 1 and record['state'] == 'succeeded' and record['sequence'] == 1
            and head_key == namespace_prefix('delivery_record_head') + record['delivery_attempt_cid']
            and staged.get(record_key) == (0, body),
            'Original Result terminal contract and successor head differ')
    return record_key


def result_write_readback_plan(program, writes, bundle_returns):
    """Select the original staged row reads before each COMMIT, sharing the terminal head body."""
    selected = [dict() for _ in writes]
    group = 0
    staged = {}
    for kind, *parts in program:
        if kind in ('insert', 'compare-replace'):
            key, generation, body = parts[0], parts[-2], parts[-1]
            require(key not in staged, 'Original Result wrote the same row twice in one group')
            staged[key] = generation, body
        elif kind == 'commit':
            keys = set(staged)
            if group == 1:
                # Terminal currentness reads the successor body through its
                # head. The immutable contract stores the exact same bytes
                # and is read separately during durable acknowledgement.
                shared = result_terminal_record_shared_with_head(staged)
                keys.remove(shared)
                selected[group].pop(shared, None)
            require(len(staged) == writes[group] and selected[group].keys() == keys,
                    'Original Result did not read its staged delivery rows before COMMIT')
            group += 1
            staged.clear()
        elif kind == 'owned-read' and parts[0] == 'write' and len(staged) == writes[group]:
            _, method, arguments, options, proof = parts
            for key, observed in delivery_read_witnesses(method, arguments, options, proof, bundle_returns):
                if key not in staged or key in selected[group]:
                    continue
                generation, body = staged[key]
                point = 'scan_range' if method == 'scan_range' else 'read_row'
                if observed == result_row_digest(key, generation, body, point):
                    selected[group][key] = proof
    require(group == len(writes), 'Original Result readback missed a delivery write group')
    return selected


def result_current_authority_plan(program, writes, rows, bundle_returns):
    """Select one physical original for each authority row after staging in each write transaction."""
    by_key = {row['key']: row for row in rows.values()}
    require(len(by_key) == len(rows), 'Current Result authority reused an original row key')
    selected = [dict() for _ in writes]
    group = written = 0
    for kind, *parts in program:
        if kind in ('insert', 'compare-replace'):
            written += 1
        elif kind == 'commit':
            require(group < len(writes) and written == writes[group] and selected[group].keys() == by_key.keys(),
                    'Original Result missed a current authority row before COMMIT')
            group += 1
            written = 0
        elif kind == 'owned-read' and parts[0] == 'write' and written == writes[group]:
            _, method, arguments, options, proof = parts
            exact_source = ((key, result_row_digest(key, generation, body, 'read_row'))
                            for key, generation, body in exact_saved_source_rows(method, arguments, proof, bundle_returns))
            for key, observed in chain(delivery_read_witnesses(method, arguments, options, proof, bundle_returns), exact_source):
                if key not in by_key:
                    continue
                witness = by_key[key]
                expected = witness['exactReadSha256' if method == 'scan_range' else 'pointReadSha256']
                require(observed == expected, 'Original Result changed a current authority row before COMMIT')
                selected[group].setdefault(key, (method, proof))
    require(group == len(writes), 'Original Result authority missed a delivery write group')
    return selected


def result_write_readback_proof(plan):
    return [dict(rows=len(group), sharesTerminalRecordWithHead=index == 1,
                 evidenceSha256=digest(json.dumps(list(group.items()), separators=(',', ':')).encode()))
            for index, group in enumerate(plan)]


def require_result_write_readback(connection, observed, expected):
    require(connection.in_transaction and capture._physical_read_digest(observed) == expected,
            'Measured SQLite Result staged delivery row changed before COMMIT')


def require_current_result_authority(connection, observed, expected):
    require(connection.in_transaction and capture._physical_read_digest(observed) == expected,
            'Measured SQLite Result current authority row changed before COMMIT')


def require_result_write_fence(connection, observed, method='first_metadata_fence_difference'):
    expected = _RESULT_WRITE_FENCE_RETURNS[method]
    require(connection.in_transaction and type(observed) is type(expected) and observed == expected
            and (observed is None or observed[1] is True),
            'Measured SQLite Result write fence changed before COMMIT')


def write_result_control_position(workspace, iteration, raw, bundle_returns, **facts):
    path = workspace/f'result-position-{iteration}.json'
    if bundle_returns:
        _, proof = write_fresh_tape(path, dict(program=raw, bodyBundles=bundle_returns))
        return dict(iteration=iteration, inputSha256=proof, bodyBundleReturns=True, **facts)
    body = json.dumps(raw, separators=(',', ':'), default=lambda body: {'sqliteBlob': body.hex()}).encode()
    require(0 < len(body) <= 16 * 1024**2, 'Unbounded original SQLite Result position program')
    with path.open('xb') as output:
        output.write(body)
    return dict(iteration=iteration, inputSha256=digest(body), **facts)


def read_result_control_position(path, position):
    if position.get('bodyBundleReturns') is True:
        recorded = read_fresh_tape(path, position['inputSha256'])
        require(set(recorded) == {'program', 'bodyBundles'} and recorded['bodyBundles'],
                'Missing original SQLite Result bundle record')
        return recorded['program'], recorded['bodyBundles']
    with path.open('rb') as source:
        raw = source.read(16 * 1024**2 + 1)
    require(0 < len(raw) <= 16 * 1024**2 and digest(raw) == position['inputSha256'],
            'SQLite Result position changed its frozen input')
    return json.loads(raw, object_hook=lambda value: bytes.fromhex(value['sqliteBlob'])
                      if set(value) == {'sqliteBlob'} else value), {}


def closed_result_store_identity(path):
    metadata = path.lstat()
    require(path.resolve(strict=True) == path and stat.S_ISREG(metadata.st_mode)
            and metadata.st_uid == os.getuid() and metadata.st_nlink == 1 and metadata.st_mode & 0o077 == 0
            and not any(os.path.lexists(str(path)+suffix) for suffix in ('-wal', '-shm', '-journal')),
            'Expected the original private closed SQLite Result Store')
    return dict(device=str(metadata.st_dev), inode=str(metadata.st_ino))


def replace_closed_result_bytes(destination, source, identity, sha, status):
    require(closed_result_store_identity(destination) == identity and status.digest(source) == sha,
            'SQLite Result Store rewind or restore received different original bytes')
    with source.open('rb') as before, os.fdopen(os.open(destination, os.O_RDWR | os.O_NOFOLLOW), 'r+b') as after:
        fd = os.fstat(after.fileno())
        require((str(fd.st_dev), str(fd.st_ino)) == (identity['device'], identity['inode']),
                'SQLite Result Store pathname changed before restoring bytes')
        shutil.copyfileobj(before, after)
        after.truncate()
        after.flush()
        os.fsync(after.fileno())
    require(closed_result_store_identity(destination) == identity and status.digest(destination) == sha,
            'SQLite Result Store rewind or restore did not preserve its inode and expected bytes')


@contextmanager
def rewind_private_result_store(workspace, database, snapshot, original_sha, snapshot_sha, status):
    scratch = workspace.lstat()
    require(workspace.resolve(strict=True) == workspace and stat.S_ISDIR(scratch.st_mode)
            and scratch.st_uid == os.getuid() and scratch.st_mode & 0o077 == 0
            and database.is_relative_to(workspace/'state')
            and snapshot in (workspace/'result-sampling.sqlite3', workspace/'fresh-sampling.sqlite3')
            and snapshot.resolve(strict=True) == snapshot and status.digest(database) == original_sha,
            'SQLite Result rewind requires a fresh private fixture and sealed original Store')
    identity = closed_result_store_identity(database)
    preserved = workspace/'result-closed-original.sqlite3'
    with database.open('rb') as before, preserved.open('xb') as after:
        shutil.copyfileobj(before, after)
        after.flush()
        os.fsync(after.fileno())
    require(closed_result_store_identity(database) == identity and status.digest(preserved) == original_sha,
            'Original closed SQLite Result Store could not be preserved for restoration')
    try:
        replace_closed_result_bytes(database, snapshot, identity, snapshot_sha, status)
        yield identity
    except BaseException as original:
        try:
            replace_closed_result_bytes(database, preserved, identity, original_sha, status)
        except Exception as restore_error:
            original.add_note('Private SQLite Result Store restoration failed: ' + str(restore_error))
        raise
    else:
        replace_closed_result_bytes(database, preserved, identity, original_sha, status)


def measure_owned_result_control(specification, output):
    import benchmark_python_sqlite_status as status
    from actql_sdk import _local_storage_physical as sdk

    no_hooks()
    directory = specification.parent
    require(specification == directory/'needed-result.json' and specification.resolve(strict=True) == specification
            and output == directory/'needed-result-receipt.json' and not output.exists(),
            'Expected original private SQLite Result control paths')
    with specification.open('rb') as file:
        contents = file.read(1024**2 + 1)
    require(0 < len(contents) <= 1024**2, 'Unbounded original SQLite Result control')
    control = json.loads(contents)
    purpose, package_version = control['purpose'], version('actql')
    require(purpose in ('diagnostic', 'release-control') and package_version == control['packageVersion']
            and (purpose != 'release-control' or package_version == '0.0.3')
            and len(control['positions']) == (release_sqlite_sample_count if purpose == 'release-control' else 3),
            'SQLite Result timing requires its exact installed version and population')
    snapshot = directory/'result-sampling.sqlite3'
    original = directory/'state'/control['database']
    state = directory/'state'
    require(snapshot.resolve(strict=True) == snapshot and status.digest(snapshot) == control['snapshotSha256']
            and original.resolve(strict=True) == original and original.is_relative_to(state)
            and closed_result_store_identity(original) == control['storeIdentity']
            and status.digest(original) == control['snapshotSha256']
            and control['environment'] == status.measured_environment() and control['sqliteVersion'] == sqlite3.sqlite_version
            and Path(sdk.__file__).is_relative_to(Path(sys.prefix))
            and not hasattr(sdk._TrackedSQLiteConnection, '_actql_structural_capture'),
            'SQLite Result timing changed the original uninstrumented installation or snapshot')
    carrier = control['carrier']
    path = state/'source'/'results'/('payload-' + carrier['materialCid'][7:])
    require(path.resolve(strict=True) == path and status.digest(path) == carrier['physicalSha256'],
            'SQLite Result timing changed the original sealed carrier')
    area, area_identity = retained_allocation_area(original, path, carrier, status)
    replay = runpy.run_path(str(scripts/'benchmark-python-sqlite-fresh-run.py'))
    verify = runpy.run_path(str(scripts/'benchmark-ordinary-processes.py'))
    collector = runpy.run_path(str(scripts/'collect-python-sqlite-controls.py'))
    conditions = {key: control[key] for key in ('settings', 'connectionConditions')}
    samples = []
    reference = control['reference']
    limits = control['retainedLimits']
    required = casebook['sqliteDurableWork']['delivery']
    write_groups = [required[0] | required[1], required[2]]

    with reopen_installed_host(state) as installation, installation._store._lock:
        store, host_binding = installation._store, installation.binding
        connection, owner = store._connection, store._physical
        files = host_file_custody(host_binding, status)
        identity = closed_result_store_identity(original)
        physical_generation = tuple(map(str, store.observe_generation()))
        require(type(connection) is sdk._TrackedSQLiteConnection and connection._closed_eligible()
                and type(owner) is sdk._SQLiteByteDatabase and owner._connection is connection
                and owner._ordinary_catalog is True and owner._retained_limits == (None if limits is None else tuple(limits))
                and store._physical_path.resolve(strict=True) == original and host_binding._store is store
                and identity == control['storeIdentity'] == control['storedPublication']['storeIdentity']
                and physical_generation == (identity['device'], identity['inode'])
                and files == control['fileCustody'] and sqlite_conditions(connection, Path(sdk.__file__).parent.parent) == conditions
                and status.current_fence_metadata(connection, host_binding) == control['currentFences']
                and connection.total_changes == 0,
                'SQLite Result timing changed the original Host files, Store or journal fences')
        current_authority, account = current_result_authority(installation, reference, control['currentFences'], status)
        run_key = 'namespace:11:client_runs:' + control['resultAuthority']['requestScopeCid']
        _, run_body = connection.execute(status.READ, (run_key,)).fetchone()
        authority = verify['retained_result_authority'](run_body, reference, current_authority)
        require(authority == control['resultAuthority'] and connection.total_changes == 0,
                'SQLite Result timing changed the current Account or original read policy')
        account_entries = prepare_standard_saved_result_account(account, authority, result_name)
        require(account == control['account'], 'Measured SQLite Result selected a foreign current Account')
        current_rows = control['currentAuthorityRows']
        authority_digest = digest(verify['wire'](current_rows))
        for index, position in enumerate(control['positions']):
            slot = directory/f'result-position-{index}.json'
            require(position['iteration'] == index and slot.resolve(strict=True) == slot,
                    'Foreign original SQLite Result position')
            tape, bundle_returns = read_result_control_position(slot, position)
            program, writes = prepare_retained_result_program(replay, tape, position['calls'], position['readTransactions'],
                                                               position['files'], write_groups)
            require(retained_program_digest(program) == position['programSha256']
                    and replay['durable_state_digest'](connection) == position['beforeSha256']
                    and retained_delivery_count(connection, status) == index + 1,
                    'SQLite Result timing started on a different retained position')
            fence_plan = result_write_fence_plan(program, control['currentFences'], writes)
            body_bundle_returns = bind_body_bundle_returns(program, bundle_returns)
            readback_plan = result_write_readback_plan(program, writes, body_bundle_returns)
            readback_proof = result_write_readback_proof(readback_plan)
            authority_plan = result_current_authority_plan(program, writes, current_rows, body_bundle_returns)
            saved_comparisons = bind_saved_comparison_reads(program, current_rows, 0)
            require(fence_plan == position['writeFenceChecks'] and readback_proof == position['writeReadback']
                    and [len(group) for group in authority_plan] == position['writeAuthorityChecks'],
                    'Measured SQLite Result changed the original fences, staged rows or authority plan')
            written_through_group = [sum(writes[:group + 1]) for group in range(len(writes))]
            fence_checks = [dict(checks=0, afterWrites=0) for _ in writes]
            verified_rows = [set() for _ in writes]
            verified_authority = [set() for _ in writes]
            committed = 0
            checked = []
            authority_checks = []
            sink_proof = None

            def materialize(body, expected_delivery):
                nonlocal sink_proof
                sink_proof = materialize_result_sink(body, expected_delivery)
                return sink_proof['wireSha256']

            def check_files(boundary):
                require(len(checked) < len(result_host_boundaries) and boundary == result_host_boundaries[len(checked)],
                        'SQLite Result physical Host file checks changed order')
                write_checkpoint = boundary in ('before-first-commit', 'before-terminal-commit')
                require(host_binding._store is store and store._connection is connection and store._physical is owner
                        and (not write_checkpoint or connection.in_transaction),
                        'SQLite Result Host check escaped the original SQLite connection or write transaction')
                check_installed_host_files(installation)
                # A current Host file check fences the admitted fixed Account.
                # Repeat the effective decision at each byte/commit/close cut.
                decisions = authorize_standard_saved_result(account_entries, result_name)
                authority_checks.append(dict(boundary=boundary, decisions=decisions))
                checked.append(boundary)

            def execute(connection, kind, parts, owner):
                nonlocal committed
                if kind == 'owned-read':
                    scope, method, arguments, options, original_read = parts
                    observed = getattr(owner, method)(*arguments, **options)
                    if method in capture.BODY_BUNDLE_METHODS:
                        require_body_bundle_return(connection, method, observed, arguments, body_bundle_returns[original_read])
                    elif method in _SAVED_COMPARISON_VALUES:
                        require_saved_comparison_return(connection, observed, saved_comparisons[method, original_read])
                    if scope == 'write':
                        after_writes = connection.total_changes - changes == written_through_group[committed]
                        if method in _RESULT_WRITE_FENCE_RETURNS:
                            require_result_write_fence(connection, observed, method)
                            selected = fence_checks[committed]
                            selected['checks'] += 1
                            selected['afterWrites'] += int(after_writes)
                        elif after_writes:
                            record_delivery_readback(connection, observed, parts, body_bundle_returns,
                                readback_plan[committed], authority_plan[committed], verified_rows[committed],
                                verified_authority[committed])
                    return
                if kind == 'commit':
                    require(fence_checks[committed] == fence_plan[committed]
                            and verified_rows[committed] == readback_plan[committed].keys()
                            and verified_authority[committed] == authority_plan[committed].keys(),
                            'Measured SQLite Result would COMMIT without its original fences, staged rows and authority')
                    check_files('before-first-commit' if committed == 0 else 'before-terminal-commit')
                replay['execute_sqlite_replay_event'](connection, kind, parts, owner)
                if kind == 'commit':
                    committed += 1

            changes, cpu = connection.total_changes, resource.getrusage(resource.RUSAGE_SELF)
            started = time.perf_counter_ns()
            delivered = replay_retained_delivery(owner, program, path, carrier, area, area_identity, execute,
                                                 before_carrier=lambda: check_files('before-carrier'), materialize=materialize)
            ack = read_result_acknowledgement(owner, verify['retained_delivery_position'], reference,
                                              position['clockKey'], position['locatorKey'], position['terminalAck'], authority)
            check_files('after-carrier-close')
            ended = time.perf_counter_ns()
            public_sink = position['publicSink']
            require(sink_proof == dict(wireBytes=sum(event['bytes'] for event in public_sink['data']),
                        wireSha256=public_sink['data'][-1]['sha256'], rows=public_sink['returned']['rows'],
                        rowsSha256=public_sink['returned']['rowsSha256'], retainedBytes=public_sink['returned']['retainedBytes'])
                    and ack['attemptIdSha256'] == public_sink['returned']['attemptIdSha256']
                    and public_sink['terminal']['sha256'] == digest(result_terminal_marker),
                    'Timed SQLite Result materialization differs from its original public reader')
            cpu_after = resource.getrusage(resource.RUSAGE_SELF)
            require(ended > started and delivered == position['deliveredSha256'] and not connection.in_transaction
                    and committed == len(writes)
                    and tuple(checked) == result_host_boundaries and connection.total_changes - changes == sum(writes)
                    and replay['durable_state_digest'](connection) == position['afterSha256']
                    and retained_delivery_count(connection, status) == index + 2,
                    'SQLite Result timing changed the original delivered bytes or committed position')
            samples.append(dict(iteration=index, startedNs=str(started), endedNs=str(ended), wallNs=ended-started,
                cpuUserUs=round((cpu_after.ru_utime-cpu.ru_utime)*1e6), cpuSystemUs=round((cpu_after.ru_stime-cpu.ru_stime)*1e6),
                programSha256=position['programSha256'], beforeSha256=position['beforeSha256'],
                afterSha256=position['afterSha256'], deliveredSha256=delivered,
                custodySha256=ack['custodySha256'], durableWritesByGroup=writes, hostFileChecks=checked,
                terminalAuthority=ack['authority'], publicSink=sink_proof, writeFenceChecks=fence_checks,
                writeReadback=readback_proof, writeAuthorityChecks=list(map(len, verified_authority)),
                accountChecks=authority_checks))
        durable_writes = sum(sum(sample['durableWritesByGroup']) for sample in samples)
        require(connection._closed_eligible() and connection.total_changes == durable_writes
                and host_file_custody(host_binding, status) == files,
                'SQLite Result timing changed the original Host, durable writes or trace conditions')
    collector['require_closed_connection'](connection)
    closed_replay = status.digest(original)
    require(replay['snapshot_state_digest'](original) == samples[-1]['afterSha256']
            and closed_result_store_identity(original) == identity
            and status.digest(snapshot) == control['snapshotSha256'],
            'SQLite Result timing changed its closed replay state or sealed input')
    no_hooks()
    receipt = dict(kind='ordinary-python-sqlite-result-child/9', purpose=purpose, acceptanceEligible=False,
        profiled=False, firstClose=True, pid=os.getpid(), clock=status_sample_clock, packageVersion=package_version,
        originalRun=reference, specificationSha256=digest(contents), snapshotSha256=control['snapshotSha256'],
        hostCurrent=dict(files=files, firstClose=True, durableWrites=durable_writes, sameConnection=True,
                         storeIdentity=identity, initialDatabaseSha256=control['snapshotSha256'],
                         closedReplayDatabaseSha256=closed_replay),
        resultAuthority=authority, currentAuthorityRowsSha256=authority_digest,
        accountSha256=digest(account.encode('utf-8')), storedPublication=control['storedPublication'], samples=samples,
        **{key: control[key] for key in ('source', 'platform', 'cohortSha256', 'stageSha256',
            'moduleSha256', 'imageSha256', 'fixtureSha256', 'environment', 'sqliteVersion', 'settings', 'connectionConditions')})
    with output.open('x') as destination:
        json.dump(receipt, destination, separators=(',', ':'))


def capture_retained_result(projected, workspace, facts, *, release_population=False, measure_result=False):
    package_version = version('actql')
    require(not release_population or package_version == '0.0.3',
            'Release SQLite Result population requires the selected v0.0.3 installation')
    population = release_sqlite_sample_count if release_population else 3
    from actql import Client
    from actql_sdk import _local_storage_physical as owner_module
    import benchmark_python_sqlite_status as status

    collector = runpy.run_path(str(scripts/'collect-python-sqlite-controls.py'))
    verify = runpy.run_path(str(scripts/'benchmark-ordinary-processes.py'))
    replay = runpy.run_path(str(scripts/'benchmark-python-sqlite-fresh-run.py'))
    fixture = verify['python_operation_case']('warm-result')
    state, snapshot = workspace/'state', workspace/'result-replay.sqlite3'
    reduced = workspace/'result-reduced.sqlite3'
    sampling = workspace/'result-sampling.sqlite3'
    sampling_positions = []
    positions = []
    delivery = casebook['sqliteDurableWork']['delivery']
    needed_groups = [delivery[0] | delivery[1], delivery[2]]
    with Client.open(state_dir=state) as client:
        installation, connection, database = collector['ordinary_storage'](client, state)
        original_owner = installation._store._physical
        require(Path(owner_module.__file__).is_relative_to(projected) and
                owner_module._TrackedSQLiteConnection._actql_structural_capture is capture and
                type(original_owner) is owner_module._SQLiteByteDatabase and
                original_owner._connection is connection and original_owner._ordinary_catalog is True,
                'Expected the exact staged ordinary SQLite ByteDatabase')
        execution = collector['completed_seed'](client, verify['python_operation_case'](operation))
        reference = dict(execution.ref)
        conditions = sqlite_conditions(connection, projected)
        fences = status.current_fence_metadata(connection, installation.binding)
        file_custody = host_file_custody(installation.binding, status) if measure_result else None
        current_authority = account = None
        if measure_result:
            current_authority, account = current_result_authority(installation, reference, fences, status)
            entries = prepare_standard_saved_result_account(account, current_authority, result_name)
            authorize_standard_saved_result(entries, result_name)
        for destination in (snapshot, reduced, sampling) if measure_result else (snapshot, reduced):
            with closing(sqlite3.connect(destination)) as saved:
                connection.backup(saved)
        before = replay['durable_state_digest'](connection)
        initial_state = before
        before_count = retained_delivery_count(connection, status)
        require(before_count == 1, 'Expected one original seed Result acknowledgement')
        for iteration in range(population):
            timeline, reads = [], []
            body_bundles = {} if measure_result else None
            with capture.read_statements(connection) as statements, capture.write_groups(
                    connection, timeline, reads=reads, replay_reads=True, body_bundle_returns=body_bundles,
                    current_binding=installation.binding, result_sink=measure_result) as (groups, current):
                result = execution.result(result_name).all()
            current_files, file_identities = current
            physical_events = (event for event in timeline if event[0] == 'file')
            status.bind_current_file_reads(current_files, file_identities, physical_events)
            after = replay['durable_state_digest'](connection)
            after_count = retained_delivery_count(connection, status)
            require(dict(execution.ref) == reference and result == expected and groups == needed_groups and after != before and
                    before_count == iteration + 1 and after_count == before_count + 1 and
                    status.current_fence_metadata(connection, installation.binding) == fences,
                    'Saved Result differs from its original Run, typed rows or required delivery writes')
            positions.append((timeline, reads, statements.facts(), before, after, current_files, before_count, after_count,
                              body_bundles))
            before, before_count = after, after_count
        require(not measure_result or host_file_custody(installation.binding, status) == file_custody,
                'Original public Result changed the Host files before first close')
    collector['require_closed_connection'](connection)
    closed = closed_ack_evidence(state, database, [reference], [1 + len(positions)], verify, current_authority=current_authority)
    original = closed['originals'][0]
    authority = original.get('authority')
    current_rows = original.get('currentAuthorityRows')
    stored_publication = original.get('storedPublication')
    carrier = original['carrier']
    path = collector['select_payload'](state, database, reference, sealed, 1)
    area, area_identity = retained_allocation_area(database, path, carrier, status)
    initial = {attempt['attemptCid']: attempt for attempt in original['attempts']}
    results = []
    with ExitStack() as connections:
        physical, selected_connection = [
            connections.enter_context(closing(status.open_under_observed_settings(
                destination, conditions, readonly=False, factory=owner_module._TrackedSQLiteConnection)[0]))
            for destination in (snapshot, reduced)
        ]
        owner = open_replay_owner(physical, owner_module, original_owner._retained_limits, original_owner._ordinary_catalog)
        selected_owner = open_replay_owner(selected_connection, owner_module, original_owner._retained_limits,
                                           original_owner._ordinary_catalog)
        for iteration, position in enumerate(positions):
            timeline, reads, statements, before, after, current_files, before_count, after_count, body_bundles = position
            raw, files, file_checks, sink_events, precommit = retained_delivery_program(timeline, carrier, area_identity)
            require(all(sum(check[role] for check in file_checks) == group['observations']
                        for role, group in current_files['groups'].items()),
                    'Original Result Host file observations differ from their physical boundaries')
            locator, = [event for event in raw if event[0] == 'insert' and
                         event[1].startswith(status.namespace_prefix('delivery_attempt'))]
            clock_key, = [event[1] for event in raw if event[0] == 'insert' and
                           event[1].startswith(status.namespace_prefix('client_local_read_evidence'))]
            attempt = initial.pop(bytes.fromhex(locator[3]).decode('ascii'))
            if measure_result:
                require(len(sink_events) >= 4 and attempt['attemptIdSha256'] == locator[1].rsplit(':', 1)[1],
                        'Original public Result did not retain its own reader and terminal events')
                public_sink = observed_result_sink(sink_events, attempt, verify['wire'])
                expected_precommit = [dict(phase=phase, priorCommits=ordinal, preparedWrites=sum(group.values()), origin='saved')
                    for ordinal, (phase, group) in enumerate(zip(('first', 'terminal'), needed_groups, strict=True))]
                require(precommit == expected_precommit,
                        'Public Result did not complete both original precommit validations in write order')
            calls = dict(Counter(row['transactionScope'] for row in reads))
            transactions = sum(event == ['begin-read'] for event in raw)
            program, write_counts = prepare_retained_result_program(replay, raw, calls, transactions, files, needed_groups)
            require(replay['durable_state_digest'](physical) == before
                    and retained_delivery_count(physical, status) == before_count,
                    'SQLite Saved control started on a different retained position')
            with capture.read_statements(physical) as replayed:
                delivered = replay_retained_delivery(owner, program, path, carrier, area, area_identity,
                                                      replay['execute_sqlite_replay_event'])
            require(replayed.facts() == statements and replay['durable_state_digest'](physical) == after
                    and retained_delivery_count(physical, status) == after_count,
                    'SQLite Saved control did not reproduce the required work or committed bytes')
            selected_raw, removed = omit_repeated_owned_reads(raw)
            selected_calls = dict(Counter(event[1] for event in selected_raw if event[0] == 'owned-read'))
            selected_program, selected_writes = prepare_retained_result_program(
                replay, selected_raw, selected_calls, transactions, files, needed_groups)
            require(selected_writes == write_counts, 'Selected SQLite Result program changed the original writes')
            require(replay['durable_state_digest'](selected_connection) == before
                    and retained_delivery_count(selected_connection, status) == before_count,
                    'SQLite Result replay without repeated reads started on a different position')
            with capture.read_statements(selected_connection) as selected_reads:
                selected_delivery = replay_retained_delivery(selected_owner, selected_program, path, carrier, area,
                                                              area_identity, replay['execute_sqlite_replay_event'])
            require(selected_delivery == delivered and replay['durable_state_digest'](selected_connection) == after
                    and retained_delivery_count(selected_connection, status) == after_count,
                    'SQLite Result replay without repeated reads changed the delivered or committed original')
            with capture.read_statements(selected_connection) as terminal_reads:
                terminal_ack = read_result_acknowledgement(
                    selected_owner, verify['retained_delivery_position'], reference, clock_key, locator[1], attempt, authority)
            terminal_census = terminal_reads.facts()
            require(terminal_census['count'] == 8 and not selected_connection.in_transaction,
                    'SQLite Result did not read back its eight original terminal records')
            selected_census = selected_reads.facts()
            require(selected_census['count'] <= statements['count'],
                    'SQLite Result replay without repeated reads added a result-bearing statement')
            selected_digest = retained_program_digest(selected_program)
            if measure_result:
                write_fences = result_write_fence_plan(selected_program, fences, selected_writes)
                bundle_returns = bind_body_bundle_returns(selected_program, body_bundles)
                write_readback = result_write_readback_proof(
                    result_write_readback_plan(selected_program, selected_writes, bundle_returns))
                authority_checks = [len(group) for group in result_current_authority_plan(
                    selected_program, selected_writes, current_rows, bundle_returns)]
                sampling_positions.append(write_result_control_position(workspace, iteration, selected_raw, bundle_returns,
                    programSha256=selected_digest, beforeSha256=before, afterSha256=after, calls=selected_calls,
                    readTransactions=transactions, files=files, clockKey=clock_key, locatorKey=locator[1],
                    terminalAck=attempt, deliveredSha256=delivered, publicSink=public_sink,
                    writeFenceChecks=write_fences, writeReadback=write_readback, writeAuthorityChecks=authority_checks))
            results.append(dict(iteration=iteration, beforeSha256=before, afterSha256=after,
                                deliveriesBefore=before_count, deliveriesAfter=after_count,
                                ownedReadTransactions=transactions, ownedReadCallsByScope=calls,
                                durableWritesByGroup=write_counts, writeRoles=needed_groups,
                                originalOwnerReadGroups=summarize_original_reads(reads),
                                originalReadStatementCensus=statements, readStatementCensus=replayed.facts(),
                                replayTapeSha256=retained_program_digest(program),
                                reducedReadReplay=dict(programSha256=selected_digest,
                                  beforeSha256=before, afterSha256=after, deliveredSha256=selected_delivery,
                                  ownedReadCallsByScope=selected_calls, removedReadCallsByScope=removed,
                                  readStatementCensus=selected_census),
                                fileReads=files, currentFiles=current_files,
                                **({'currentFileBoundaries': file_checks, 'publicSink': public_sink,
                                    'productPrecommit': precommit, 'writeFenceChecks': write_fences,
                                    'writeReadback': write_readback, 'writeAuthorityChecks': authority_checks}
                                   if measure_result else {}),
                                terminalReadback=dict(acknowledgement=terminal_ack, readStatementCensus=terminal_census),
                                terminalAck=attempt, deliveredSha256=delivered))
    collector['require_closed_connection'](physical)
    collector['require_closed_connection'](selected_connection)
    seed, = initial.values()
    require(replay['snapshot_state_digest'](snapshot) == replay['snapshot_state_digest'](reduced)
            == replay['snapshot_state_digest'](database) == results[-1]['afterSha256']
            and status.digest(database) == closed['databaseSha256'] and carrier['physicalSha256'] == digest(path.read_bytes()),
            'Original closed Saved Result changed during replay')
    no_hooks()
    report = dict(kind='ordinary-python-owned-result-replay/16' if measure_result else 'ordinary-python-owned-result-replay/5',
                **facts, interpreter=sys.executable,
                operation='warm-result', fixtureSha256=digest(verify['wire'](fixture)),
                packageVersion=package_version, purpose='release-population' if release_population else 'diagnostic',
                mode='untimed owner observation', acceptanceEligible=False, firstClose=True, replayFirstClose=True,
                reducedReplayFirstClose=True,
                initialStateSha256=initial_state, finalStateSha256=results[-1]['afterSha256'],
                closedDatabaseSha256=closed['databaseSha256'], originalRun=reference, carrier=carrier,
                seedAcknowledgement=seed, terminalAcknowledgements=closed['terminalAcknowledgements'],
                sqliteVersion=sqlite3.sqlite_version, connectionConditions=conditions, currentFences=fences, positions=results)
    if measure_result:
        envelope = dict(**facts, **conditions, purpose='release-control' if release_population else 'diagnostic',
                        packageVersion=package_version, fixtureSha256=report['fixtureSha256'],
                        database=str(database.relative_to(state)), closedDatabaseSha256=closed['databaseSha256'],
                        environment=status.measured_environment(), sqliteVersion=sqlite3.sqlite_version,
                        retainedLimits=original_owner._retained_limits, reference=reference, carrier=carrier,
                        positions=sampling_positions, snapshotSha256=status.digest(sampling),
                        fileCustody=file_custody, currentFences=fences, resultAuthority=authority,
                        currentAuthorityRows=current_rows, account=account, storedPublication=stored_publication)
        report['resultAuthority'] = authority
        report['currentAuthorityRows'] = current_rows
        report['storedPublication'] = stored_publication
        report['account'] = account
        report['currentFileOwnersSha256'] = file_custody['ownerSha256']
        with rewind_private_result_store(workspace, database, sampling, closed['databaseSha256'],
                                         envelope['snapshotSha256'], status) as identity:
            envelope['storeIdentity'] = identity
            wait, text, received = wait_sqlite_control('result', workspace/'needed-result.json',
                workspace/'needed-result-receipt.json', sampling, envelope, status, 256 * 1024)
            replayed_sha = status.digest(database)
            require(received['hostCurrent']['closedReplayDatabaseSha256'] == replayed_sha
                    and closed_result_store_identity(database) == identity,
                    'SQLite Result child did not return its verified closed same-Store replay')
        restored_sha = status.digest(database)
        require(restored_sha == closed['databaseSha256'] and closed_result_store_identity(database) == identity,
                'Original SQLite Result Store did not return from same-Store timing')
        report['sameStoreRestore'] = dict(storeIdentity=identity, snapshotSha256=envelope['snapshotSha256'],
                                          closedReplayDatabaseSha256=replayed_sha, restoredDatabaseSha256=restored_sha)
        report['matchedResultControl'] = dict(kind='ordinary-python-sqlite-result-control/1', wait=wait, receiptText=text)
    return report


def fresh_epoch_successor(before, after, timeline, key):
    current = before
    for family, _, event, *_ in timeline:
        if family != 'sqlite' or len(event) < 2 or event[1] != key:
            continue
        require(event[0] == 'compare-replace' and len(event) == 5 and event[2] == int(current['generation'])
                and event[3] == event[2] + 1, 'Fresh Run changed Submission clock custody outside its original CAS')
        body = bytes.fromhex(event[4])
        current = dict(generation=str(event[3]), length=len(body), sha256=digest(body))
    require(current == after, 'Fresh Run Submission clock changed outside its original committed positions')
    return dict(before=before, after=after)


def write_fresh_tape(path, raw):
    blobs = {}

    def reference(body):
        require(type(body) is bytes, 'Foreign fresh SQLite tape binding')
        return {'sqliteBlobRef': blobs.setdefault(body, len(blobs))}

    position = json.dumps(raw, separators=(',', ':'), default=reference).encode()
    blob_table = json.dumps([blob.hex() for blob in blobs], separators=(',', ':')).encode()
    body = blob_table + b'\n' + position
    require(0 < len(body) <= 16 * 1024**2, 'Unbounded fresh SQLite position program')
    with path.open('xb') as output:
        output.write(body)
    return path, digest(body)


def read_fresh_tape(path, expected_digest):
    require(path.resolve(strict=True) == path, 'Foreign SQLite fresh tape path')
    with path.open('rb') as file:
        tape = file.read(16 * 1024**2 + 1)
    require(0 < len(tape) <= 16 * 1024**2 and digest(tape) == expected_digest,
            'Fresh SQLite position changed its frozen input')
    table, separator, position = tape.partition(b'\n')
    require(separator and table and position, 'Missing shared fresh SQLite tape bindings')
    bindings = json.loads(table)
    require(type(bindings) is list and all(type(value) is str for value in bindings),
            'Foreign shared fresh SQLite tape bindings')
    blobs = tuple(bytes.fromhex(value) for value in bindings)
    used = set()

    def replace_reference(value):
        if set(value) != {'sqliteBlobRef'}:
            return value
        index = value['sqliteBlobRef']
        require(type(index) is int and 0 <= index < len(blobs), 'Foreign fresh SQLite tape binding reference')
        used.add(index)
        return blobs[index]

    decoded = json.loads(position, object_hook=replace_reference)
    require(len(used) == len(set(blobs)) == len(blobs), 'Unused or duplicated shared fresh SQLite tape binding')
    return decoded


def fresh_replay_request_inputs(events, namespace_prefix):
    # Select the original insertions before starting the clock. Parsing and construction are timed.
    submission_prefix = namespace_prefix('client_submitted_intents')
    run_prefix = namespace_prefix('client_runs')
    submission, run = [], []
    commits = 0
    for kind, *parts in events:
        if kind == 'insert':
            key, _, body = parts
            if key.startswith(submission_prefix):
                submission.append((commits, key, body))
            if key.startswith(run_prefix):
                run.append((commits, key, body))
        elif kind == 'commit':
            commits += 1
    (submitted, submission_key, submission_body), = submission
    (issued, run_key, run_body), = run
    require(submitted < issued, 'Fresh SQLite Run issuance did not follow original Submission persistence')
    return issued, submission_key, submission_body, run_key, run_body


def fresh_write_span(events, start, count):
    commits = 0
    first = None
    for index, event in enumerate(events):
        if event[0] == 'begin' and commits == start:
            first = index
        elif event[0] == 'commit':
            commits += 1
            if commits == start + count:
                require(first is not None, 'Fresh SQLite did not open its original write transaction')
                return first, index + 1
    raise ValueError('Fresh SQLite missed its original commit')


def fresh_write_file_checks(commit, file_checks, prewrite_files):
    full = next((check for check in file_checks if check['afterCommits'] == commit
                 and check['transactionScope'] == 'write'), None)
    before = prewrite_files.get(str(commit), {})
    require(full is not None and set(before) == {'source', 'state'}
            and all(0 < before[role] <= full[role] for role in before),
            'Original SQLite write lacks its current Host file checks before mutation')
    after = {role: full[role] - before[role] for role in before}
    require(bool(after['source']) == bool(after['state']), 'Original SQLite write lost a post-write Host file receiver')
    return dict(beforeFiles=before, afterFiles=after)


def fresh_issuance_authority_plan(events, groups, fences, epoch_before, file_checks, prewrite_files):
    issued = {}
    for phase, role in (('submission', 'client_submitted_intent_custody'), ('run', 'client_run_reference_index')):
        commit, = (index for index, group in enumerate(groups) if role in group)
        issued[commit] = phase
    require(list(issued) == sorted(issued), 'Original SQLite Run issuance precedes Submission')
    clock = epoch_before
    pending = None
    commits = staged = 0
    plan = []
    for kind, *parts in events:
        if kind == 'commit':
            if pending is not None:
                clock, pending = pending, None
            commits += 1
            staged = 0
            if commits > max(issued):
                break
        elif kind in ('insert', 'compare-replace', 'physical-capacity'):
            if kind == 'compare-replace' and parts[0] == EPOCH_KEY:
                _, previous, generation, body = parts
                require(pending is None and previous == int(clock['generation']) and generation == previous + 1
                        and groups[commits] == {EPOCH_KEY: 1}, 'Foreign SQLite issuance epoch advance')
                pending = dict(generation=str(generation), length=len(body), sha256=digest(body))
            staged += 1
        elif commits in issued and kind == 'owned-read' and parts[:2] == ['write', 'first_metadata_fence_difference']:
            require(staged == 0 and pending is None and all(proof['priorCommits'] != commits for proof in plan)
                    and metadata_fence_members_match(parts[2][0], {**fences, EPOCH_KEY: clock})
                    and parts[4] == capture._physical_read_digest(None),
                    'Original SQLite issuance lacks its current metadata check before writes')
            plan.append(dict(phase=issued[commits], priorCommits=commits, epoch=clock,
                             fenceSha256=retained_program_digest(parts),
                             **fresh_write_file_checks(commits, file_checks, prewrite_files)))
    require([proof['priorCommits'] for proof in plan] == list(issued), 'Original SQLite issuance did not check both transactions')
    return plan


def verified_fresh_write_authority(plan):
    checked = [{**proof, 'beforeFiles': {'source': 1, 'state': 1},
                'afterFiles': {role: int(count > 0) for role, count in proof['afterFiles'].items()}} for proof in plan]
    return digest(fresh_request_wire(checked))


fresh_run_start_phases = ('bind', 'reserve', 'claim')


def verify_fresh_run_start_transition(phase, change, rows, keys, position, verify):
    key, previous, generation, body = change
    run, submitted, locator = keys
    prior_generation, prior_body = rows[run]
    require(key == run and previous == prior_generation and generation == previous + 1,
            'Original SQLite Run start successor changed its original key or generation')
    before, after = json.loads(prior_body), json.loads(body)
    phases = fresh_run_start_phases.index(phase)
    require(before['dispatch_reserved'] is (phase == 'claim') and before['physical_start_claimed'] is False
            and before['cancellation_head'] is None and before['checkpoint'] is None
            and (before['publication_binding'] is None) == (phase == 'bind')
            and generation == phases + 1, 'Original SQLite Run start changed its preceding activation state')
    if phase == 'bind':
        publication = position['storedPublication']
        identity = publication['storeIdentity']
        binding = [position['ref']['namespaceId'], publication['publicationTargetCid'], identity['device'], identity['inode']]
        policy = after['publication_policy_originals']
        require(type(policy) is str and bool(policy) and before['publication_policy_originals'] in (None, policy)
                and type(after['publication_binding']) is str and json.loads(after['publication_binding']) == binding,
                'Original SQLite Run start bound a different publication Store or policy')
        expected = {**before, 'publication_binding': after['publication_binding'], 'publication_policy_originals': policy}
    else:
        flag = 'dispatch_reserved' if phase == 'reserve' else 'physical_start_claimed'
        expected = {**before, flag: True}
    require(after == expected, 'Original SQLite Run start changed rows outside its activation transition')
    verify['priority_lineage'](position['ref'], (key, generation, body),
                               {locator: (locator, *rows[locator])}, {submitted: (submitted, *rows[submitted])})


def fresh_run_start_plan(events, groups, fences, position, prewrite_files, status, verify):
    issued, submitted, _, run, _ = fresh_replay_request_inputs(events, status.namespace_prefix)
    locator = status.namespace_prefix('client_run_reference_index') + digest('\0'.join(
        position['ref'][field] for field in ('namespaceId', 'authorityScopeCid', 'runDefinitionCid')).encode('utf-8'))
    keys = (run, submitted, locator)
    commits = [index for index in range(issued + 1, len(groups)) if groups[index] == {'client_runs': 1}]
    require(len(commits) == len(fresh_run_start_phases), 'Original SQLite Run start lacks its three original transitions')
    clock = position['epochTransition']['after']
    current = {**fences, EPOCH_KEY: clock}
    rows, plan = {}, {}
    ordinal = 0
    start = commits[0]
    for kind, *parts in events:
        if kind == 'commit':
            ordinal += 1
            if ordinal == start:
                break
        elif kind in ('insert', 'compare-replace') and parts[0] in keys:
            rows[parts[0]] = tuple(parts[-2:])
    require(rows.keys() == set(keys), 'Original SQLite Run start lacks its issued Run, Submission or locator')

    for phase, commit in zip(fresh_run_start_phases, commits, strict=True):
        begin, end = fresh_write_span(events, commit, 1)
        selected, fence, epoch_read, change = {}, None, None, None
        for kind, *parts in events[begin:end]:
            if kind == 'compare-replace':
                require(change is None and fence is not None and selected.keys() == set(keys),
                        'Original SQLite Run start would write without its current predecessor and companions')
                verify_fresh_run_start_transition(phase, parts, rows, keys, position, verify)
                change = parts
            elif kind == 'owned-read' and parts[0] == 'write':
                _, method, args, options, proof = parts
                key = result_write_readback_key(method, args, options)
                if method == 'first_metadata_fence_difference':
                    require(change is None and fence is None and metadata_fence_members_match(args[0], current)
                            and proof == capture._physical_read_digest(None), 'Original SQLite Run start changed its current fence')
                    _, generation, body = next(member for member in args[0] if member[0] == EPOCH_KEY)
                    fence = retained_program_digest(parts)
                elif key in rows:
                    require(change is None and key not in selected and proof == result_row_digest(key, *rows[key], method),
                            'Original SQLite Run start changed or misplaced a current row')
                    selected[key] = (method, proof)
                elif key == EPOCH_KEY and change is not None:
                    require(fence is not None and epoch_read is None and proof == result_row_digest(key, generation, body, method),
                            'Original SQLite Run start lost its original post-write epoch')
                    epoch_read = (method, proof)
        require(change is not None and epoch_read is not None, 'Original SQLite Run start missed its CAS or post-write epoch')
        proof = dict(phase=phase, priorCommits=commit, generation=change[2],
                     beforeRunSha256=digest(rows[run][1]), afterRunSha256=digest(change[3]), fenceSha256=fence,
                     readsSha256=digest(fresh_request_wire(dict(current=selected, epoch=epoch_read))),
                     **fresh_write_file_checks(commit, position['currentFileChecks'], prewrite_files))
        plan[commit] = dict(proof=proof, selected=selected, epochRead=epoch_read, keys=keys, change=change)
        rows[run] = tuple(change[-2:])
    return plan


fresh_payload_phases = ('intent', 'capacity', 'reserved', 'writing', 'allocation-intent',
                        'allocation-owned', 'writer-owned', 'sealed')


def fresh_payload_authority_plan(events, groups, fences, position, prewrite_files, payload, expected_payload, status):
    before_index, = (index for index, group in enumerate(groups) if 'public_index' in group)
    first = before_index - len(fresh_payload_phases)
    payload_key = payload['key']
    material = payload_key.removeprefix(status.namespace_prefix('payload_record'))
    allocation_key = status.namespace_prefix('publication_payload_allocation') + material
    allocation_name = ('alloc-' + material[7:] + '-1').encode('ascii')
    require(payload_key.startswith(status.namespace_prefix('payload_record')) and material.startswith('sha256:')
            and len(material) == 71 and first >= 0 and groups[first] == {'payload_record': 1},
            'Original SQLite payload lacks its material identity or first write')
    current = {**fences, EPOCH_KEY: position['epochTransition']['after']}
    publication = position['storedPublication']
    original = allocation = None
    plan = {}
    for commit, phase in enumerate(fresh_payload_phases, first):
        begin, end = fresh_write_span(events, commit, 1)
        changes = [(kind, parts) for kind, *parts in events[begin:end]
                   if kind in ('insert', 'compare-replace', 'physical-capacity')]
        before = original
        check_after = phase in ('capacity', 'reserved', 'writing', 'writer-owned', 'sealed')
        check_fence = phase in ('intent', 'allocation-intent', 'allocation-owned')
        if phase == 'capacity':
            capacity = [status.project_physical_capacity_write(*parts)[1]
                        for kind, parts in changes if kind == 'physical-capacity']
            require(len(changes) == len(capacity) == 3 and capacity[0] == [
                'capacity-create', 'publication_payload', payload_key, int(request['max_bytes']), 1]
                and capacity[1][0] in ('capacity-usage-create', 'capacity-usage-update')
                and capacity[2][0] == 'store-reservations-update',
                'Original SQLite capacity reserved a different payload or skipped its catalogs')
        else:
            (kind, parts), = changes
            key, generation, body = parts[0], *parts[-2:]
            if phase == 'allocation-intent':
                require(kind == 'insert' and key == allocation_key and generation == 0 and body == allocation_name,
                        'Original SQLite allocation intent changed its original name')
                allocation = body
            elif phase == 'allocation-owned':
                name, device, inode = body.split(b'|')
                require(kind == 'compare-replace' and key == allocation_key and parts[1] == 0 and generation == 1
                        and name == allocation and device.isdigit() and inode.isdigit() and int(inode) > 0,
                        'Original SQLite allocation ownership changed its original name or identity')
            else:
                row = json.loads(body)
                if phase == 'intent':
                    request = json.loads(row['request_json'])
                    require(kind == 'insert' and generation == 0 and row == dict(actual_bytes='-1', device='', inode='',
                            ownership_device='', ownership_inode='', physical_digest='', revision='0', state='intent',
                            version='actql-publication-payload-record/0.2', request_cid=fresh_request_cid(request),
                            request_json=fresh_request_wire(request).decode('utf-8'))
                            and request['version'] == 'actql-publication-payload-request/0.1'
                            and request['material_generation_cid'] == material
                            and request['publication_attempt_cid'] == publication['publicationAttemptCid']
                            and request['store_authority_cid'] == publication['publicationTargetCid']
                            and request['max_bytes'] == str(len(expected_payload)),
                            'Original SQLite payload intent selected a foreign material, Attempt or target')
                else:
                    require(kind == 'compare-replace' and parts[1] == before[0] and generation == before[0] + 1,
                            'Original SQLite payload did not advance its exact preceding revision')
                    previous = json.loads(before[1])
                    state = 'writing' if phase == 'writer-owned' else phase
                    permitted = {**previous, 'state': state, 'revision': str(generation)}
                    if phase == 'writer-owned':
                        identity = (row['ownership_device'], row['ownership_inode'])
                        require(all(value.isascii() and value.isdecimal() for value in identity) and int(identity[1]) > 0,
                                'Original SQLite writer ownership lacks its device or inode')
                        permitted.update(ownership_device=identity[0], ownership_inode=identity[1])
                    if phase == 'sealed':
                        permitted.update(device=previous['ownership_device'], inode=previous['ownership_inode'],
                                         actual_bytes=str(len(expected_payload)), physical_digest='sha256:' + digest(expected_payload))
                    require(row == permitted, 'Original SQLite payload changed fields outside its durable transition')
                require(key == payload_key, 'Original SQLite payload changed its physical key')
                original = generation, body
        written = 0
        chosen = {}
        selected_fence = None
        for kind, *parts in events[begin:end]:
            if kind in ('insert', 'compare-replace', 'physical-capacity'):
                written += 1
            elif kind == 'owned-read' and parts[0] == 'write':
                _, method, arguments, options, proof = parts
                if method == 'first_metadata_fence_difference':
                    require(check_fence and written == 0 and selected_fence is None
                            and metadata_fence_members_match(arguments[0], current)
                            and proof == capture._physical_read_digest(None),
                            'Original SQLite payload changed its pre-write current fence')
                    selected_fence = retained_program_digest(parts)
                elif result_write_readback_key(method, arguments, options) == payload_key:
                    same = original if written else before
                    require(same is not None and ((written == len(changes) and check_after) or not written)
                            and written not in chosen and proof == result_row_digest(payload_key, *same, method),
                            'Original SQLite payload lost its exact before or after row')
                    chosen[written] = (method, proof)
        expected_reads = (set() if phase == 'intent' else {0}) | ({len(changes)} if check_after else set())
        require(chosen.keys() == expected_reads and (selected_fence is not None) == check_fence,
                'Original SQLite payload lost an actual predecessor, successor or fence check')
        proof = dict(phase=phase, priorCommits=commit, fenceSha256=selected_fence,
                     readsSha256=digest(fresh_request_wire(chosen)), writesSha256=retained_program_digest(changes),
                     **fresh_write_file_checks(commit, position['currentFileChecks'], prewrite_files))
        plan[commit] = dict(proof=proof, change=changes, reads=chosen, key=payload_key)
    require(str(original[0]) == payload['generation'] and digest(original[1]) == payload['bodySha256'],
            'Original SQLite sealed payload differs from the published Stored Result')
    return plan


def fresh_delivery_authority_plan(events, writes, fences, authority_rows, bundle_returns):
    delivery_start = len(writes) - 2
    first, last = fresh_write_span(events, delivery_start, 2)
    delivery = events[first:last]
    delivery_writes = writes[delivery_start:]
    return (result_write_fence_plan(delivery, fences, delivery_writes),
            result_write_readback_plan(delivery, delivery_writes, bundle_returns),
            result_current_authority_plan(delivery, delivery_writes, authority_rows, bundle_returns))


def fresh_delivery_authority_proof(plan, delivery_start, *, post):
    fences, staged, current = plan
    readback = result_write_readback_proof(staged)
    return [dict(priorCommits=delivery_start + ordinal, phase=phase,
                 fences=fences[ordinal], writeReadback=readback[ordinal],
                 currentRows=len(current[ordinal]), currentRowsSha256=digest(fresh_request_wire(dict(
                     originalRowsSha256=digest(fresh_request_wire(current[ordinal])), postDelivery=post[ordinal]))))
            for ordinal, phase in enumerate(('first', 'terminal'))]


def fresh_sealed_reopen_read(events, delivery_start, payload, bundle_returns, extent):
    """Bind the sealed carrier's row and reservation in its original reopen snapshot."""
    capacity_key = ('publication_payload', payload['key'])
    capacity = capture._physical_read_digest((extent, 1))
    commits = ordinal = 0
    snapshot = False
    row = witness = None
    for kind, *parts in events:
        if kind == 'commit':
            commits += 1
        elif kind == 'begin-read' and commits == delivery_start:
            ordinal += 1
            snapshot = True
        elif kind == 'end-read':
            snapshot = False
            row = witness = None
        elif kind in ('file', 'physical-file-owner'):
            event, = parts
            if event['action'] == 'pread' and event.get('site') == 'read_original':
                require(commits == delivery_start and snapshot and witness is not None,
                        'Fresh SQLite missed its exact sealed payload and reservation in the original reopen transaction')
                return witness
        elif kind == 'owned-read' and snapshot:
            scope, method, args, options, proof = parts
            if scope == 'read':
                expected = payload['exactReadSha256' if method == 'scan_range' else 'pointReadSha256']
                if (payload['key'], expected) in delivery_read_witnesses(method, args, options, proof, bundle_returns):
                    row = dict(priorCommits=commits, readOrdinal=ordinal, method=method,
                               readSha256=proof, sealedRecordSha256=payload['bodySha256'])
                elif row is not None and method == 'read_capacity' and tuple(args) == capacity_key:
                    require(proof == capacity, 'Fresh SQLite original reopen reservation differs from its sealed extent')
                    witness = dict(**row, capacitySha256=proof)
    raise ValueError('Fresh SQLite missed the original payload reopen')


def fresh_publisher_fact(reference, publication):
    return dict(stage='commit', **{name: reference[name] for name in ('namespaceId', 'authorityScopeCid', 'runDefinitionCid')},
                requestCid=publication['publicationRequestCid'], indexCid=publication['publicIndexEntryCid'], allowed=True)


def fresh_publication_authority_plan(events, writes, commit, fences, authority_rows, namespace_prefix):
    first, last = fresh_write_span(events, commit, 1)
    names = ('run', 'submission', 'payload')
    row_keys = {name: authority_rows[name]['key'] for name in names}
    run_scope = row_keys['run'].removeprefix(namespace_prefix('client_runs'))
    row_keys.update({f'task{index}': namespace_prefix('client_task_run_materials') + run_scope + ':' + str(index)
                     for index in range(4)})
    roles = {key: name for name, key in row_keys.items()}
    current, staged, selected = {}, {}, {}
    for kind, *parts in events[:first]:
        if kind in ('insert', 'compare-replace') and parts[0] in roles:
            current[parts[0]] = parts[-2], parts[-1]
    require(all(row_keys[name] in current for name in (*names, 'task0')) and row_keys['task3'] not in current,
            'Original SQLite publication lost its live Run, Submission, sealed payload or Task chunks')
    for name in ('run', 'payload'):
        generation, body = current[row_keys[name]]
        witness = authority_rows[name]
        require(str(generation) == witness['generation'] and digest(body) == witness['bodySha256'],
                'Original SQLite publication changed its retained Run or sealed payload')
    publication_keys = {authority_rows[name]['key']: name for name in ('indexPointer', 'index', 'publicationRequest', 'publicationAttempt')}
    written = 0
    for kind, *parts in events[first:last]:
        if kind in ('insert', 'compare-replace'):
            written += 1
            key = parts[0]
            if key in publication_keys:
                name = publication_keys[key]
                witness = authority_rows[name]
                require(parts[-2] == 0 and digest(parts[-1]) == witness['bodySha256'] and name not in staged,
                        'Fresh SQLite publication staged foreign index, Request or Attempt bytes')
                staged[name] = parts[-1]
        elif kind == 'owned-read' and written == writes[commit]:
            scope, method, arguments, options, observed = parts
            key = result_write_readback_key(method, arguments, options)
            if scope != 'write' or key not in roles:
                continue
            same = current.get(key)
            expected_read = result_row_digest(key, *same, method) if same is not None else capture._physical_read_digest(None)
            require(observed == expected_read, 'Fresh SQLite publication changed a current Run, Submission, payload or Task row')
            selected.setdefault(key, (method, observed))
    require(selected.keys() == roles.keys() and staged.keys() == set(publication_keys.values()),
            'Fresh SQLite publication lacks its current rows or original staged index, Request and Attempt')
    fence, = result_write_fence_plan(events[first:last], fences, [writes[commit]])
    return dict(selected=selected, roles=roles, staged=staged, fence=fence,
                originalRows={name: current.get(key) for name, key in row_keys.items()})


def verify_fresh_publication_authority(rows, staged, reference, publication, authority):
    run, submission, payload = (json.loads(rows[name][1]) for name in ('run', 'submission', 'payload'))
    submission_admission = json.loads(submission['run_admission'])
    run_definition = reference['runDefinitionCid']
    require(run['physical_start_claimed'] is True and run['cancellation_head'] is None
            and submission['phase'] == 'ready' and submission_admission['request'] == run['request']
            and json.loads(run['run_definition'])['run_definition_cid'] == submission_admission['run_definition_cid'] == run_definition
            and payload['state'] == 'sealed', 'Fresh SQLite publisher lost the original claimed Run or sealed payload')
    chunks = []
    for index in range(4):
        row = rows[f'task{index}']
        if row is None:
            continue
        require(index == len(chunks) and index < 3 and row[0] == 0 and 0 < len(row[1]) <= 131072,
                'Fresh SQLite publisher observed changed Task chunk custody')
        row[1].decode('utf-8', errors='strict')
        chunks.append(row[1])
    require(chunks and 'sha256:' + digest(b''.join(chunks)) == run['task_materials_cid'],
            'Fresh SQLite publisher observed foreign original Task material')
    request, attempt, index = (json.loads(staged[name]) for name in ('publicationRequest', 'publicationAttempt', 'index'))
    scope = dict(namespace_id=reference['namespaceId'], authority_scope_cid=reference['authorityScopeCid'], run_definition_cid=run_definition)
    require(scope['namespace_id'] == 'local' and all(request[name] == index[name] == value for name, value in scope.items())
            and request['publication_request_cid'] == attempt['publication_request_cid'] == index['publication_request_cid']
                == publication['publicationRequestCid']
            and attempt['run_definition_cid'] == run_definition
            and attempt['publication_attempt_cid'] == index['publication_attempt_cid'] == publication['publicationAttemptCid']
            and index['public_index_entry_cid'] == publication['publicIndexEntryCid'] == staged['indexPointer'].decode('ascii')
            and request['publication_policy_cid'] == authority['accountConfigurationCid'] == publication['publicationPolicyCid']
            and request['publication_target_cid'] == publication['publicationTargetCid']
            and json.loads(payload['request_json'])['publication_attempt_cid'] == publication['publicationAttemptCid'],
            'Fresh SQLite publisher refused the staged namespace, original request, policy or target')
    return len(chunks), fresh_publisher_fact(reference, publication)


def fresh_post_commit_plan(original, selected, events, commit, payload, extent, fences, boundary):
    """Bind the physical checks following the original write validation."""
    marker = boundary['index']
    require(marker in original['authorityBoundaries'] and 0 <= marker < len(original['program'])
            and all(boundary['afterFiles'].get(role, 0) > 0 for role in ('source', 'state')),
            'Fresh SQLite lost its original post-authorization Host checks')
    source = original['program'][marker]
    selected_indexes = [index for index, event in enumerate(selected) if event is source]
    require(len(selected_indexes) == 1, 'Fresh SQLite validation moved outside the selected original program')
    first, last = fresh_write_span(events, commit, 1)
    authorize, = selected_indexes
    require(first < authorize < last, 'Fresh SQLite validation crossed its original write transaction')
    payload_key = payload['key']
    capacity = capture._physical_read_digest((extent, 1))
    rows, reservations, metadata = [], [], []
    for index in range(authorize, last):
        kind, *parts = events[index]
        if kind != 'owned-read' or parts[0] != 'write':
            continue
        _, method, arguments, options, proof = parts
        if method == 'first_metadata_fence_difference':
            require(metadata_fence_members_match(arguments[0], fences)
                    and proof == capture._physical_read_digest(None),
                    'Fresh SQLite changed the post-authorization metadata fence')
            metadata.append(index)
        elif method == 'read_capacity' and tuple(arguments) == ('publication_payload', payload_key):
            require(proof == capacity, 'Fresh SQLite changed the post-authorization sealed reservation')
            reservations.append(index)
        elif method == 'read_row' and arguments[0] == payload_key:
            require(proof == payload['pointReadSha256'], 'Fresh SQLite changed the post-authorization sealed row')
            rows.append(index)
    require(metadata and len(rows) == len(reservations) == 1,
            'Fresh SQLite lacks the post-authorization sealed row, reservation or metadata fence')
    return dict(authorize=authorize, metadata=metadata, row=rows[0], reservation=reservations[0],
                afterFiles=boundary['afterFiles'])


def fresh_publication_authority_proof(plan, rows, commit, position, authority, *, post=None):
    chunks, fact = verify_fresh_publication_authority(rows, plan['staged'], position['ref'],
                                                       position['storedPublication'], authority)
    selected = digest(fresh_request_wire(plan['selected']))
    if post is not None:
        selected = digest(fresh_request_wire(dict(originalRowsSha256=selected, postPublisher=post)))
    return dict(priorCommits=commit, fences=plan['fence'], currentRows=len(rows), taskChunks=chunks,
                authorityRowsSha256=selected, factSha256=digest(fresh_request_wire(fact)))


def measure_owned_fresh_control(specification, output):
    """Time a growing SQLite replay using the original uninstrumented installation."""
    import benchmark_python_sqlite_status as status
    from benchmark_python_fresh_payload import result_payloads
    from actql_sdk import _local_storage_physical as sdk

    no_hooks()
    directory = specification.parent
    require(specification == directory/'needed-fresh.json' and specification.resolve(strict=True) == specification
            and output == directory/'needed-fresh-receipt.json' and not output.exists(),
            'Expected original private fresh SQLite control paths')
    with specification.open('rb') as file:
        raw = file.read(1024**2 + 1)
    require(0 < len(raw) <= 1024**2, 'Unbounded fresh SQLite control input')
    control = json.loads(raw)
    selected = control['operation']
    package_version = version('actql')
    purpose = control['purpose']
    population = {'diagnostic': 2, 'release-control': release_sqlite_sample_count}.get(purpose)
    require(population is not None and len(control['positions']) == population and selected in fresh_operations
            and package_version == control['packageVersion'] and (purpose != 'release-control' or package_version == '0.0.3'),
            'Foreign fresh SQLite diagnostic operation or population')
    snapshot = directory/'fresh-sampling.sqlite3'
    state = directory/'state'
    database = state/control['database']
    identity = control['storeIdentity']
    require(snapshot.resolve(strict=True) == snapshot and status.digest(snapshot) == control['snapshotSha256']
            and database.is_relative_to(state) and closed_result_store_identity(database) == identity
            and status.digest(database) == control['snapshotSha256']
            and control['environment'] == status.measured_environment() and control['sqliteVersion'] == sqlite3.sqlite_version
            and Path(sdk.__file__).is_relative_to(Path(sys.prefix))
            and not hasattr(sdk._TrackedSQLiteConnection, '_actql_structural_capture'),
            'Fresh SQLite timing changed the original uninstrumented installation or seed snapshot')
    replay = runpy.run_path(str(scripts/'benchmark-python-sqlite-fresh-run.py'))
    verify = runpy.run_path(str(scripts/'benchmark-ordinary-processes.py'))
    collector = runpy.run_path(str(scripts/'collect-python-sqlite-controls.py'))
    fixture = verify['python_operation_case'](selected)
    case = casebook['seed'] if selected == operation else casebook['queries'][selected]
    require(control['fixtureSha256'] == digest(verify['wire'](fixture))
            and control['sqliteQuerySha256'] == digest(verify['wire'](case['sqlite'])),
            'Foreign fresh SQLite workload or SQL bindings')
    rows = fixture['expected']
    expected_payload, expected_delivery = result_payloads(rows)
    conditions = {key: control[key] for key in ('settings', 'connectionConditions')}
    payload_root = directory/'fresh-replay-payloads'
    payload_root.mkdir(mode=0o700)
    samples = []

    with reopen_installed_host(state) as installation, installation._store._lock:
        store, binding = installation._store, installation.binding
        connection, owner = store._connection, store._physical
        require(type(connection) is sdk._TrackedSQLiteConnection and connection._closed_eligible()
                and type(owner) is sdk._SQLiteByteDatabase and owner._connection is connection
                and owner._ordinary_catalog is True and owner._retained_limits == (None if control['retainedLimits'] is None
                    else tuple(control['retainedLimits']))
                and store._physical_path.resolve(strict=True) == database and binding._store is store
                and closed_result_store_identity(database) == identity
                and tuple(map(str, store.observe_generation())) == (identity['device'], identity['inode'])
                and host_file_custody(binding, status) == control['fileCustody']
                and sqlite_conditions(connection, Path(sdk.__file__).parent.parent) == conditions
                and status.current_fence_metadata(connection, binding) == control['currentFences']
                and connection.total_changes == 0 and retained_delivery_count(connection, status) == 1,
                'Fresh SQLite timing changed the seed Store, Host files or journal fences')
        authority, account = current_result_authority(installation, control['seedRun'], control['currentFences'], status)
        require(authority == control['currentAuthority'] and account == control['account'],
                'Fresh SQLite timing changed the original Account or read selection')
        require_fresh_plain_store(connection)
        account_entries = prepare_standard_saved_result_account(account, authority, result_name)
        for index, position in enumerate(control['positions']):
            slot = directory/f'fresh-position-{index}.json'
            require(slot.resolve(strict=True) == slot and position['iteration'] == index
                    and position['storedPublication']['storeIdentity'] == identity
                    and replay['durable_state_digest'](connection) == position['beforeSha256']
                    and status.current_fence_metadata(connection, binding)[status.EPOCH_KEY] == position['epochTransition']['before'],
                    'Fresh SQLite position did not match its original preceding state')
            recorded = read_fresh_tape(slot, position['inputSha256'])
            require(retained_program_digest(recorded['program']) == position['programSha256'],
                    'Fresh SQLite position changed its original tape')
            original = read_fresh_tape(directory/f'fresh-original-{index}.json', position['originalInputSha256'])
            needed, _, write_selection, snapshot_selection = select_fresh_comparison_reads(
                original['program'], original['work'], original['authorityBoundaries'])
            batches, inventory = plan_fresh_inventory_batches(original['program'], needed, original['inventoryBoundaries'], replay)
            snapshot_selection['inventory'] = inventory
            write_selection_sha = digest(fresh_request_wire(write_selection))
            snapshot_selection_sha = digest(fresh_request_wire(snapshot_selection))
            require(retained_program_digest(original['program']) == position['originalProgramSha256']
                    and retained_program_digest(needed) == position['programSha256']
                    and batches == recorded['inventoryBatches']
                    and write_selection_sha == position['stableWriteReadsSha256']
                    and snapshot_selection_sha == position['stableReadSnapshotsSha256'],
                    'Fresh SQLite child changed its stable read selection or original writes')
            events, writes = replay['prepare_replay'](recorded['program'], recorded['work'], expected_payload)
            inventories = replay['prepare_fresh_inventory_batches'](events, batches)
            host_batches, host_batch_proof = fresh_current_read_batches(original, needed, inventories, replay)
            require(host_batch_proof == position['currentReadBatches'],
                    'Fresh SQLite changed its original Host read batch selection')
            issuance_authority = fresh_issuance_authority_plan(events, recorded['work']['issuance'], control['currentFences'],
                position['epochTransition']['before'], position['currentFileChecks'], original['prewriteCurrentFiles'])
            require(issuance_authority == position['issuanceAuthority'], 'Fresh SQLite changed its original issuance comparison')
            issuance_by_commit = {proof['priorCommits']: proof for proof in issuance_authority}
            issuance_before_writes = {commit: sum(writes[:commit]) for commit in issuance_by_commit}
            issuance_seen = set()
            run_start = fresh_run_start_plan(events, recorded['work']['issuance'], control['currentFences'], position,
                                             original['prewriteCurrentFiles'], status, verify)
            run_start_proofs = [step['proof'] for step in run_start.values()]
            require(digest(fresh_request_wire(run_start_proofs)) == position['runStartAuthoritySha256'],
                    'Fresh SQLite changed its original Run start comparison')
            run_start_rows = {commit: {} for commit in run_start}
            run_start_current, run_start_written, run_start_epoch = set(), set(), set()
            protected = [*recorded['work']['issuance'], *recorded['work']['publication']]
            delivery_fences = {**control['currentFences'], status.EPOCH_KEY: position['epochTransition']['after']}
            payload_plan = fresh_payload_authority_plan(events, protected, control['currentFences'], position,
                original['prewriteCurrentFiles'], recorded['deliveryAuthorityRows']['payload'], expected_payload, status)
            payload_proofs = [step['proof'] for step in payload_plan.values()]
            require(digest(fresh_request_wire(payload_proofs)) == position['payloadAuthoritySha256'],
                    'Fresh SQLite changed its original payload comparison')
            payload_checks = set()
            payload_writes = 0
            issued, submission_key, submission_body, run_key, run_body = fresh_replay_request_inputs(events, status.namespace_prefix)
            delivery_start = len(writes) - 2
            body_bundle_returns = bind_body_bundle_returns(events, recorded.get('bodyBundles', {}))
            require(body_bundle_returns == bind_body_bundle_returns(needed, original.get('bodyBundles', {})),
                    'Fresh SQLite child changed its original body bundle returns')
            sealed_payload = recorded['deliveryAuthorityRows']['payload']
            sealed_reopen = fresh_sealed_reopen_read(
                events, delivery_start, sealed_payload, body_bundle_returns, len(expected_payload))
            require(sealed_reopen == position['sealedReopenRead'], 'Fresh SQLite changed its sealed payload read')
            delivery_plan = fresh_delivery_authority_plan(
                events, writes, delivery_fences, recorded['deliveryAuthorityRows'], body_bundle_returns)
            fence_plan, readback_plan, authority_plan = delivery_plan
            write_totals = [sum(writes[:index + 1]) for index in range(delivery_start, len(writes))]
            fences_seen = [dict(checks=0, afterWrites=0), dict(checks=0, afterWrites=0)]
            staged_seen = [set(), set()]
            authority_seen = [set(), set()]
            publication_commit, = (i for i, group in enumerate(protected) if 'public_index' in group)
            publication_plan = fresh_publication_authority_plan(events, writes, publication_commit, delivery_fences,
                recorded['deliveryAuthorityRows'], status.namespace_prefix)
            stored_payload = recorded['deliveryAuthorityRows']['payload']
            post_publisher = fresh_post_commit_plan(original, needed, events, publication_commit,
                stored_payload, len(expected_payload), delivery_fences, original['publisherBoundary'])
            require(len(original['deliveryBoundaries']) == 2, 'Fresh SQLite lost an original delivery validation')
            post_deliveries = [fresh_post_commit_plan(original, needed, events, delivery_start + ordinal,
                stored_payload, len(expected_payload), delivery_fences, boundary)
                for ordinal, boundary in enumerate(original['deliveryBoundaries'])]
            require(post_deliveries == position['postDelivery'], 'Fresh SQLite changed its original delivery validation')
            delivery_proof = fresh_delivery_authority_proof(delivery_plan, delivery_start, post=post_deliveries)
            require(delivery_proof == position['deliveryAuthority'], 'Fresh SQLite changed its original delivery comparison')
            require(post_publisher == position['postPublisher'], 'Fresh SQLite changed the original publisher boundary')
            validation_points = {post['authorize']: group for group, post in [
                (publication_commit, post_publisher), *enumerate(post_deliveries, delivery_start)]}
            post_checks = {group: {*post['metadata'], post['row'], post['reservation']}
                           for group, post in [(publication_commit, post_publisher), *enumerate(post_deliveries, delivery_start)]}
            post_reads = {index: group for group, indexes in post_checks.items() for index in indexes}
            post_seen = {group: set() for group in post_checks}
            validations = set()
            saved_comparisons = bind_saved_comparison_reads(events, recorded['deliveryAuthorityRows'], publication_commit + 1)
            publication_fences_seen = dict(checks=0, afterWrites=0)
            publication_rows_seen = {}
            publication_write_total = sum(writes[:publication_commit + 1])
            guarded_roles = {'client_submitted_intent_custody', 'client_run_reference_index', 'public_index'}
            guarded = [i for i, group in enumerate(protected) if guarded_roles.intersection(group)]
            guarded.extend((delivery_start, delivery_start + 1))
            commit = 0
            checked = []
            decisions = []
            stored = None
            sink = None
            request_construction = None
            publication_proof = None
            sealed_read_seen = sealed_capacity_seen = False
            sealed_reopen_snapshot = None
            checked_epoch_reads = 0
            actual_read_scopes = Counter()
            completed_host_reads = 0

            def retain_read(body, delivery):
                nonlocal stored
                require(stored is None and commit == delivery_start and delivery == expected_delivery,
                        'Fresh SQLite delivery opened its sealed payload at a different commit')
                stored = body
                return digest(delivery)

            def verify_sealed_reopen():
                nonlocal sealed_reopen_snapshot
                require(commit == delivery_start and sealed_read_seen and sealed_capacity_seen,
                        'Fresh SQLite reopened the original without its exact sealed payload and reservation')
                if sealed_reopen_snapshot is None:
                    read_ordinal = actual_read_scopes[commit] + 1
                    require(connection.in_transaction and read_ordinal == sealed_reopen['readOrdinal'],
                            'Fresh SQLite reopened the original outside its exact sealed payload read transaction')
                    current()
                    sealed_reopen_snapshot = dict(priorCommits=commit, readOrdinal=read_ordinal,
                                                  fileOwnersSha256=control['fileCustody']['ownerSha256'])

            def current():
                check_installed_host_files(installation)

            def check_current_read_files(connection, *, completed=False):
                nonlocal completed_host_reads
                require(connection.in_transaction and commit == host_batch_proof['priorCommits'],
                        'Fresh SQLite Host read crossed its original transaction')
                current()
                completed_host_reads += int(completed)

            event_index = None

            def before_event(index):
                nonlocal event_index, publication_proof
                event_index = index if index in post_reads else None
                if index not in validation_points:
                    return
                require(commit == validation_points[index] and commit not in validations and connection.in_transaction,
                        'Fresh SQLite validator crossed the original write transaction')
                current()
                if commit == publication_commit:
                    require(connection.total_changes - changes == publication_write_total
                            and publication_rows_seen.keys() == publication_plan['originalRows'].keys(),
                            'Fresh SQLite publisher lacked its original staged writes and live rows')
                    publication_proof = fresh_publication_authority_proof(publication_plan, publication_rows_seen,
                        publication_commit, position, authority, post=post_publisher)
                    require(publication_proof == position['publicationAuthority'],
                            'Fresh SQLite publisher changed its original same-transaction authority')
                    decisions.append(dict(priorCommits=commit, transactionScope='write',
                                          runPublish=authorize_standard_run(account_entries, 'publish')))
                else:
                    ordinal = commit - delivery_start
                    require(connection.total_changes - changes == write_totals[ordinal],
                            'Fresh SQLite validator lost the original staged delivery writes')
                    permission = authorize_standard_saved_result(account_entries, result_name)
                    if ordinal == 0:
                        decisions.append(dict(priorCommits=commit, transactionScope='write', **permission))
                    delivery_proof[ordinal]['accountDecisions'] = permission
                current()
                validations.add(commit)

            def execute(connection, kind, parts, owner):
                nonlocal commit, sink, request_construction, publication_proof, checked_epoch_reads, payload_writes
                nonlocal sealed_read_seen, sealed_capacity_seen, event_index
                selected_event, event_index = event_index, None
                if kind == 'end-read':
                    require(connection.in_transaction, 'Fresh SQLite lost its original active read transaction')
                if kind == 'begin' and commit == issued:
                    require(request_construction is None and not connection.in_transaction,
                            'Fresh SQLite Request construction escaped its original Run issuance boundary')
                    request_construction = fresh_request_construction(fixture, authority['authorityScopeCid'],
                                                                     json.loads(run_body), json.loads(submission_body))
                    require(request_construction == position['requestConstruction']
                            and submission_key == status.namespace_prefix('client_submitted_intents') + request_construction['callerRequestId']
                            and run_key == status.namespace_prefix('client_runs') + request_construction['scopeCid'],
                            'Fresh SQLite Request does not identify its original physical rows')
                if kind == 'owned-read':
                    scope, method, arguments, options, original_read = parts
                    if fresh_outside_epoch_read(scope, method, arguments):
                        capture.replay_owned_read(owner, parts)
                        checked_epoch_reads += 1
                        return
                    observed = getattr(owner, method)(*arguments, **options)
                    if selected_event is not None:
                        require(commit in validations and connection.in_transaction and commit == post_reads[selected_event]
                                and capture._physical_read_digest(observed) == original_read,
                                'Fresh SQLite post-authorization read changed its stored original')
                        post_seen[commit].add(selected_event)
                    if method in capture.BODY_BUNDLE_METHODS:
                        require_body_bundle_return(connection, method, observed, arguments, body_bundle_returns[original_read])
                    elif method in _SAVED_COMPARISON_VALUES:
                        require_saved_comparison_return(connection, observed, saved_comparisons[method, original_read])
                    if (not sealed_read_seen and commit == delivery_start and scope == 'read'
                            and actual_read_scopes[commit] + 1 == sealed_reopen['readOrdinal']
                            and (method, original_read) == (sealed_reopen['method'], sealed_reopen['readSha256'])):
                        expected = sealed_payload['exactReadSha256' if method == 'scan_range' else 'pointReadSha256']
                        if (sealed_payload['key'], expected) in delivery_read_witnesses(
                                method, arguments, options, original_read, body_bundle_returns):
                            if method not in capture.BODY_BUNDLE_METHODS:
                                require_current_result_authority(connection, observed, original_read)
                            sealed_read_seen = True
                    if (sealed_read_seen and commit == delivery_start and scope == 'read'
                            and actual_read_scopes[commit] + 1 == sealed_reopen['readOrdinal'] and method == 'read_capacity'
                            and tuple(arguments) == ('publication_payload', sealed_payload['key'])):
                        require(connection.in_transaction and original_read == sealed_reopen['capacitySha256']
                                and capture._physical_read_digest(observed) == original_read,
                                'Fresh SQLite reopen reservation differs from its original sealed extent')
                        sealed_capacity_seen = True
                    if scope == 'write' and method == 'first_metadata_fence_difference' and commit in issuance_by_commit:
                        require(commit not in issuance_seen and connection.total_changes - changes == issuance_before_writes[commit]
                                and retained_program_digest(parts) == issuance_by_commit[commit]['fenceSha256'],
                                'Fresh SQLite issuance metadata check moved across the original write boundary')
                        require_result_write_fence(connection, observed)
                        current()
                        issuance_seen.add(commit)
                    if scope == 'write' and commit in run_start:
                        start = run_start[commit]
                        key = result_write_readback_key(method, arguments, options)
                        if method == 'first_metadata_fence_difference':
                            require(commit not in run_start_current and commit not in run_start_written
                                    and retained_program_digest(parts) == start['proof']['fenceSha256'],
                                    'Fresh SQLite Run start moved or changed its original current fence')
                            require_result_write_fence(connection, observed)
                            current()
                            run_start_current.add(commit)
                        elif key in start['selected']:
                            require(commit not in run_start_written and key not in run_start_rows[commit]
                                    and (method, original_read) == start['selected'][key],
                                    'Fresh SQLite Run start changed a pre-write role')
                            require_current_result_authority(connection, observed, original_read)
                            run_start_rows[commit][key] = tuple(observed[1:3] if method == 'scan_range' else observed[:2])
                        elif key == EPOCH_KEY and commit in run_start_written:
                            require(commit not in run_start_epoch and (method, original_read) == start['epochRead'],
                                    'Fresh SQLite Run start changed its post-write epoch read')
                            require_current_result_authority(connection, observed, original_read)
                            run_start_epoch.add(commit)
                    if scope == 'write' and commit in payload_plan:
                        step = payload_plan[commit]
                        if method == 'first_metadata_fence_difference':
                            require(payload_writes == 0 and 'fence' not in payload_checks
                                    and retained_program_digest(parts) == step['proof']['fenceSha256'],
                                    'Fresh SQLite moved its payload fence across the write')
                            require_result_write_fence(connection, observed)
                            payload_checks.add('fence')
                        elif result_write_readback_key(method, arguments, options) == step['key']:
                            require(payload_writes not in payload_checks
                                    and step['reads'].get(payload_writes) == (method, original_read),
                                    'Fresh SQLite read a different payload row or moved its boundary')
                            require_current_result_authority(connection, observed, original_read)
                            payload_checks.add(payload_writes)
                    if scope == 'write' and commit == publication_commit:
                        staged = connection.total_changes - changes == publication_write_total
                        if method in _RESULT_WRITE_FENCE_RETURNS:
                            require_result_write_fence(connection, observed, method)
                            publication_fences_seen['checks'] += 1
                            publication_fences_seen['afterWrites'] += int(staged)
                        elif staged or (method == 'read_row' and arguments[0] == sealed_payload['key']):
                            key = result_write_readback_key(method, arguments, options)
                            selected_read = publication_plan['selected'].get(key)
                            if selected_read == (method, original_read):
                                name = publication_plan['roles'][key]
                                if name not in publication_rows_seen:
                                    require_current_result_authority(connection, observed, original_read)
                                    publication_rows_seen[name] = (None if observed is None else
                                        tuple(observed[1:3] if method == 'scan_range' else observed[:2]))
                    if scope == 'write' and commit >= delivery_start:
                        ordinal = commit - delivery_start
                        staged = connection.total_changes - changes == write_totals[ordinal]
                        if method in _RESULT_WRITE_FENCE_RETURNS:
                            require_result_write_fence(connection, observed, method)
                            fences_seen[ordinal]['checks'] += 1
                            fences_seen[ordinal]['afterWrites'] += int(staged)
                        elif staged:
                            record_delivery_readback(connection, observed, parts, body_bundle_returns,
                                readback_plan[ordinal], authority_plan[ordinal], staged_seen[ordinal],
                                authority_seen[ordinal])
                    return
                if kind == 'compare-replace' and commit in run_start:
                    start = run_start[commit]
                    require(commit in run_start_current and commit not in run_start_written and parts == start['change']
                            and run_start_rows[commit].keys() == start['selected'].keys(),
                            'Fresh SQLite Run start would write without its original current rows')
                    verify_fresh_run_start_transition(start['proof']['phase'], parts, run_start_rows[commit],
                                                       start['keys'], position, verify)
                    run_start_written.add(commit)
                if commit in payload_plan:
                    step = payload_plan[commit]
                    if kind in ('insert', 'compare-replace', 'physical-capacity'):
                        if payload_writes == 0:
                            require(connection.in_transaction and (0 not in step['reads'] or 0 in payload_checks)
                                    and (step['proof']['fenceSha256'] is None or 'fence' in payload_checks),
                                'Fresh SQLite would write a payload without its original current checks')
                            current()
                        require(payload_writes < len(step['change']) and (kind, parts) == step['change'][payload_writes],
                                'Fresh SQLite changed the original durable payload write')
                        payload_writes += 1
                    elif kind == 'commit':
                        expected_checks = set(step['reads']) | ({'fence'} if step['proof']['fenceSha256'] else set())
                        require(connection.in_transaction and payload_writes == len(step['change'])
                                and payload_checks == expected_checks,
                                'Fresh SQLite would commit payload without its original writes and readback')
                        if step['proof']['afterFiles']['source']:
                            current()
                        payload_checks.clear()
                        payload_writes = 0
                if kind == 'commit' and commit in run_start:
                    require(connection.in_transaction and commit in run_start_epoch,
                            'Fresh SQLite Run start would COMMIT without its post-write epoch')
                    if run_start[commit]['proof']['afterFiles']['source']:
                        current()
                if kind == 'commit' and commit in guarded:
                    require(connection.in_transaction, 'Fresh SQLite current check escaped its write transaction')
                    if commit in issuance_by_commit:
                        require(commit in issuance_seen, 'Fresh SQLite would COMMIT issuance without its pre-write authority')
                        if issuance_by_commit[commit]['afterFiles']['source']:
                            current()
                    else:
                        current()
                    if commit == publication_commit:
                        require(commit in validations and post_seen[commit] == post_checks[commit]
                                and publication_fences_seen == publication_plan['fence'],
                                'Fresh SQLite would COMMIT publication without post-authorization current rows')
                    if commit >= delivery_start:
                        ordinal = commit - delivery_start
                        require(commit in validations and post_seen[commit] == post_checks[commit]
                                and fences_seen[ordinal] == fence_plan[ordinal]
                                and staged_seen[ordinal] == readback_plan[ordinal].keys()
                                and authority_seen[ordinal] == authority_plan[ordinal].keys(),
                                'Fresh SQLite would COMMIT delivery without its original validation and current checks')
                    checked.append(commit)
                replay['execute_sqlite_replay_event'](connection, kind, parts, owner)
                if kind == 'end-read':
                    require(not connection.in_transaction, 'Fresh SQLite did not end its original read transaction')
                    actual_read_scopes[commit] += 1
                elif kind == 'commit':
                    commit += 1
                    if commit == delivery_start + 1:
                        require(stored is not None, 'Fresh SQLite committed without its sealed payload')
                        sink = materialize_result_sink(stored, expected_delivery, expected_rows=rows)

            changes, before_cpu = connection.total_changes, resource.getrusage(resource.RUSAGE_SELF)
            started = time.perf_counter_ns()
            current()
            decisions.append(dict(priorCommits=0, transactionScope='outside',
                                  runSubmit=authorize_standard_run(account_entries, 'submit')))
            materialized = replay['select_query_payload'](connection, case['sqlite'], len(rows))
            require(materialized == expected_payload, 'Fresh SQLite query changed the original typed rows')
            reopened, delivered = replay['execute_fresh_replay'](connection, payload_root, events, materialized,
                expected_delivery, position=index, read_owner=owner, replay_event=execute, materialize=retain_read,
                inventory_batches=inventories, before_saved_read=verify_sealed_reopen,
                current_read_batches=host_batches, check_current_read_files=check_current_read_files,
                before_events=dict.fromkeys(post_reads.keys() | validation_points.keys(), before_event))
            ack, terminal_ack_read = read_fresh_terminal_ack(
                owner, verify['retained_delivery_position'], position, commit, rows)
            current()
            ended = time.perf_counter_ns()
            after_cpu = resource.getrusage(resource.RUSAGE_SELF)
            public_sink = position['publicSink']
            actual_scopes = [dict(priorCommits=commit, count=count) for commit, count in actual_read_scopes.items()]
            require(ended > started and commit == len(writes) and checked == guarded and len(decisions) == 3
                    and request_construction is not None and publication_proof is not None
                    and issuance_seen == issuance_by_commit.keys()
                    and run_start_epoch == run_start.keys()
                    and checked_epoch_reads == snapshot_selection['retainedEpochReads']
                    and actual_scopes == snapshot_selection['retainedTransactions']
                    and completed_host_reads == host_batch_proof['count']
                    and not connection.in_transaction and connection.total_changes - changes == sum(writes)
                    and replay['durable_state_digest'](connection) == position['afterSha256']
                    and status.current_fence_metadata(connection, binding)[status.EPOCH_KEY] == position['epochTransition']['after']
                    and retained_delivery_count(connection, status) == index + 2
                    and reopened == digest(expected_payload) and delivered == digest(expected_delivery)
                    and ack['attemptIdSha256'] == public_sink['returned']['attemptIdSha256']
                    and sink == dict(wireBytes=sum(event['bytes'] for event in public_sink['data']), wireSha256=delivered,
                                     rows=public_sink['returned']['rows'], rowsSha256=public_sink['returned']['rowsSha256'],
                                     retainedBytes=public_sink['returned']['retainedBytes']),
                    'Fresh SQLite timing changed committed state, typed rows or terminal acknowledgement')
            samples.append(dict(iteration=index, startedNs=str(started), endedNs=str(ended), wallNs=ended-started,
                cpuUserUs=round((after_cpu.ru_utime-before_cpu.ru_utime)*1e6),
                cpuSystemUs=round((after_cpu.ru_stime-before_cpu.ru_stime)*1e6),
                programSha256=position['programSha256'], beforeSha256=position['beforeSha256'],
                afterSha256=position['afterSha256'], durableWritesByGroup=writes, guardedCommits=checked,
                custodySha256=ack['custodySha256'], publicSink=sink, accountDecisions=decisions,
                requestConstruction=request_construction, requestBeforeCommit=issued, deliveryAuthority=delivery_proof,
                publicationAuthority=publication_proof, stableWriteReadsSha256=write_selection_sha,
                issuanceAuthoritySha256=verified_fresh_write_authority(issuance_authority),
                runStartAuthoritySha256=verified_fresh_write_authority(run_start_proofs),
                payloadAuthoritySha256=verified_fresh_write_authority(payload_proofs),
                stableReadSnapshotsSha256=snapshot_selection_sha, retainedEpochReads=checked_epoch_reads,
                retainedReadTransactionsSha256=digest(fresh_request_wire(dict(
                    currentReadBatches=host_batch_proof, fileOwnersSha256=control['fileCustody']['ownerSha256'],
                    retainedTransactions=actual_scopes))),
                sealedReopenReadSha256=digest(fresh_request_wire(sealed_reopen)),
                sealedReopenSnapshot=sealed_reopen_snapshot,
                terminalAckRead=terminal_ack_read,
                boundedInventoryBatches=len(inventories),
                boundedWriteInventoryBatches=sum(events[start][1] == 'write' for start in inventories)))
        require(connection._closed_eligible() and host_file_custody(binding, status) == control['fileCustody'],
                'Fresh SQLite timing changed its Host files or trace conditions')
    collector['require_closed_connection'](connection)
    require(closed_result_store_identity(database) == identity
            and replay['snapshot_state_digest'](database) == samples[-1]['afterSha256'],
            'Fresh SQLite timing did not close the last original growing state')
    no_hooks()
    receipt = dict(kind='ordinary-python-sqlite-fresh-owner-child/22', purpose=purpose, acceptanceEligible=False,
        profiled=False, firstClose=True, pid=os.getpid(), clock=status_sample_clock, packageVersion=package_version,
        specificationSha256=digest(raw), snapshotSha256=control['snapshotSha256'], storeIdentity=identity,
        seedRun=control['seedRun'],
        closedReplayDatabaseSha256=status.digest(database), samples=samples,
        **{key: control[key] for key in ('source', 'platform', 'cohortSha256', 'stageSha256', 'operation', 'moduleSha256',
            'imageSha256', 'fixtureSha256', 'sqliteQuerySha256', 'environment', 'sqliteVersion', 'settings', 'connectionConditions')})
    with output.open('x') as destination:
        json.dump(receipt, destination, separators=(',', ':'))


def capture_public(projected, workspace, facts, *, selected_operation=operation, measure_growing=False,
                   release_population=False):
    require(not release_population or (measure_growing and version('actql') == '0.0.3'),
            'Release SQLite fresh population requires the selected v0.0.3 installation')
    population = release_sqlite_sample_count if release_population else 2
    state=workspace/'state'
    collector=runpy.run_path(str(scripts/'collect-python-sqlite-controls.py'))
    verify=runpy.run_path(str(scripts/'benchmark-ordinary-processes.py'))
    fixture = verify['python_operation_case'](selected_operation)
    seed_case = verify['python_operation_case'](operation)
    case = casebook['seed'] if selected_operation == operation else casebook['queries'][selected_operation]
    wire = verify['wire']
    require((fixture['text'],fixture['expected'],fixture['resultName'],fixture['options'])==
            (case['text'],case['expected'],result_name,case.get('options', {})), 'Foreign RC fresh SQL fixture')
    expected_payload = wire(fixture['expected'])
    replay=runpy.run_path(str(scripts/'benchmark-python-sqlite-fresh-run.py'))
    import benchmark_python_sqlite_status as settings
    from actql import Client
    from actql_sdk import _local_storage_physical as sqlite_owner
    require(Path(sqlite_owner.__file__).is_relative_to(projected) and
            sqlite_owner._TrackedSQLiteConnection._actql_structural_capture is capture,
            'Original SDK did not acquire the verified staged owner')
    client=None
    public_failure=None
    captures=[]
    replay_workspace = TemporaryDirectory(prefix='actual-owner-replay-',dir=workspace)
    replay_root = Path(replay_workspace.name)
    snapshot = replay_root/'initial.sqlite3'
    sampling = workspace/'fresh-sampling.sqlite3'
    reduced_snapshot = replay_root/'reduced.sqlite3'
    sampling_positions, removed_reads_by_position = [], []
    report=dict(kind='ordinary-python-public-owner-structure/4',source=facts['source'],
                operation=selected_operation,fixtureSha256=digest(wire(fixture)),
                sqliteQuerySha256=digest(wire(case['sqlite'])),
                interpreter=sys.executable,platform=facts['platform'],cohortSha256=facts['cohortSha256'],
                moduleSha256=facts['moduleSha256'], imageSha256=facts['imageSha256'],stageSha256=facts['stageSha256'],
                mode='untimed owner observation',observations=[],firstClose=False,positionCount=population,
                acceptanceEligible=False)
    if release_population:
        report['purpose'] = 'release-population'
    try:
        try:
            client=Client.open(state_dir=state)
            installation,connection,database=collector['ordinary_storage'](client,state)
            original_owner=installation._store._physical
            require(type(original_owner) is sqlite_owner._SQLiteByteDatabase and
                    original_owner._connection is connection and original_owner._ordinary_catalog is True,
                    'Expected the exact ordinary joined SQLite ByteDatabase')
            require(type(connection) is sqlite_owner._TrackedSQLiteConnection,'Expected the actual staged stdlib SQLite owner')
            require_fresh_plain_store(connection)
            report['seed']=run_public(client,seed_case,wire)
            conditions=sqlite_conditions(connection,projected)
            binding = installation.binding
            fences = settings.current_fence_metadata(connection, binding)
            current_authority, account = current_result_authority(installation, report['seed']['run'], fences, settings)
            authorize_standard_saved_result(prepare_standard_saved_result_account(account, current_authority, result_name),
                                            result_name)
            file_custody = host_file_custody(binding, settings)
            epoch = fences[settings.EPOCH_KEY]
            for destination in (snapshot, reduced_snapshot, sampling) if measure_growing else (snapshot,):
                with closing(sqlite3.connect(destination)) as saved:
                    connection.backup(saved)
            for iteration in range(population):
                timeline, reads = [], []
                body_bundles = {} if measure_growing else None
                before=replay['durable_state_digest'](connection)
                with capture.read_statements(connection) as sql_observation:
                    with capture.write_groups(connection, timeline, reads=reads, replay_reads=True,
                                              current_binding=binding, result_sink=True,
                                              body_bundle_returns=body_bundles) as (groups, current):
                        obs=run_public(client,fixture,wire)
                sql_facts = sql_observation.facts()
                after=replay['durable_state_digest'](connection)
                current_files, file_identities = current
                settings.bind_current_file_reads(current_files, file_identities,
                                                 (event for event in timeline if event[0] == 'file'))
                current_fences = settings.current_fence_metadata(connection, binding)
                epoch_after = current_fences[settings.EPOCH_KEY]
                require({**current_fences, settings.EPOCH_KEY: fences[settings.EPOCH_KEY]} == fences
                        and host_file_custody(binding, settings) == file_custody,
                        'Fresh Run changed the protected Host members or SQLite settings fences')
                epoch_transition = fresh_epoch_successor(epoch, epoch_after, timeline, settings.EPOCH_KEY)
                epoch = epoch_after
                calls_by_scope=dict(Counter(row['transactionScope'] for row in reads))
                read_transactions=sum(event==['begin-read'] for family,_,event,*_ in timeline if family=='owned-read')
                require(read_transactions>0 and sum(calls_by_scope.values())==len(reads),
                        'Expected real original SQLite owner read scopes')
                captures.append(write_fresh_tape(replay_root/f'capture-{iteration}.json', dict(timeline=timeline,
                    before=before, after=after, callsByScope=calls_by_scope, readTransactions=read_transactions,
                    **({'bodyBundles': body_bundles} if body_bundles else {}))))
                detailed_reads = summarize_original_reads(reads)
                observed_reads = (dict(packedOriginalOwnerReadGroups=pack_fresh_read_groups(detailed_reads, wire))
                                  if release_population else dict(originalOwnerReadGroups=detailed_reads))
                report['observations'].append(dict(iteration=iteration, **obs, writeGroups=groups,
                    **observed_reads, originalReadStatementCensus=sql_facts,
                    currentFiles=current_files, epochTransition=epoch_transition))
                no_hooks()
        except BaseException as original:
            public_failure=original
            raise
        finally:
            if client is not None:
                try:
                    client.close()
                    report['firstClose']=True
                except BaseException as close_failure:
                    report['closeFailure']=type(close_failure).__name__
                    if public_failure is None:
                        raise
                    public_failure.add_note('First close also returned: '+report['closeFailure'])
        collector['require_closed_connection'](connection)
        inventory=verify['warm_run_inventory'](state)
        expected_refs=[report['seed']['run'],*[item['run'] for item in report['observations']]]
        require(inventory['status']=='observed' and len({value['runDefinitionCid'] for value in expected_refs})==population+1 and
                {row['reference']['runDefinitionCid'] for row in inventory['lineage']}
                =={ref['runDefinitionCid'] for ref in expected_refs},'Closed ledger does not match the original public Runs')
        receipt = closed_ack_evidence(state,database,expected_refs,[1]*(population+1),verify,
                                      [seed_case['expected'], *[fixture['expected']]*population],
                                      current_authority=current_authority, request_fixtures=[seed_case, *[fixture]*population])
        report['seed']['submissionRowSha256'] = receipt['originals'][0]['lineage']['submission']['sha256']
        selected_positions=[]
        for captured, position, closed in zip(
                captures,report['observations'],receipt['originals'][1:],strict=True):
            raw = read_fresh_tape(*captured)
            captured[0].unlink()
            before, after = raw['before'], raw['after']
            groups = position['writeGroups']
            carrier=closed['carrier']
            named = state/'source'/'results'/('payload-' + carrier['materialCid'][7:])
            metadata = named.lstat()
            require(stat.S_ISREG(metadata.st_mode) and carrier['device']==str(metadata.st_dev)
                    and carrier['inode']==str(metadata.st_ino) and named.read_bytes()==expected_payload,
                    'Physical tape and terminal ACK selected different payloads')
            (program, files, file_checks, sink, precommit, publisher, inventory_boundaries, authority_boundaries,
             prewrite_files, publisher_boundary, delivery_boundaries) = physical_program(raw['timeline'], named)
            require(all(sum(check[role] for check in file_checks) == group['observations']
                        for role, group in position['currentFiles']['groups'].items()),
                    'Fresh Run Host file observations differ from their original transaction boundaries')
            publication_start=next(index for index,group in enumerate(groups) if 'payload_record' in group)
            delivery_start = len(groups) - 2
            publication_commit, = (index for index, group in enumerate(groups) if 'public_index' in group)
            attempt, = closed['attempts']
            public_sink = observed_result_sink(sink, attempt, wire, rows=fixture['expected'], prior_commits=delivery_start)
            require(precommit == [dict(phase=phase, priorCommits=delivery_start + ordinal,
                                       preparedWrites=sum(groups[delivery_start + ordinal].values()), origin='saved')
                                  for ordinal, phase in enumerate(('first', 'terminal'))],
                    'Fresh Run did not use its original first and terminal delivery validators in write order')
            obs_ref = position['run']
            publisher_fact = fresh_publisher_fact(obs_ref, closed['storedPublication'])
            require(publisher == [dict(priorCommits=publication_commit, preparedWrites=sum(groups[publication_commit].values()),
                                      fact=publisher_fact)],
                    'Fresh Run did not authorize its original publisher in the staged publication write transaction')
            work=dict(fileOwnerTape='local-file-root/1',ownedReadTape=capture.OWNED_READ_TAPE,
                      ownedReadCallsByScope=raw['callsByScope'],ownedReadTransactions=raw['readTransactions'],
                      readStatementCensus=position['originalReadStatementCensus'],
                      issuance=groups[:publication_start],
                      publication=groups[publication_start:-2],delivery=groups[-2:],payloadOperations=files)
            iteration = position['iteration']
            original_tape = write_fresh_tape(workspace/f'fresh-original-{iteration}.json', dict(iteration=iteration,
                beforeSha256=before,afterSha256=after,program=program,work=work,inventoryBoundaries=inventory_boundaries,
                authorityBoundaries=authority_boundaries, prewriteCurrentFiles=prewrite_files,
                publisherBoundary=publisher_boundary, deliveryBoundaries=delivery_boundaries,
                **({'bodyBundles': raw['bodyBundles']} if 'bodyBundles' in raw else {})))
            selected_positions.append(original_tape)
            tape_sha = retained_program_digest(program)
            position.update(fileEvents=files, sourceWriteGroups=len(groups), terminalAck=attempt,
                            publicSink=public_sink, productPrecommit=precommit, currentFileChecks=file_checks,
                            storedPublication=closed['storedPublication'], resultAuthority=closed['authority'],
                            requestConstruction=closed['requestConstruction'],
                            publisherCommit=publisher,
                            submissionRowSha256=closed['lineage']['submission']['sha256'],
                            sealedPayloadSha256=digest(named.read_bytes()), replayTapeSha256=tape_sha)
            if measure_growing:
                reduced_program, removed, write_selection, snapshot_selection = select_fresh_comparison_reads(
                    program, work, authority_boundaries)
                batches, inventory = plan_fresh_inventory_batches(program, reduced_program, inventory_boundaries, replay)
                snapshot_selection['inventory'] = inventory
                position.update(stableWriteReads=write_selection, stableReadSnapshots=snapshot_selection)
                reduced_calls = dict(Counter(event[1] for event in reduced_program if event[0] == 'owned-read'))
                reduced_transactions = sum(event == ['begin-read'] for event in reduced_program)
                reduced_work = {**work, 'ownedReadCallsByScope': reduced_calls, 'ownedReadTransactions': reduced_transactions}
                del reduced_work['readStatementCensus']
                bundle_returns = bind_body_bundle_returns(reduced_program, raw.get('bodyBundles', {}))
                reduced_position = dict(iteration=iteration, beforeSha256=before, afterSha256=after,
                                        **({'bodyBundles': bundle_returns} if bundle_returns else {}),
                                        program=reduced_program, work=reduced_work, inventoryBatches=batches,
                                        deliveryAuthorityRows=closed['currentAuthorityRows'])
                events, writes = replay['prepare_replay'](reduced_program, reduced_work, expected_payload)
                inventories = replay['prepare_fresh_inventory_batches'](events, batches)
                _, host_batch_proof = fresh_current_read_batches(dict(program=program, work=work,
                    authorityBoundaries=authority_boundaries), reduced_program, inventories, replay)
                position['currentReadBatches'] = host_batch_proof
                sealed_payload = closed['currentAuthorityRows']['payload']
                sealed_reopen = fresh_sealed_reopen_read(
                    events, delivery_start, sealed_payload, bundle_returns, len(expected_payload))
                require(sealed_reopen == fresh_sealed_reopen_read(
                    program, delivery_start, sealed_payload, raw.get('bodyBundles', {}), len(expected_payload)),
                        'Fresh SQLite selected a different original sealed payload read')
                position['sealedReopenRead'] = sealed_reopen
                issuance_authority = fresh_issuance_authority_plan(events, reduced_work['issuance'], fences,
                    position['epochTransition']['before'], file_checks, prewrite_files)
                position['issuanceAuthority'] = issuance_authority
                start_position = dict(ref=obs_ref, storedPublication=closed['storedPublication'],
                                      epochTransition=position['epochTransition'], currentFileChecks=file_checks)
                run_start = fresh_run_start_plan(events, reduced_work['issuance'], fences, start_position,
                                                 prewrite_files, settings, verify)
                run_start_authority = [step['proof'] for step in run_start.values()]
                position['runStartAuthority'] = run_start_authority
                payload = fresh_payload_authority_plan(events, groups[:-2], fences, start_position, prewrite_files,
                    closed['currentAuthorityRows']['payload'], expected_payload, settings)
                payload_authority = [step['proof'] for step in payload.values()]
                position['payloadAuthority'] = payload_authority
                delivery_fences = {**fences, settings.EPOCH_KEY: position['epochTransition']['after']}
                delivery_plan = fresh_delivery_authority_plan(
                    events, writes, delivery_fences, closed['currentAuthorityRows'], bundle_returns)
                require(len(delivery_boundaries) == 2, 'Fresh SQLite lost original delivery validations')
                observed_program = dict(program=program, authorityBoundaries=authority_boundaries)
                post_deliveries = [fresh_post_commit_plan(observed_program, reduced_program, events,
                    delivery_start + ordinal, sealed_payload, len(expected_payload), delivery_fences, boundary)
                    for ordinal, boundary in enumerate(delivery_boundaries)]
                delivery_proof = fresh_delivery_authority_proof(delivery_plan, delivery_start, post=post_deliveries)
                position['deliveryAuthority'] = delivery_proof
                position['deliveryRowsSha256'] = [digest(fresh_request_wire(rows)) for rows in delivery_plan[2]]
                position['postDelivery'] = post_deliveries
                publication_plan = fresh_publication_authority_plan(events, writes, publication_commit, delivery_fences,
                    closed['currentAuthorityRows'], settings.namespace_prefix)
                post_publisher = fresh_post_commit_plan(observed_program, reduced_program, events, publication_commit,
                    sealed_payload, len(expected_payload), delivery_fences, publisher_boundary)
                publication_proof = fresh_publication_authority_proof(publication_plan, publication_plan['originalRows'],
                    publication_commit, dict(ref=obs_ref, storedPublication=closed['storedPublication']),
                    current_authority, post=post_publisher)
                position['publicationAuthority'] = publication_proof
                position['publisherRowsSha256'] = digest(fresh_request_wire(publication_plan['selected']))
                position['postPublisher'] = post_publisher
                removed_reads_by_position.append(removed)
                clock_key, = (event[1] for event in program if event[0] == 'insert' and
                              event[1].startswith(settings.namespace_prefix('client_local_read_evidence')))
                locator, = (event[1] for event in program if event[0] == 'insert' and
                             event[1].startswith(settings.namespace_prefix('delivery_attempt')))
                _, tape_digest = write_fresh_tape(workspace/f'fresh-position-{iteration}.json', reduced_position)
                sampling_positions.append(dict(iteration=iteration, inputSha256=tape_digest,
                    programSha256=retained_program_digest(reduced_program),
                    originalInputSha256=original_tape[1], originalProgramSha256=tape_sha,
                    stableWriteReadsSha256=digest(fresh_request_wire(write_selection)),
                    stableReadSnapshotsSha256=digest(fresh_request_wire(snapshot_selection)),
                    currentReadBatches=host_batch_proof,
                    beforeSha256=before,
                    afterSha256=after, ref=position['run'], clockKey=clock_key, locatorKey=locator, terminalAck=attempt,
                    resultAuthority=closed['authority'], storedPublication=closed['storedPublication'],
                    publicSink=public_sink, epochTransition=position['epochTransition'],
                    currentFileChecks=file_checks, issuanceAuthority=issuance_authority,
                    runStartAuthoritySha256=digest(fresh_request_wire(run_start_authority)),
                    payloadAuthoritySha256=digest(fresh_request_wire(payload_authority)),
                    requestConstruction=closed['requestConstruction'], deliveryAuthority=delivery_proof,
                    publicationAuthority=publication_proof, postPublisher=post_publisher,
                    postDelivery=post_deliveries, sealedReopenRead=sealed_reopen))
        report['closedDatabaseSha256']=receipt['databaseSha256']
        report['terminalAcknowledgements']=receipt['terminalAcknowledgements']
        replay_connection,_=settings.open_under_observed_settings(snapshot,conditions,readonly=False,
                                                                  factory=sqlite_owner._TrackedSQLiteConnection)
        with closing(replay_connection):
            replay_owner=open_replay_owner(replay_connection,sqlite_owner,original_owner._retained_limits,
                                           original_owner._ordinary_catalog)
            report['replayedPositions']=replay['verify_growing_replay'](replay_connection,replay_root,
                (read_fresh_tape(*input_tape) for input_tape in selected_positions),
                dict(expected=fixture['expected'],sqlite=case['sqlite']),read_owner=replay_owner)
        final_state = replay['snapshot_state_digest'](database)
        require(replay['snapshot_state_digest'](snapshot) == final_state,
                'Closed replay state differs from the original final public state')
        report['replayFirstClose']=True
        if measure_growing:
            reduced_root = replay_root/'reduced-payloads'
            reduced_root.mkdir(mode=0o700)
            reduced_connection, _ = settings.open_under_observed_settings(reduced_snapshot, conditions, readonly=False,
                factory=sqlite_owner._TrackedSQLiteConnection)
            with closing(reduced_connection):
                reduced_owner = open_replay_owner(reduced_connection, sqlite_owner, original_owner._retained_limits,
                                                  original_owner._ordinary_catalog)
                reduced_replays = replay['verify_growing_replay'](reduced_connection, reduced_root,
                    (read_fresh_tape(workspace/f'fresh-position-{position["iteration"]}.json', position['inputSha256'])
                     for position in sampling_positions), dict(expected=fixture['expected'], sqlite=case['sqlite']),
                    read_owner=reduced_owner, observe_statements=True)
            collector['require_closed_connection'](reduced_connection)
            require(replay['snapshot_state_digest'](reduced_snapshot) == final_state,
                    'Fresh replay without repeated reads changed the final original Store')
            for original, removed, full, reduced, sampling_position in zip(
                    report['observations'], removed_reads_by_position, report['replayedPositions'], reduced_replays,
                    sampling_positions, strict=True):
                removed_transactions = sum(entry['count'] for entry in original['stableReadSnapshots']['removedTransactions'])
                inventory = original['stableReadSnapshots']['inventory']['groupsByScope']
                inventory_template = digest(replay['FRESH_INVENTORY_SQL'].encode('utf-8'))
                require(all(reduced[key] == full[key] for key in ('iteration', 'beforeSha256', 'afterSha256',
                            'durableWritesByGroup', 'reopenedSha256', 'deliveredSha256'))
                        and reduced['ownedReadTransactions'] + removed_transactions == full['ownedReadTransactions']
                        and reduced['readStatementCensus']['count'] <= full['readStatementCensus']['count']
                        and reduced['readStatementCensus']['countsByTemplateSha256'].get(inventory_template, 0)
                            == sum(group['batches'] for roles in inventory.values() for group in roles.values())
                        and all(full['ownedReadCallsByScope'][scope] == reduced['ownedReadCallsByScope'].get(scope, 0)
                                + removed.get(scope, 0) for scope in full['ownedReadCallsByScope'])
                        and set(reduced['ownedReadCallsByScope']) | set(removed) == set(full['ownedReadCallsByScope'])
                        and 'outside' not in removed,
                        'Fresh replay without repeated reads differs from the original work')
                original['reducedReplay'] = dict(**reduced, removedReadCallsByScope=removed,
                    programSha256=sampling_position['programSha256'])
            report['reducedReplayFirstClose'] = True
        report['connectionConditions']=conditions
        report.update(currentFences=fences, currentFileOwnersSha256=file_custody['ownerSha256'],
                      account=account, currentAuthority=current_authority)
        if measure_growing:
            report.update(sqliteVersion=sqlite3.sqlite_version, packageVersion=version('actql'))
            envelope = dict(**facts, **conditions, operation=selected_operation,
                purpose='release-control' if release_population else 'diagnostic',
                fixtureSha256=report['fixtureSha256'], sqliteQuerySha256=report['sqliteQuerySha256'],
                environment=settings.measured_environment(), sqliteVersion=report['sqliteVersion'],
                packageVersion=report['packageVersion'], database=str(database.relative_to(state)),
                snapshotSha256=settings.digest(sampling), retainedLimits=original_owner._retained_limits,
                seedRun=report['seed']['run'], currentFences=fences, currentAuthority=current_authority,
                account=account, fileCustody=file_custody, positions=sampling_positions)
            with rewind_private_result_store(workspace, database, sampling, receipt['databaseSha256'],
                                             envelope['snapshotSha256'], settings) as identity:
                envelope['storeIdentity'] = identity
                wait, text, received = wait_sqlite_control('fresh', workspace/'needed-fresh.json',
                    workspace/'needed-fresh-receipt.json', sampling, envelope, settings,
                    (384 if release_population else 64) * 1024)
                replayed = settings.digest(database)
                require(received['closedReplayDatabaseSha256'] == replayed
                        and closed_result_store_identity(database) == identity,
                        'Fresh SQLite child did not close its growing original Store')
            require(settings.digest(database) == receipt['databaseSha256'] and closed_result_store_identity(database) == identity,
                    'Fresh SQLite comparison did not restore the exact original private Store')
            report['matchedFreshControl'] = dict(kind='ordinary-python-sqlite-fresh-owner-control/22', wait=wait,
                collectorPid=os.getpid(), receiptText=text, restoredDatabaseSha256=receipt['databaseSha256'])
    finally:
        replay_workspace.cleanup()
        no_hooks()
    return report


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--staging',type=Path,required=True)
    parser.add_argument('--output',type=Path,required=True)
    observers = {'warm-status': capture_status, 'warm-result': capture_retained_result}
    parser.add_argument('--operation', choices=(*fresh_operations, *observers), default=operation)
    parser.add_argument('--sample-matched-status', action='store_true')
    parser.add_argument('--sample-growing-fresh', action='store_true')
    parser.add_argument('--release-fresh-control', action='store_true')
    parser.add_argument('--release-status-control', action='store_true')
    parser.add_argument('--release-result-population', action='store_true')
    args=parser.parse_args()
    if args.sample_growing_fresh and args.operation not in fresh_operations:
        parser.error('--sample-growing-fresh requires a fresh SQL operation')
    if args.release_fresh_control and not args.sample_growing_fresh:
        parser.error('--release-fresh-control requires --sample-growing-fresh')
    if args.sample_matched_status and args.operation != 'warm-status':
        parser.error('--sample-matched-status requires --operation warm-status')
    if args.release_status_control and not args.sample_matched_status:
        parser.error('--release-status-control requires --sample-matched-status')
    if args.release_result_population and args.operation != 'warm-result':
        parser.error('--release-result-population requires --operation warm-result')
    destination=args.staging.parent/'sqlite-controls'/args.operation/'physical-owner-replay.json'
    require(args.output == destination and destination.parent.resolve() == destination.parent
            and not destination.exists() and not destination.is_symlink(),
            'Expected the fresh original RC structural evidence path')
    with TemporaryDirectory(prefix='python-sqlite-owner-',dir=args.staging.parent) as scratch:
        workspace=Path(scratch)
        projected=workspace/'sdk'
        facts, paths, pins, verified = admit(args.staging, projected, result_precommit=(
            args.release_result_population or args.operation in fresh_operations),
            publication_commit=args.operation in fresh_operations)
        try:
            if args.operation in fresh_operations:
                result = capture_public(projected, workspace, facts, selected_operation=args.operation,
                                        measure_growing=args.sample_growing_fresh, release_population=args.release_fresh_control)
            elif args.sample_matched_status:
                result = capture_status(projected, workspace, facts, sample_matched=True,
                                        release_control=args.release_status_control)
            elif args.release_result_population:
                result = capture_retained_result(projected, workspace, facts, release_population=True, measure_result=True)
            else:
                result = observers[args.operation](projected, workspace, facts)
        except BaseException as original:
            try:
                check_unchanged(paths,pins,verified)
            except Exception as audit_error:
                original.add_note('Post-run ordinary install audit failed: ' + type(audit_error).__name__)
            raise
        check_unchanged(paths,pins,verified)
    body = encode_owner_replay(result, args.operation)
    destination.parent.mkdir(parents=True,exist_ok=True)
    require(destination.parent.resolve(strict=True)==destination.parent,'Foreign structural proof parent')
    with destination.open('xb') as output:
        output.write(body)


if __name__=='__main__':
    if len(sys.argv) == 4 and sys.argv[1] == '--measure-owned-status':
        measure_owned_status_control(Path(sys.argv[2]), Path(sys.argv[3]))
    elif len(sys.argv) == 4 and sys.argv[1] == '--measure-owned-fresh':
        measure_owned_fresh_control(Path(sys.argv[2]), Path(sys.argv[3]))
    elif len(sys.argv) == 4 and sys.argv[1] == '--measure-owned-result':
        measure_owned_result_control(Path(sys.argv[2]), Path(sys.argv[3]))
    else:
        main()
