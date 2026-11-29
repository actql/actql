"""Capture and replay the selected fresh Run's durable payload and read."""
from contextlib import contextmanager
import hashlib
import json
import os

STORED = b'[{"id":1}]'
DELIVERED = b'{"id":1}\n'


def result_payloads(rows):
    def wire(value):
        return json.dumps(value, separators=(',', ':'), ensure_ascii=False).encode()

    return wire(rows), b''.join(wire(row) + b'\n' for row in rows)


def materialize_original_result(stored, expected_delivery):
    rows = json.loads(stored)
    _, output = result_payloads(rows)
    if output != expected_delivery:
        raise ValueError('Result differs from the independent typed row and byte oracle')
    return hashlib.sha256(output).hexdigest()

@contextmanager
def observe_payload_io(timeline):
    """Retain successful operations and inode identity, without paths or body bytes."""
    observed = 0
    calls = {name: getattr(os, name) for name in ('write', 'pread', 'fsync', 'close', 'link', 'unlink')}

    def record(name, identity, **detail):
        nonlocal observed
        if observed >= 10000:
            # The positive fixture should never approach this bound.
            return
        observed += 1
        timeline.append(('file', identity, name, detail))

    def descriptor_call(name):
        def call(fd, *args):
            try:
                st = os.fstat(fd)
            except OSError:
                # Do not change the original syscall's result, even on a stale FD.
                return calls[name](fd, *args)
            result = calls[name](fd, *args)
            detail = {'writtenBytes': result} if name == 'write' else {}
            if name == 'pread':
                detail = dict(readBytes=len(result), requestedBytes=args[0], offset=args[1])
            record(name, (st.st_dev, st.st_ino), descriptor=fd, **detail)
            return result
        return call

    def name_call(name):
        def call(path, *args, **options):
            directory = options.get('src_dir_fd' if name == 'link' else 'dir_fd')
            try:
                st = os.stat(path, dir_fd=directory, follow_symlinks=False)
            except OSError:
                return calls[name](path, *args, **options)
            result = calls[name](path, *args, **options)
            record(name, (st.st_dev, st.st_ino))
            return result
        return call

    try:
        for name in ('write', 'pread', 'fsync', 'close'):
            setattr(os, name, descriptor_call(name))
        for name in ('link', 'unlink'):
            setattr(os, name, name_call(name))
        yield
        if observed >= 10000:
            raise ValueError('Fresh payload observation exceeded its bound')
    finally:
        for name, call in calls.items():
            setattr(os, name, call)


def durable_events(timeline, payload):
    file, directory = payload.stat(), payload.parent.stat()
    owners = {(file.st_dev, file.st_ino): 'payload', (directory.st_dev, directory.st_ino): 'directory'}
    streams = {}
    next_reader = 1
    for kind, *event in timeline:
        if kind == 'sqlite':
            group, command = event
            if group:
                yield command
        else:
            identity, action, observed = event
            if identity not in owners:
                continue
            owner, detail = owners[identity], dict(observed)
            descriptor = detail.pop('descriptor', None)
            if descriptor is not None and owner == 'payload':
                if action == 'write':
                    streams.setdefault(descriptor, 'writer')
                elif action == 'pread' and descriptor not in streams:
                    streams[descriptor] = f'reader-{next_reader}'
                    next_reader += 1
                if descriptor not in streams:
                    raise ValueError('Unbound original payload descriptor')
                detail['stream'] = streams.pop(descriptor) if action == 'close' else streams[descriptor]
            yield ['file', dict(owner=owner, action=action, **detail)]
    if streams:
        raise ValueError('Original payload descriptors did not close')


def saved_delivery_operations(timeline, payload):
    commits, writing, operations = 0, False, []
    for kind, *parts in durable_events(timeline, payload):
        if kind == 'begin':
            writing = True
        elif kind == 'commit':
            writing = False
            commits += 1
        elif kind == 'file':
            if writing:
                raise ValueError('Saved payload operation crossed an open write transaction')
            operations.append(dict(parts[0], afterCommits=commits))
    if writing or commits != 3:
        raise ValueError('Saved delivery requires three completed write transactions')
    return operations


