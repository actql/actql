"""Run one shared case through the installed public Python Local facades."""
import asyncio
import hashlib
import inspect
import json
import os
from collections.abc import Mapping
from concurrent.futures import ThreadPoolExecutor
from contextlib import nullcontext
from functools import partial
from pathlib import Path
import sys


def plain(value):
    if isinstance(value, Mapping):
        return {key: plain(item) for key, item in value.items()}
    if isinstance(value, (list, tuple)):
        return [plain(item) for item in value]
    return value


def same_json_value(actual, expected):
    # Python equality alone conflates boolean and numeric cells. Nested array
    # order and declared row/record key order survive the public conversion.
    if type(actual) is not type(expected):
        return False
    if isinstance(expected, list):
        return len(actual) == len(expected) and all(
            same_json_value(left, right) for left, right in zip(actual, expected)
        )
    if isinstance(expected, dict):
        return list(actual) == list(expected) and all(
            same_json_value(actual[key], value) for key, value in expected.items()
        )
    return actual == expected


def validate(case, state, rows):
    assert state["status"] == case["expected"]["status"]
    assert same_json_value(rows, case["expected"]["rows"])


def output_file(path):
    return open(path, "xb", opener=lambda name, flags: os.open(name, flags, 0o600))


def write_row(target, rows, row, case):
    assert len(rows) < len(case["expected"]["rows"])
    row = plain(row)
    target.write((json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8"))
    rows.append(row)


def validate_delivery(delivery, attempt_id, ref, result_name, target):
    assert delivery["kind"] == "found"
    attempt, record, receipt = (delivery[key] for key in ("attempt", "record", "hostReleaseReceipt"))
    assert attempt["attempt_id"] == attempt_id and attempt["result_name"] == result_name
    assert attempt["run_definition_cid"] == ref["runDefinitionCid"]
    assert record["state"] == "succeeded"
    data = Path(target).read_bytes()
    assert record["confirmed_byte_count"] == receipt["delivered_byte_count"] == len(data)
    assert receipt["delivered_sha256"] == hashlib.sha256(data).hexdigest()


def sync(case, directory, original, target):
    from actql import Client

    with Client.open(state_dir=directory) as client:
        if original is None:
            submission = client.new_submission()
            run = client.start_source(case["text"], format=case["format"], submission_ref=submission)
            state = run.wait()
        else:
            submission = original["submission"]
            observed = client.lookup_submission(submission)
            assert observed["kind"] == "ready" and plain(observed["admission"]["ref"]) == original["ref"]
            run = client.attach(original["ref"])
            assert plain(run.ref) == original["ref"]
            state = run.status()
        result_name = case["expected"]["resultName"]
        result = run.result(result_name)
        if original is not None:
            delivery = original["delivery"]
            assert plain(result.delivery_attempt(delivery["attempt"]["attempt_id"])) == delivery
        rows = []
        with output_file(target) as sink, result.rows() as reader:
            for row in reader:
                write_row(sink, rows, row, case)
            sink.flush()
            os.fsync(sink.fileno())
        assert reader.rows_yielded == len(rows)
        validate(case, state, rows)
        delivery = plain(reader.delivery_attempt())
        validate_delivery(delivery, reader.attempt_id, run.ref, result_name, target)
        return plain(submission), plain(run.ref), state["status"], rows, delivery


async def asynchronous(case, directory, original, target):
    from actql import AsyncClient

    async with await AsyncClient.open(state_dir=directory) as client:
        if original is None:
            submission = client.new_submission()
            run = await client.start_source(case["text"], format=case["format"], submission_ref=submission)
            state = await run.wait()
        else:
            submission = original["submission"]
            observed = await client.lookup_submission(submission)
            assert observed["kind"] == "ready" and plain(observed["admission"]["ref"]) == original["ref"]
            run = await client.attach(original["ref"])
            assert plain(run.ref) == original["ref"]
            state = await run.status()
        result_name = case["expected"]["resultName"]
        result = run.result(result_name)
        if original is not None:
            delivery = original["delivery"]
            assert plain(await result.delivery_attempt(delivery["attempt"]["attempt_id"])) == delivery
        rows = []
        with output_file(target) as sink:
            async with result.rows() as reader:
                async for row in reader:
                    write_row(sink, rows, row, case)
                sink.flush()
                os.fsync(sink.fileno())
        assert reader.rows_yielded == len(rows)
        validate(case, state, rows)
        delivery = plain(await reader.delivery_attempt())
        validate_delivery(delivery, reader.attempt_id, run.ref, result_name, target)
        return plain(submission), plain(run.ref), state["status"], rows, delivery


def observe_close():
    print(json.dumps(dict(stage="closed", pid=os.getpid(), clientCloseReturned=True, hostCloseReturned=True)), flush=True)
    assert sys.stdin.readline().strip() == "observed"
    print(json.dumps(dict(stage="close-observation-ack", pid=os.getpid())), flush=True)


def ordered(state_dir, fixture_path, original_path):
    from actql import Client

    raw = Path(fixture_path).read_bytes()
    fixture = json.loads(raw)
    cases = fixture["cases"]
    assert [case["originalId"] for case in cases] == list(range(1, 14))
    fixture_hash = hashlib.sha256(raw).hexdigest()
    fields = {"pid": os.getpid(), "fixtureSha256": fixture_hash}
    client = Client.open(state_dir=state_dir)
    try:
        print(json.dumps(dict(stage="ordered-opened", **fields)), flush=True)
        for case in cases:
            original_id, text, sql_sha256 = (case[key] for key in ("originalId", "text", "sqlSha256"))
            assert hashlib.sha256(text.encode("utf-8")).hexdigest() == sql_sha256
            identity = dict(originalId=original_id, sqlSha256=sql_sha256, **fields)
            print(json.dumps(dict(stage="ordered-query-start", **identity)), flush=True)
            query = client.aql(text)
            rows = plain(query.all(max_rows=1000))
            assert same_json_value(rows, case["rows"]), f"Original Python query {original_id} changed typed rows"
            run = query.execution
            ref = plain(run.ref)
            print(json.dumps(dict(stage="ordered-query-result", rows=rows, ref=ref, **identity)), flush=True)
        result_name = fixture["lastResultName"]
        with run.result(result_name).rows() as reader:
            first = plain(next(reader))
            assert reader.rows_yielded == 1 and same_json_value(first, rows[0])
        delivery = plain(reader.delivery_attempt())
        assert delivery["attempt"]["attempt_id"] == reader.attempt_id
        material = json.dumps(dict(ref=ref, resultName=result_name, delivery=delivery, **fields),
                              ensure_ascii=False, separators=(",", ":")) + "\n"
        with output_file(original_path) as retained:
            retained.write(material.encode("utf-8"))
        print(json.dumps(dict(stage="ordered-early-close", first=first, rowsYielded=1,
                              original=material, **fields)), flush=True)
    except BaseException as primary:
        try:
            client.close()
            observe_close()
        except BaseException as cleanup:
            primary.add_note(f"First close after original Python query failure: {cleanup!r}")
        raise
    client.close()
    observe_close()


def ordered_saved(state_dir, fixture_path, original_path):
    from actql import Client

    raw = Path(fixture_path).read_bytes()
    fixture = json.loads(raw)
    fixture_hash = hashlib.sha256(raw).hexdigest()
    material = Path(original_path).read_bytes()
    original = json.loads(material)
    last = fixture["cases"][-1]
    assert last["originalId"] == 13
    assert original["fixtureSha256"] == fixture_hash and original["pid"] != os.getpid()
    result_name = fixture["lastResultName"]
    assert original["resultName"] == result_name
    early = original["delivery"]
    assert early["record"]["state"] == "cancelled" and early["hostReleaseReceipt"] is None
    case = {"expected": {"rows": last["rows"], "status": "succeeded"}}
    sink_path = original_path + ".saved.jsonl"
    with Client.open(state_dir=state_dir) as client:
        run = client.attach(original["ref"])
        ref = plain(run.ref)
        assert ref == original["ref"]
        status = run.status()
        result = run.result(result_name)
        early_attempt = early["attempt"]["attempt_id"]
        assert plain(result.delivery_attempt(early_attempt)) == early
        rows = []
        with output_file(sink_path) as sink, result.rows() as reader:
            for row in reader:
                write_row(sink, rows, row, case)
            sink.flush()
            os.fsync(sink.fileno())
        assert reader.rows_yielded == len(rows) and reader.attempt_id != early_attempt
        validate(case, status, rows)
        delivery = plain(reader.delivery_attempt())
        validate_delivery(delivery, reader.attempt_id, ref, result_name, sink_path)
        assert plain(result.delivery_attempt(early_attempt)) == early
    print(json.dumps(dict(stage="ordered-saved-result", pid=os.getpid(), originalPid=original["pid"],
                          fixtureSha256=fixture_hash, originalSha256=hashlib.sha256(material).hexdigest(),
                          ref=ref, resultName=result_name, rows=rows, delivery=delivery,
                          earlyDelivery=early, submissionCalls=0)), flush=True)
    observe_close()


def parity():
    facade, phase, state_dir, fixture_path, original_path = sys.argv[1:]
    assert facade in ("sync", "async") and phase in ("run", "saved")
    raw = Path(fixture_path).read_bytes()
    case = json.loads(raw)
    fixture_hash = hashlib.sha256(raw).hexdigest()
    original = json.loads(Path(original_path).read_bytes()) if phase == "saved" else None
    if original is not None:
        assert original["pid"] != os.getpid() and original["fixtureSha256"] == fixture_hash
    sink_path = original_path + "." + phase + ".jsonl"
    if facade == "sync":
        submission, ref, status, rows, delivery = sync(case, state_dir, original, sink_path)
    else:
        submission, ref, status, rows, delivery = asyncio.run(asynchronous(case, state_dir, original, sink_path))
    if original is None:
        with open(original_path, "x", encoding="utf-8", opener=lambda name, flags: os.open(name, flags, 0o600)) as target:
            json.dump(dict(pid=os.getpid(), fixtureSha256=fixture_hash, submission=submission, ref=ref, delivery=delivery), target)
    print(json.dumps(dict(stage="observed", phase=phase, runtime="python-" + facade, pid=os.getpid(),
                          fixtureSha256=fixture_hash, caseId=case["id"], ref=ref, status=status,
                          resultName=case["expected"]["resultName"], rows=rows, readerComplete=True,
                          submissionCalls=1 if phase == "run" else 0, delivery=delivery,
                          originalDeliveryRecovered=original is not None)), flush=True)
    observe_close()


async def workload(facade, phase, state_dir, fixture_path, receipt_path, previous_path=None, *, observer=None):
    from actql import AsyncClient, Client, ClientError

    raw = Path(fixture_path).read_bytes()
    request = json.loads(raw)
    identity = hashlib.sha256(raw).hexdigest()
    assert facade in ('sync', 'async') and phase in ('fresh', 'saved')
    assert request['facade'] == 'python-' + facade and request['profile'] == 'default'
    assert request['sqlSha256'] == hashlib.sha256(request['text'].encode('utf-8')).hexdigest()
    if request['format'] == 'sql':
        assert request['id'] == 'currentness-select-1' and request['text'] == 'SELECT 1 AS n'
        assert 'originalId' not in request and 'corpusSha256' not in request and request['outputKind'] == 'result'
    else:
        assert request['format'] == 'aql-text'
    if 'expectedCheck' in request:
        assert request['id'] == 'compat-23' and request['expectedCheck'] == 'ordinary-array-refused'
    assert (phase == 'saved') == (previous_path is not None)
    previous = json.loads(Path(previous_path).read_bytes()) if previous_path is not None else None
    if previous is not None:
        assert previous['mode'] == 'fresh' and previous['firstClose'] and previous['requestSha256'] == identity
        assert previous['pid'] != os.getpid()
    envelope = dict(requestSha256=identity, pid=os.getpid(), mode=phase, firstClose=False, operations=[])
    loop = asyncio.get_running_loop()
    runner = ThreadPoolExecutor(max_workers=1) if facade == 'sync' else None

    async def invoke(method, *args, **kwargs):
        if runner is not None:
            return await loop.run_in_executor(runner, partial(method, *args, **kwargs))
        value = method(*args, **kwargs)
        return await value if inspect.isawaitable(value) else value

    def observe_phase(name, contract):
        if observer is None:
            return nullcontext()
        phases = envelope.setdefault('clientOperationPhases', [])
        ordinal = len(phases) + 1
        label = f'{contract or name}:{ordinal}'
        phases.append(dict(ordinal=ordinal, phase=label, sdkPhase=name, operation=contract))
        return observer.operation(label)

    async def operation(name, contract, method, *args, **kwargs):
        row = dict(name=name, returned=False)
        envelope['operations'].append(row)
        with observe_phase(name, contract):
            value = await invoke(method, *args, **kwargs)
        row['returned'] = True
        return value

    async def deliver(run, name, position, original_result):
        result = await invoke(run.result, name)
        original_delivery = original_result['delivery'] if original_result is not None else None
        if original_delivery is not None:
            with observe_phase('result', 'delivery-attempt'):
                observed = await invoke(result.delivery_attempt, original_delivery['attempt']['attempt_id'])
            assert plain(observed) == original_delivery
        receipt_file = Path(receipt_path)
        target = receipt_file.with_name(f'{receipt_file.stem}-result-{position}.jsonl')
        count = 0
        with observe_phase('result', 'read'):
            reader = await invoke(result.rows)
            with output_file(target) as sink:
                if facade == 'async':
                    async with reader:
                        async for row in reader:
                            sink.write((json.dumps(plain(row), ensure_ascii=False, separators=(',', ':')) + '\n').encode())
                            count += 1
                else:
                    def stream_sync():
                        rows = 0
                        with reader:
                            for row in reader:
                                sink.write((json.dumps(plain(row), ensure_ascii=False, separators=(',', ':')) + '\n').encode())
                                rows += 1
                        return rows

                    count = await invoke(stream_sync)
                sink.flush()
                os.fsync(sink.fileno())
            assert reader.rows_yielded == count
        with observe_phase('result', 'delivery-attempt'):
            outcome = await invoke(reader.delivery_attempt)
        delivery = plain(outcome)
        validate_delivery(delivery, reader.attempt_id, run.ref, name, target)
        if original_delivery is not None:
            assert reader.attempt_id != original_delivery['attempt']['attempt_id']
            for key in ('result_artifact_cid', 'result_manifest_cid'):
                assert delivery['attempt'][key] == original_delivery['attempt'][key]
            for key in ('delivered_sha256', 'delivered_byte_count'):
                assert delivery['hostReleaseReceipt'][key] == original_delivery['hostReleaseReceipt'][key]
        return dict(name=name, output=target.name, rows=count, delivery=delivery)

    client = None
    if observer is not None:
        observer.start()
    try:
        client = await operation('open', None, (Client if facade == 'sync' else AsyncClient).open, state_dir=state_dir)
        if previous is None:
            if request['format'] == 'aql-text':
                check = await operation('check', 'check', client.check, request['text'], kind='text', scope='bound_input', format='aql')
                envelope['check'] = plain(check)
                if ('expectedCheck' in request or
                        envelope['check'].get('report', {}).get('runnable', {}).get('verdict') == 'no'):
                    return
            submission = await operation('new-submission', None, client.new_submission)
            run = await operation('start', 'submit-intent', client.start_source, request['text'], format=request['format'], submission_ref=submission)
            status = await operation('wait', 'wait', run.wait)
        else:
            original = previous['result']
            submission = original['submission']
            observed = await operation('lookup-original', 'lookup-submission', client.lookup_submission, submission)
            assert observed['kind'] == 'ready' and plain(observed['admission']['ref']) == original['ref']
            run = await operation('saved', 'attach', client.attach, original['ref'])
            assert plain(run.ref) == original['ref']
            status = await operation('status', 'status', run.status)
        result = dict(submission=plain(submission), ref=plain(run.ref), status=plain(status), results=[],
                      submissionCalls=1 if previous is None else 0)
        envelope['result'] = result
        if status['status'] == 'succeeded':
            names = [name for name, availability in status['result_availability'].items()
                     if availability['state'] == 'available']
            original_results = previous['result']['results'] if previous is not None else None
            if original_results is not None:
                assert names == [item['name'] for item in original_results]
            for position, name in enumerate(names):
                row = dict(name='result', resultName=name, returned=False)
                envelope['operations'].append(row)
                prior = original_results[position] if original_results is not None else None
                result['results'].append(await deliver(run, name, position, prior))
                row['returned'] = True
    except ClientError as failure:
        envelope['publicFailure'] = dict(code=failure.code, type=type(failure).__name__,
                                         operation=envelope['operations'][-1]['name'])
        causes = []
        current = getattr(failure, 'original_error', None)
        while current is not None and len(causes) < 8:
            causes.append(dict(type=type(current).__name__, code=getattr(current, 'code', None)))
            current = getattr(current, 'original_error', None) or current.__cause__
        if causes:
            envelope['publicFailure']['causes'] = causes
    finally:
        try:
            if client is not None:
                await operation('close', None, client.close if facade == 'sync' else client.aclose)
                envelope['firstClose'] = True
        finally:
            if runner is not None:
                runner.shutdown()
            if observer is not None:
                observer.stop()
                envelope['proof'] = observer.report()
            with output_file(receipt_path) as sink:
                sink.write((json.dumps(envelope, ensure_ascii=False) + '\n').encode('utf-8'))
            if envelope['firstClose']:
                observe_close()


if __name__ == "__main__":
    if sys.argv[1:2] == ["--ordered"]:
        ordered(*sys.argv[2:])
    elif sys.argv[1:2] == ["--ordered-saved"]:
        ordered_saved(*sys.argv[2:])
    elif sys.argv[1:2] == ["--workload"]:
        asyncio.run(workload(*sys.argv[2:]))
    elif sys.argv[1:2] == ["--workload-observed"]:
        from runpy import run_path
        observer_class = run_path(str(Path(__file__).with_name("ordinary-parity-python-observer.py")))["InstalledPythonObservation"]
        asyncio.run(workload(*sys.argv[2:], observer=observer_class()))
    else:
        parity()