def require_payload_operations(operations, payload_bytes):
    """Admit the observed staged, sealed, reopened and delivered original."""
    expected = [('directory', 'fsync', None), ('payload', 'link', None), ('directory', 'fsync', None),
                ('payload', 'unlink', None), ('directory', 'fsync', None)]
    sizes = [step['writtenBytes'] for step in operations if step['action'] == 'write']
    complete = expected + [('payload', 'write', 'writer')] * len(sizes) + [
        ('payload', 'fsync', 'writer'), ('payload', 'pread', 'writer'),
        ('payload', 'fsync', 'writer'), ('payload', 'close', 'writer'),
        ('payload', 'link', None), ('directory', 'fsync', None), ('payload', 'unlink', None),
        ('directory', 'fsync', None), ('payload', 'pread', 'reader-1'), ('payload', 'close', 'reader-1'),
        ('payload', 'pread', 'reader-2'), ('payload', 'pread', 'reader-3'),
    ]
    layout = [(step['owner'], step['action'], step.get('stream')) for step in operations]
    reads = [step for step in operations if step['action'] == 'pread']
    if (layout[:-2] != complete
            or sorted(layout[-2:]) != [('payload', 'close', 'reader-2'), ('payload', 'close', 'reader-3')]
            or not sizes or any(type(size) is not int or size <= 0 for size in sizes)
            or sum(sizes) != payload_bytes or any(step['readBytes'] != payload_bytes
                or step['offset'] != 0 or not payload_bytes <= step['requestedBytes'] <= 65536 for step in reads)):
        raise ValueError('Fresh payload did not follow the observed durable publish and delivery sequence')


PHYSICAL_FILE_OWNER_TAPE = 'local-file-root/1'

# The current small named Result has two directory owners and two independent
# final reads. Keep the original owner site and root role on each entry.
_ADOPTION = [
    ('sync_area_creation', 'directory', 'fsync', 'results'),
    ('sync_creation', 'directory', 'fsync', 'allocation'),
    ('advance_adoption', 'payload', 'link', None),
    ('advance_adoption', 'directory', 'fsync', 'results'),
    ('advance_adoption', 'directory', 'fsync', 'allocation'),
    ('advance_adoption', 'payload', 'unlink', None),
    ('advance_adoption', 'directory', 'fsync', 'allocation'),
    ('advance_adoption', 'directory', 'fsync', 'results'),
]
_FINALIZATION = [
    ('sync', 'payload', 'fsync', None),
    ('advance_snapshot', 'payload', 'pread', None),
    ('advance_finalization', 'payload', 'fsync', None),
    ('_stop_writer_descriptor', 'payload', 'close', None),
    ('advance_finalization', 'payload', 'link', None),
    ('advance_finalization', 'directory', 'fsync', 'results'),
    ('advance_finalization', 'payload', 'unlink', None),
    ('advance_finalization', 'directory', 'fsync', 'results'),
]
_DELIVERY = [
    ('read_reader', 'payload', 'pread', None),
    ('close_reader', 'payload', 'close', None),
    ('close', 'directory', 'close', 'allocation'),
    ('read_original', 'payload', 'pread', None),
    ('close_original', 'payload', 'close', None),
    ('close', 'directory', 'close', 'allocation'),
]
_TRANSFER_ROOTS = {
    ('advance_adoption', 'link'): ['allocation', 'results'],
    ('advance_adoption', 'unlink'): ['allocation'],
    ('advance_finalization', 'link'): ['results', 'results'],
    ('advance_finalization', 'unlink'): ['results'],
}


def require_physical_file_owner_operations(operations, payload_bytes, fresh):
    sizes = [step.get('writtenBytes') for step in operations if step['action'] == 'write']
    layout = [(step['site'], step['owner'], step['action'], step.get('directory')) for step in operations]
    expected = (_ADOPTION + [('append', 'payload', 'write', None)] * len(sizes) + _FINALIZATION + _DELIVERY)
    if (layout != expected or not sizes or any(type(size) is not int or size <= 0 for size in sizes)
            or sum(sizes) != payload_bytes):
        raise ValueError('Physical file owner operations differ from the original transfer and delivery')
    for step in operations:
        if step.get('roots') != _TRANSFER_ROOTS.get((step['site'], step['action'])):
            raise ValueError('Physical file owner moved across foreign directory roles')
        if step['action'] == 'pread' and (step.get('readBytes') != payload_bytes or step.get('offset') != 0 or
                type(step.get('requestedBytes')) is not int or not payload_bytes <= step['requestedBytes'] <= 65536):
            raise ValueError('Physical file owner did not read the exact original payload')
    before_delivery = len(fresh['issuance']) + len(fresh['publication'])
    publication_indexes = [len(fresh['issuance']) + i for i, group in enumerate(fresh['publication'])
                           if 'public_index' in group]
    if len(publication_indexes) != 1 or len(fresh['delivery']) != 2:
        raise ValueError('Physical file owner requires an original publication index and both delivery commits')
    before_index = publication_indexes[0]
    early = [step['afterCommits'] for step in operations[:-len(_DELIVERY)]]
    late = [step['afterCommits'] for step in operations[-len(_DELIVERY):]]
    if (any(type(boundary) is not int or boundary <= 0 for boundary in early + late)
            or early[:2] != [early[2] - 2, early[2] - 1] or len(set(early[2:])) != 1 or early[2] >= before_index
            or late != [before_index, before_delivery, before_delivery, before_delivery,
                        before_delivery + 2, before_delivery + 2]):
        raise ValueError('Physical file owner operations crossed an original SQLite commit boundary')
    writes = [*fresh['issuance'], *fresh['publication']]
    if (any('publication_payload_allocation' not in writes[position - 1] for position in early[:2])
            or 'payload_record' not in writes[early[2] - 1]):
        raise ValueError('Physical file owner does not retain the original allocation and handoff commits')


def require_saved_payload_reads(operations):
    read = dict(owner='payload', action='pread', readBytes=len(STORED), requestedBytes=len(STORED), offset=0)
    close = dict(owner='payload', action='close', afterCommits=3)
    if operations != [dict(read, stream='reader-1', afterCommits=0), dict(read, stream='reader-2', afterCommits=2),
                      dict(close, stream='reader-2'), dict(close, stream='reader-1')]:
        raise ValueError('Observed Saved delivery must verify, materialize and close around its original commits')


class _ReplayPayload:
    def __init__(self, root, original, expected_delivery, position, materialize):
        self.root = root
        self.original = original
        self.expected_delivery = expected_delivery
        self.materialize = materialize
        self.offset = 0
        self.reopened_sha = self.delivered_sha = None
        self.suffix = '' if position is None else f'-{position:06d}'
        self.descriptors = {}
        self.identity = None

    def close(self):
        while self.descriptors:
            _, descriptor = self.descriptors.popitem()
            os.close(descriptor)

    def write(self, descriptor, size):
        if os.write(descriptor, self.original[self.offset:self.offset + size]) != size:
            raise ValueError('Fresh control did not write the full original payload')
        self.offset += size

    def read(self, descriptor, operation):
        named = os.fstat(descriptor)
        if (named.st_dev, named.st_ino, named.st_size) != (
                self.identity.st_dev, self.identity.st_ino, len(self.original)):
            raise ValueError('Reopened payload is not the original sealed file')
        stored = os.pread(descriptor, operation['requestedBytes'], operation['offset'])
        if stored != self.original:
            raise ValueError('Reopened payload differs from the original bytes')
        return stored


class PayloadReplay(_ReplayPayload):
    def __init__(self, root, original, expected_delivery, *, position=None, materialize=materialize_original_result):
        super().__init__(root, original, expected_delivery, position, materialize)
        suffix = self.suffix
        allocated, staged, self.published = ('allocated'+suffix, 'staged'+suffix, 'published'+suffix)
        self.descriptors = {'writer': os.open(allocated, os.O_CREAT | os.O_EXCL | os.O_RDWR | os.O_NOFOLLOW,
                                             0o600, dir_fd=root)}
        self.identity = os.fstat(self.descriptors['writer'])
        self.aliases = iter([(allocated, staged), (staged, self.published)])
        self.retired = iter([allocated, staged])

    def apply(self, operation):
        action = operation['action']
        stream = operation.get('stream')
        if action == 'fsync':
            os.fsync(self.root if operation['owner'] == 'directory' else self.descriptors[stream])
        elif action == 'link':
            before, after = next(self.aliases)
            os.link(before, after, src_dir_fd=self.root, dst_dir_fd=self.root, follow_symlinks=False)
        elif action == 'unlink':
            os.unlink(next(self.retired), dir_fd=self.root)
        elif action == 'write':
            self.write(self.descriptors[stream], operation['writtenBytes'])
        elif action == 'pread':
            if stream not in self.descriptors:
                self.descriptors[stream] = os.open(self.published, os.O_RDONLY | os.O_NOFOLLOW, dir_fd=self.root)
            stored = self.read(self.descriptors[stream], operation)
            if stream == 'reader-1':
                self.reopened_sha = hashlib.sha256(stored).hexdigest()
            if stream == 'reader-3':
                self.delivered_sha = self.materialize(stored, self.expected_delivery)
        elif action == 'close':
            os.close(self.descriptors.pop(stream))
        else:
            raise ValueError('Unexpected fresh payload operation')


class PhysicalFileOwnerReplay(_ReplayPayload):
    """Reproduce the selected LocalFileRoot allocation, transfer and read roles."""

    def __init__(self, root, original, expected_delivery, *, position=None, materialize=materialize_original_result):
        super().__init__(root, original, expected_delivery, position, materialize)
        self.allocation = None
        self.allocation_identity = None
        self.alloc_name = 'allocation' + self.suffix
        self.staged = 'staged' + self.suffix
        self.published = 'published' + self.suffix

    def close(self):
        try:
            super().close()
        finally:
            if self.allocation is not None:
                os.close(self.allocation)
                self.allocation = None

    def _directory(self, role):
        return self.root if role == 'results' else self.allocation

    def _open_reader(self, key):
        self.descriptors[key] = os.open(self.published, os.O_RDONLY | os.O_NOFOLLOW, dir_fd=self.root)
        return self.descriptors[key]

    def _open_allocation(self):
        self.allocation = os.open(self.alloc_name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=self.root)
        info = os.fstat(self.allocation)
        actual = (info.st_dev, info.st_ino)
        if self.allocation_identity is None:
            self.allocation_identity = actual
        elif actual != self.allocation_identity:
            raise ValueError('Physical file owner allocation directory changed before reuse')

    def apply(self, operation):
        site, action = operation['site'], operation['action']
        if action == 'fsync':
            self._sync(operation)
        elif action in ('link', 'unlink'):
            self._transfer(site, action)
        elif action == 'write':
            self.write(self.descriptors['writer'], operation['writtenBytes'])
        elif action == 'pread':
            self._read(site, operation)
        elif action == 'close':
            if operation['owner'] == 'directory':
                if self.allocation is None:
                    raise ValueError('Physical file owner lost its original allocation descriptor')
                os.close(self.allocation)
                self.allocation = None
            else:
                key = {'_stop_writer_descriptor': 'writer', 'close_reader': 'live', 'close_original': 'saved'}[site]
                os.close(self.descriptors.pop(key))
        else:
            raise ValueError('Unsupported physical file owner operation')

    def _sync(self, operation):
        site = operation['site']
        if site == 'sync_area_creation':
            os.mkdir(self.alloc_name, mode=0o700, dir_fd=self.root)
            self._open_allocation()
        elif site == 'sync_creation':
            self.descriptors['writer'] = os.open('allocated', os.O_CREAT | os.O_EXCL | os.O_RDWR | os.O_NOFOLLOW,
                                                  0o600, dir_fd=self.allocation)
            self.identity = os.fstat(self.descriptors['writer'])
        descriptor = (self._directory(operation['directory']) if operation['owner'] == 'directory'
                      else self.descriptors['writer'])
        os.fsync(descriptor)

    def _transfer(self, site, action):
        if site == 'advance_adoption':
            before, after, origin = 'allocated', self.staged, self.allocation
        else:
            before, after, origin = self.staged, self.published, self.root
        if action == 'link':
            os.link(before, after, src_dir_fd=origin, dst_dir_fd=self.root, follow_symlinks=False)
        else:
            os.unlink(before, dir_fd=origin)

    def _read(self, site, operation):
        if site == 'advance_snapshot':
            self.read(self.descriptors['writer'], operation)
        elif site == 'read_reader':
            stored = self.read(self._open_reader('live'), operation)
            self.reopened_sha = hashlib.sha256(stored).hexdigest()
        else:
            self._open_allocation()
            stored = self.read(self._open_reader('saved'), operation)
            self.delivered_sha = self.materialize(stored, self.expected_delivery)
