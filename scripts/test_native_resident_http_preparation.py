"""Source-only orchestration controls; no fixture library is compiled/loaded."""
import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest
import urllib.error
from unittest.mock import patch

SPEC=importlib.util.spec_from_file_location('http_preparation',Path(__file__).with_name('prepare-native-resident-http-component.py'))
P=importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(P)


class SignedInputs(unittest.TestCase):
    @staticmethod
    def response(raw, url='https://source.example.invalid/original'):
        class Response:
            def __enter__(self):return self
            def __exit__(self,*_):return False
            def geturl(self):return url
            def read(self,limit):return raw[:limit]
        return Response()

    def test_gateway_outage_uses_spaced_retries_of_the_same_pinned_input(self):
        raw=b'pinned immutable Source'
        expected={'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}
        now=[0.0];calls=[]
        def sleep(seconds):now[0]+=seconds
        def download(request,*,timeout):
            self.assertEqual(request.full_url,'https://source.example.invalid/original')
            calls.append((now[0],timeout))
            if now[0]<45:
                raise urllib.error.HTTPError(request.full_url,504,'Gateway timeout',None,None)
            return self.response(raw)
        with tempfile.TemporaryDirectory() as directory:
            destination=Path(directory)/'original'
            with patch.object(P.time,'monotonic',side_effect=lambda:now[0]),\
                    patch.object(P.time,'sleep',side_effect=sleep),\
                    patch.object(P.urllib.request,'urlopen',side_effect=download):
                self.assertEqual(P.acquire('https://source.example.invalid/original',expected,destination,None,120),destination)
            self.assertEqual(destination.read_bytes(),raw)
        self.assertEqual([time for time,_ in calls],[0,20,40,60])
        self.assertTrue(all(timeout<=60 for _,timeout in calls))

    def test_transient_retries_do_not_reset_the_original_download_deadline(self):
        now=[0.0];calls=[];failures=[]
        def sleep(seconds):now[0]+=seconds
        def download(request,*,timeout):
            calls.append((now[0],timeout))
            failure=urllib.error.HTTPError(request.full_url,504,'Gateway timeout',None,None)
            failures.append(failure)
            raise failure
        with tempfile.TemporaryDirectory() as directory:
            destination=Path(directory)/'original'
            with patch.object(P.time,'monotonic',side_effect=lambda:now[0]),\
                    patch.object(P.time,'sleep',side_effect=sleep),\
                    patch.object(P.urllib.request,'urlopen',side_effect=download):
                with self.assertRaises(urllib.error.HTTPError) as raised:
                    P.acquire('https://source.example.invalid/original',{'bytes':1,'sha256':'0'*64},destination,None,45)
                self.assertIs(raised.exception,failures[-1])
            self.assertFalse(destination.exists())
        self.assertEqual(calls,[(0,45),(20,25),(40,5)])

    def test_release_key_uses_exact_source_or_original_without_network(self):
        key=json.loads((P.ROOT/'scripts/native-http-component-source.json').read_text())['upstream']['releaseKey']
        source=P.ROOT/key['sourcePath']
        with tempfile.TemporaryDirectory() as raw:
            destination=Path(raw)/'downloaded-key'
            with patch.object(P.urllib.request,'urlopen',side_effect=urllib.error.URLError('Network is unreachable')) as network:
                for original in (None,source):
                    with self.subTest(explicit=original is not None):
                        self.assertEqual(P.acquire_release_key(key,destination,original,1),source)
                network.assert_not_called()
            self.assertFalse(destination.exists())

    def test_bad_source_key_refuses_without_keyserver_fallback(self):
        key=json.loads((P.ROOT/'scripts/native-http-component-source.json').read_text())['upstream']['releaseKey']
        with tempfile.TemporaryDirectory() as raw:
            root=Path(raw);source=root/key['sourcePath'];source.parent.mkdir(parents=True)
            source.write_bytes(b'x'*key['bytes'])
            with patch.object(P,'ROOT',root),patch.object(P.urllib.request,'urlopen',side_effect=AssertionError('network fallback')) as network:
                with self.assertRaisesRegex(ValueError,'original HTTP preparation input differs'):
                    P.acquire_release_key(key,root/'output',None,1)
                source.unlink()
                with self.assertRaises((OSError,ValueError)):
                    P.acquire_release_key(key,root/'output',None,1)
                network.assert_not_called()
            self.assertFalse((root/'output').exists())

    def test_unavailable_download_does_not_publish_unverified_input(self):
        with tempfile.TemporaryDirectory() as raw:
            destination=Path(raw)/'download'
            with patch.object(P.urllib.request,'urlopen',side_effect=urllib.error.URLError('Network is unreachable')):
                with self.assertRaises(urllib.error.URLError):
                    P.acquire('https://unused',{'bytes':1,'sha256':'0'*64},destination,None,1)
            self.assertFalse(destination.exists())

    def test_original_metadata_roundtrips_as_exact_decimal_strings(self):
        with tempfile.TemporaryDirectory() as raw:
            path=Path(raw)/'original';path.write_bytes(b'original');current=path.stat()
            item=P.HTTP.original(path)
            for key,value in [('dev',current.st_dev),('ino',current.st_ino),('mode',current.st_mode)]:
                self.assertEqual(item[key],str(value))
                self.assertEqual(json.loads(json.dumps(item))[key],str(value))

    def test_changed_original_is_refused_without_downloading_or_copying(self):
        with tempfile.TemporaryDirectory() as raw:
            root=Path(raw);original=root/'original';original.write_bytes(b'changed')
            with patch.object(P.urllib.request,'urlopen',side_effect=AssertionError('network fallback')):
                with self.assertRaisesRegex(ValueError,'original HTTP preparation input differs'):
                    P.acquire('https://unused',{'bytes':1,'sha256':'0'*64},root/'output',original,1)
            self.assertFalse((root/'output').exists())


class LinuxInspectionTools(unittest.TestCase):
    """Real input/alias/receipt checks with explicit build and inspector ports."""

    def produce(self, root, *, change_tool=False, missing_tool=False, repeat=False):
        source='a'*40
        (root/'scripts').mkdir()
        lifetime=root/'src/platform_native/http_client'
        lifetime.mkdir(parents=True)
        for path in (root/'scripts/produce-native-remote-scoped-runtime.py',
                     root/'scripts/produce-native-http-tls.py',
                     lifetime/'component_tls_lifetime.c', lifetime/'component_tls_lifetime.h'):
            path.write_bytes(b'Explicit source fixture; never compiled')
        curl=root/'curl-source';curl.mkdir()
        (curl/'COPYING').write_text('Fixture license')
        (curl/'configure').write_text('Explicit configure port')
        archive=root/'curl.tar.xz'
        with tarfile.open(archive,'w:xz') as stream:stream.add(curl,arcname='curl-test')
        signature=root/'signature';signature.write_bytes(b'Explicit signature-verifier port')
        pin=lambda path:{'bytes':path.stat().st_size,'sha256':hashlib.sha256(path.read_bytes()).hexdigest()}
        recipe={'upstream':{'version':'test','archive':pin(archive),'signature':pin(signature),
                           'signerFingerprint':'A'*40},'ownedOpenSSLSource':{'version':'fixture'},'configure':[]}
        (root/'scripts/native-http-component-source.json').write_text(json.dumps(recipe))
        stage=root/'tls';(stage/'lib').mkdir(parents=True);(stage/'include').mkdir()
        for name in ('lib/libssl.a','lib/libcrypto.a','LICENSE.txt'):
            (stage/name).write_bytes(b'Explicit TLS input; never loaded')
        owned=root/'tls.json'
        owned.write_text(json.dumps({'target':'linux-x64','minimumMacOS':None,
            'upstream':recipe['ownedOpenSSLSource'],'stage':str(stage),'inputs':[],
            'files':[P.HTTP.NATIVE.original(stage/name) for name in ('lib/libssl.a','lib/libcrypto.a','LICENSE.txt')]}))
        paths={}
        for name in ('nm','readelf','foreign-nm','cc','make','gpgv','keyring'):
            paths[name]=root/name;paths[name].write_bytes(('Original '+name).encode())
        aliases={name:root/(name+'-link') for name in ('nm','readelf')}
        for name,path in aliases.items():path.symlink_to(paths[name])
        if missing_tool:paths['nm'].unlink()
        output=root/'output';commands=[]
        def selected_path(*args,**kwargs):
            path=Path(*args,**kwargs)
            return {Path('/usr/bin/nm'):aliases['nm'],Path('/usr/bin/readelf'):aliases['readelf']}.get(path,path)
        def execute(command,**kwargs):
            commands.append(command)
            self.assertEqual(kwargs['env']['MAKE'],str(paths['make']))
            scratch=Path(kwargs['env']['TMPDIR'])
            self.assertEqual(scratch,output/'tmp')
            self.assertTrue(scratch.is_dir())
            self.assertEqual(scratch.stat().st_mode & 0o777,0o700)
            text=''
            if command[0]==str(paths['gpgv']):
                text='[GNUPG:] VALIDSIG '+'A'*40+'\n'
                aliases['nm'].unlink();aliases['nm'].symlink_to(paths['foreign-nm'])
            elif command[0]==str(paths['make']):
                library=output/'build/lib/.libs/libcurl.so.4';library.parent.mkdir(parents=True)
                header=bytearray(64);header[:7]=b'\x7fELF\x02\x01\x01'
                header[16:18]=(3).to_bytes(2,'little');header[18:20]=(62).to_bytes(2,'little')
                library.write_bytes(header)
            elif command[0]==str(paths['readelf']):
                text='(NEEDED) Shared library: [libc.so.6]\n(SONAME) Library soname: [libcurl.so.4]\n'
            elif command[0]==str(paths['nm']):
                if '--defined-only' in command:
                    text='\n'.join('0000 T '+name for name in P.HTTP.CURL_EXPORTS|P.HTTP.OWNED_TLS_EXPORTS)
                elif change_tool:paths['nm'].write_bytes(b'Changed original inspection tool')
            else:self.assertIn(command[0],('/bin/sh',str(paths['cc'])))
            return subprocess.CompletedProcess(command,0,text,'')
        with patch.object(P.HTTP,'ROOT',root),patch.object(P.HTTP,'RECIPE',root/'scripts/native-http-component-source.json'),\
                patch.object(P.HTTP,'Path',side_effect=selected_path),\
                patch.object(P.HTTP.dependency_cache,'cache_root',return_value=root/'cache'),\
                patch.object(P.HTTP.dependency_cache,'toolchain_identity',
                             return_value={'target': 'linux-x64', 'compiler': 'selected compiler fixture'}),\
                patch.object(P.HTTP.sys,'platform','linux'),patch.object(P.HTTP.platform,'machine',return_value='x86_64'),\
                patch.object(P.HTTP.subprocess,'check_output',side_effect=lambda args,**kw:source+'\n' if 'rev-parse' in args else ''),\
                patch.object(P.HTTP.subprocess,'run',side_effect=execute):
            result=P.HTTP.build(source,archive,signature,paths['keyring'],stage,paths['cc'],None,
                                paths['make'],paths['gpgv'],output,30,owned,'linux-x64')
            if repeat:
                first_command_count=len(commands)
                changed_alias=aliases['nm'].readlink()
                aliases['nm'].unlink()
                aliases['nm'].symlink_to(paths['nm'])
                reused=P.HTTP.build(source,archive,signature,paths['keyring'],stage,paths['cc'],None,
                                    paths['make'],paths['gpgv'],root/'reused',30,owned,'linux-x64')
                aliases['nm'].unlink()
                aliases['nm'].symlink_to(changed_alias)
                self.assertFalse(result['dependencyCache']['hit'])
                self.assertTrue(reused['dependencyCache']['hit'])
                self.assertEqual(len(commands),first_command_count)
                first,second=result['library'],reused['library']
                self.assertEqual(second,P.HTTP.original(Path(second['path'])))
                self.assertEqual(first['sha256'],second['sha256'])
                self.assertNotEqual(first['ino'],second['ino'])
        return result,commands,paths,aliases

    def test_aliases_pin_and_invoke_the_same_original_inspection_tools(self):
        with tempfile.TemporaryDirectory() as raw:
            result,commands,paths,aliases=self.produce(Path(raw).resolve(),repeat=True)
            self.assertEqual(result['library'],P.HTTP.original(Path(result['library']['path'])))
            for name in ('nm','readelf'):
                item=next(item for item in result['inputs'] if item['path']==str(paths[name]))
                self.assertEqual(item,P.HTTP.original(paths[name]))
                self.assertTrue(any(command[0]==str(paths[name]) for command in commands))
                self.assertFalse(any(command[0]==str(aliases[name]) for command in commands))
            self.assertEqual(aliases['nm'].resolve(),paths['foreign-nm'])
            with self.assertRaisesRegex(ValueError,'Original build input unavailable'):
                P.HTTP.original(aliases['nm'])
            self.assertEqual(result['loaded'],0);self.assertEqual(result['initialized'],0)

    def test_changed_original_tool_is_refused_before_receipt_publication(self):
        with tempfile.TemporaryDirectory() as raw:
            root=Path(raw).resolve()
            with self.assertRaisesRegex(ValueError,'Original input changed during component production'):
                self.produce(root,change_tool=True)
            self.assertFalse((root/'output/build.json').exists())

    def test_missing_inspection_target_refuses_before_output_creation(self):
        with tempfile.TemporaryDirectory() as raw:
            root=Path(raw).resolve()
            with self.assertRaises((OSError,ValueError)):self.produce(root,missing_tool=True)
            self.assertFalse((root/'output').exists())

    def test_foreign_private_curl_symbols_refuse_the_component(self):
        for symbol in ('                 U _Curl_DIGEST_MD5', ' U Curl_bufq_init@VERSION'):
            with self.subTest(symbol=symbol), self.assertRaisesRegex(ValueError, 'Private Curl symbols'):
                P.HTTP.require_local_curl_symbols(symbol + '\n')
        P.HTTP.require_local_curl_symbols(' U _calloc\n U _free\n')


class ModelResolverImageInspection(unittest.TestCase):
    def test_refuses_external_cares_functions_and_allocator_slots(self):
        require_private = P.HTTP.require_private_model_resolver
        for exports, imports in [
            ('000000000011bbc0 T _ares_library_init_mem\n', ''),
            ('', '                 U _ares_cancel\n'),
            ('000000000011bbc0 D __ares_malloc@@CARES_1\n', ''),
            ('', '                 U ares_library_cleanup@CARES_1\n'),
        ]:
            with self.subTest(exports=exports, imports=imports):
                with self.assertRaisesRegex(ValueError, 'symbols must remain private'):
                    require_private(exports, imports)
        require_private('000000000001 T _curl_multi_cleanup\n',
                        '                 U _getaddrinfo\n')


class ExistingProducerComposition(unittest.TestCase):
    def compose(self,target,fail=False,key_fingerprint='A'*40,tls_jobs=1,model_resolver=False):
        with tempfile.TemporaryDirectory() as raw:
            root=Path(raw).resolve();(root/'scripts').mkdir()
            data=b'pinned Source-only input';pin={'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()}
            recipe={'upstream':{'url':'https://curl.invalid/source','archive':pin,'signature':pin,
                'releaseKey':{'url':'https://key.invalid/key',**pin},'signerFingerprint':'A'*40},
                'ownedOpenSSLSource':{'url':'https://tls.invalid/source','archive':pin}}
            (root/'scripts/native-http-component-source.json').write_text(json.dumps(recipe))
            resolver = root/'scripts/native-model-http-resolver-source.json'
            resolver.write_text(json.dumps({'url':'https://resolver.invalid/source','archive':pin}))
            files=[]
            for name in ('curl','signature','key','tls','cc','make','perl','gpg','gpgv'):
                path=root/name;path.write_bytes(data);files.append(path)
            curl,signature,key,tls,cc,make,perl,gpg,gpgv=files
            calls=[]
            def gpg_run(command,**kwargs):
                self.assertIn('--no-autostart',command)
                self.assertIn('--no-auto-key-retrieve',command)
                output=(('pub:-\nfpr:::::::::'+key_fingerprint+':\nsub:-\nfpr:::::::::'+'C'*40+':\n').encode() if '--with-colons' in command
                        else b'public key bytes' if '--dearmor' in command else b'')
                if '--dearmor' in command:
                    self.assertEqual(command[command.index('--output')+1],'-')
                else:self.assertIn('show-only',command)
                return subprocess.CompletedProcess(command,0,output,b'')
            def build_tls(*args,**kwargs):
                self.assertEqual(kwargs,{'jobs':tls_jobs})
                calls.append(('tls',args));destination=args[2];destination.mkdir()
                stage=destination/'stage';stage.mkdir()
                (destination/'build.json').write_text(json.dumps({'source':args[0],'target':args[-2]}))
                return {'stage':str(stage)}
            resolver_input = root/'output/c-ares.tar.gz'
            def build_http(*args,**kwargs):
                self.assertEqual(kwargs, {'model_resolver_archive':resolver_input} if model_resolver else {})
                if model_resolver:
                    self.assertEqual(resolver_input.read_bytes(),data)
                calls.append(('http',args))
                if fail: raise ValueError('original signed component refusal')
                args[9].mkdir();(args[9]/'build.json').write_text(json.dumps({'source':args[0]}))
            source='a'*40;output=root/'output';sdk=root/'SDK' if target=='darwin-arm64' else None
            with patch.object(P,'ROOT',root),patch.object(P.subprocess,'check_output',
                    side_effect=lambda args,**kw:source+'\n' if 'rev-parse' in args else ''),\
                    patch.object(P.subprocess,'run',side_effect=gpg_run),\
                    patch.object(P.HTTP.TLS,'build',side_effect=build_tls),\
                    patch.object(P.HTTP,'build',side_effect=build_http),\
                    patch.object(P.HTTP,'MODEL_RESOLVER_RECIPE',resolver),\
                    patch.object(P.urllib.request,'urlopen',return_value=SignedInputs.response(data)) as download:
                invoke=lambda:P.prepare(source,target,cc,sdk,make,perl,gpg,gpgv,output,60,
                    curl_archive=curl,curl_signature=signature,release_key=key,tls_archive=tls,
                    tls_jobs=tls_jobs,model_resolver=model_resolver)
                if key_fingerprint!='A'*40:
                    with self.assertRaisesRegex(ValueError,'release key fingerprint differs'):invoke()
                    self.assertFalse(calls);self.assertFalse((output/'preparation.json').exists());return
                if fail:
                    with self.assertRaisesRegex(ValueError,'original signed component refusal'): invoke()
                    self.assertFalse((output/'preparation.json').exists());return
                result=invoke()
                if model_resolver:
                    self.assertEqual(download.call_count,1)
                    self.assertEqual(download.call_args.args[0].full_url,'https://resolver.invalid/source')
                    self.assertIn(P.HTTP.NATIVE.original(resolver_input),result['inputs'])
                else:
                    download.assert_not_called()
            minimum='11.0' if sdk else None
            self.assertEqual([name for name,_ in calls],['tls','http'])
            self.assertEqual(calls[0][1][-2:],(target,minimum))
            self.assertEqual(calls[1][1][-2:],(target,minimum))
            self.assertEqual(calls[1][1][-3],output/'owned-tls/build.json')
            self.assertEqual(result['minimumMacOS'],minimum)
            self.assertEqual(result['loaded'],0);self.assertFalse(result['installed_supplier'])
            self.assertTrue((output/'preparation.json').is_file())

    def test_same_existing_producers_select_linux_and_compatible_macos_explicitly(self):
        for target in ('linux-x64','darwin-arm64'):
            with self.subTest(target=target):self.compose(target)

    def test_model_preparation_fetches_and_retains_the_pinned_resolver_for_each_target(self):
        for target in ('linux-x64','darwin-arm64'):
            with self.subTest(target=target):self.compose(target,model_resolver=True)

    def test_explicit_two_jobs_reach_the_same_tls_producer(self):
        self.compose('darwin-arm64',tls_jobs=2)

    def test_component_refusal_cannot_publish_complete_preparation(self):
        self.compose('darwin-arm64',fail=True)

    def test_foreign_primary_key_refuses_before_either_producer(self):
        self.compose('darwin-arm64',key_fingerprint='B'*40)


class OwnedTlsReceipt(unittest.TestCase):
    def produce(self,jobs=None):
        with tempfile.TemporaryDirectory() as raw:
            root=Path(raw).resolve();(root/'scripts').mkdir()
            source='a'*40;original=root/'original/openssl-test'
            (original/'crypto').mkdir(parents=True);(original/'include/openssl').mkdir(parents=True)
            before=b'OPENSSL_zalloc(sizeof(pthread_rwlock_t))\nOPENSSL_zalloc(sizeof(pthread_mutex_t))\n'
            after=before.replace(b'OPENSSL_zalloc(sizeof(pthread_rwlock_t))',b'CRYPTO_zalloc(sizeof(pthread_rwlock_t), NULL, 0)').replace(
                b'OPENSSL_zalloc(sizeof(pthread_mutex_t))',b'CRYPTO_zalloc(sizeof(pthread_mutex_t), NULL, 0)')
            (original/'crypto/threads_pthread.c').write_bytes(before)
            (original/'include/openssl/original.h').write_bytes(b'Source-only header')
            (original/'LICENSE.txt').write_bytes(b'Source-only license')
            archive=root/'source.tar.gz'
            with tarfile.open(archive,'w:gz') as stream:stream.add(original,arcname='openssl-test')
            recipe={'version':'test','archive':{'bytes':archive.stat().st_size,
                'sha256':hashlib.sha256(archive.read_bytes()).hexdigest()},'configure':[],
                'lockAllocationRefusal':{'path':'crypto/threads_pthread.c',
                    'beforeSha256':hashlib.sha256(before).hexdigest(),'afterSha256':hashlib.sha256(after).hexdigest()}}
            (root/'scripts/native-http-component-source.json').write_text(json.dumps({'ownedOpenSSLSource':recipe}))
            (root/'scripts/produce-native-remote-scoped-runtime.py').write_bytes(b'Source-only original observer')
            for name in ('cc','make','perl'):(root/name).write_bytes(b'Source-only tool')
            output=root/'output'
            commands=[]
            def execute(command,**kwargs):
                commands.append(command)
                if 'build_libs' in command:
                    build=output/'build'
                    for name in ('libssl.a','libcrypto.a'):(build/name).write_bytes(b'Fixture archive; never loaded')
                    (build/'include/openssl').mkdir(parents=True)
                    (build/'include/openssl/configuration.h').write_text('#define OPENSSL_NO_PINSHARED\n#define OPENSSL_NO_ATEXIT\n')
                return subprocess.CompletedProcess(command,0,'','')
            identity = {'target': 'linux-x64', 'compiler': 'selected compiler fixture'}
            with patch.object(P.HTTP.TLS,'ROOT',root),patch.object(P.HTTP.TLS.sys,'platform','linux'),\
                    patch.object(P.HTTP.TLS.platform,'machine',return_value='x86_64'),\
                    patch.object(P.HTTP.TLS.dependency_cache,'cache_root',return_value=root/'cache'),\
                    patch.object(P.HTTP.TLS.dependency_cache,'toolchain_identity',return_value=identity),\
                    patch.object(P.HTTP.TLS.subprocess,'check_output',
                        side_effect=lambda args,**kw:source+'\n' if 'rev-parse' in args else ''),\
                    patch.object(P.HTTP.TLS.subprocess,'run',side_effect=execute):
                result=P.HTTP.TLS.build(source,archive,output,root/'cc',None,root/'make',root/'perl',30,'linux-x64',
                    **({} if jobs is None else {'jobs':jobs}))
                before_reuse = list(commands)
                source = 'b'*40
                reused = P.HTTP.TLS.build(source,archive,root/'reused',root/'cc',None,root/'make',root/'perl',
                                          30,'linux-x64')
                self.assertEqual(commands,before_reuse)
                self.assertEqual(reused['source'],source)
                self.assertTrue(reused['dependencyCache']['hit'])
                self.assertEqual(reused['dependencyCache']['key'],result['dependencyCache']['key'])
                self.assertEqual(Path(reused['stage']),root/'reused/stage')
            self.assertFalse((output/'source').exists())
            self.assertFalse((output/'build').exists())
            self.assertEqual(result['target'],'linux-x64')
            receipt=json.loads((output/'build.json').read_text())
            self.assertEqual(receipt['target'],'linux-x64')
            self.assertEqual(receipt['buildJobs'],1 if jobs is None else jobs)
            self.assertIn([str(root/'make'),'-j'+str(1 if jobs is None else jobs),'build_libs'],commands)

    def test_copying_headers_preserves_the_selected_serializable_target(self):
        self.produce()

    def test_two_job_build_keeps_target_headers_and_records_actual_parallelism(self):
        self.produce(jobs=2)

    def test_invalid_parallelism_refuses_before_io_or_commands(self):
        for jobs in (True,False,0,3,-1,1.5,'2',None):
            with self.subTest(jobs=jobs),patch.object(P.HTTP.TLS.subprocess,'check_output',side_effect=AssertionError('Source read')):
                with self.assertRaisesRegex(ValueError,'TLS build jobs'):
                    P.HTTP.TLS.build('a'*40,None,None,None,None,None,None,30,jobs=jobs)
                with self.assertRaisesRegex(ValueError,'TLS build jobs'):
                    P.prepare('a'*40,'linux-x64',None,None,None,None,None,None,None,30,tls_jobs=jobs)


class BoundedPinnedDownloads(unittest.TestCase):
    """Transport-only fixtures; no network, compiler or component execution."""

    @staticmethod
    def response(raw=b'pinned', *, url='https://source.invalid/original'):
        import io
        value=io.BytesIO(raw)
        value.geturl=lambda:url
        return value

    @staticmethod
    def expected(raw=b'pinned'):
        return {'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}

    def test_dns_failure_retries_same_pinned_original(self):
        import socket
        error=urllib.error.URLError(socket.gaierror(8,'fixture DNS failure'))
        now=[0.0]; sleeps=[]
        def sleep(seconds):sleeps.append(seconds);now[0]+=seconds
        with tempfile.TemporaryDirectory() as raw:
            destination=Path(raw)/'original'
            with patch.object(P.urllib.request,'urlopen',side_effect=[error,self.response()]) as opened, \
                    patch.object(P.time,'monotonic',side_effect=lambda:now[0]),patch.object(P.time,'sleep',side_effect=sleep):
                self.assertEqual(P.acquire('https://source.invalid/original',self.expected(),destination,None,30),destination)
            self.assertEqual(destination.read_bytes(),b'pinned')
            self.assertEqual([call.args[0].full_url for call in opened.call_args_list],
                             ['https://source.invalid/original']*2)
            self.assertEqual([call.kwargs['timeout'] for call in opened.call_args_list],[30,10])
            self.assertEqual(sleeps,[20])

    def test_transient_http_and_interrupted_read_restart_same_bounded_get(self):
        error=urllib.error.HTTPError('https://source.invalid/original',503,'unavailable',{},None)
        interrupted=self.response();interrupted.read=unittest.mock.Mock(side_effect=TimeoutError('fixture interrupted body'))
        with tempfile.TemporaryDirectory() as raw:
            destination=Path(raw)/'original'
            with patch.object(P.urllib.request,'urlopen',side_effect=[error,interrupted,self.response()]) as opened, \
                    patch.object(P.time,'monotonic',return_value=0),patch.object(P.time,'sleep') as sleep, \
                    patch.object(error,'close',wraps=error.close) as close:
                P.acquire('https://source.invalid/original',self.expected(),destination,None,120)
                close.assert_called_once()
            self.assertEqual(destination.read_bytes(),b'pinned')
            self.assertEqual([call.args[0].full_url for call in opened.call_args_list],['https://source.invalid/original']*3)
            self.assertEqual([call.kwargs['timeout'] for call in opened.call_args_list],[60]*3)
            self.assertEqual(sleep.call_args_list,[unittest.mock.call(20),unittest.mock.call(20)])
            self.assertTrue(interrupted.closed)

    def test_repeated_network_failure_returns_last_original_after_eight_attempts(self):
        import socket
        errors=[urllib.error.URLError(socket.gaierror(8,'fixture DNS failure')) for _ in range(8)]
        with tempfile.TemporaryDirectory() as raw:
            destination=Path(raw)/'original'
            with patch.object(P.urllib.request,'urlopen',side_effect=errors) as opened, \
                    patch.object(P.time,'monotonic',return_value=0),patch.object(P.time,'sleep') as sleep:
                with self.assertRaises(urllib.error.URLError) as observed:
                    P.acquire('https://source.invalid/original',self.expected(),destination,None,240)
            self.assertIs(observed.exception,errors[-1])
            self.assertEqual(opened.call_count,8)
            self.assertEqual(sleep.call_args_list,[unittest.mock.call(20)]*7)
            self.assertFalse(destination.exists())

    def test_expired_original_budget_does_not_retry_or_sleep(self):
        import socket
        error=urllib.error.URLError(socket.gaierror(8,'fixture DNS failure'));now=[0]
        def fail(*args,**kwargs):now[0]=30;raise error
        with tempfile.TemporaryDirectory() as raw:
            destination=Path(raw)/'original'
            with patch.object(P.urllib.request,'urlopen',side_effect=fail) as opened, \
                    patch.object(P.time,'monotonic',side_effect=lambda:now[0]),patch.object(P.time,'sleep') as sleep:
                with self.assertRaises(urllib.error.URLError) as observed:
                    P.acquire('https://source.invalid/original',self.expected(),destination,None,30)
            self.assertIs(observed.exception,error);self.assertEqual(opened.call_count,1)
            sleep.assert_not_called();self.assertFalse(destination.exists())

    def test_retry_scheduling_delay_preserves_original_failure(self):
        import socket
        error=urllib.error.URLError(socket.gaierror(8,'fixture DNS failure'));now=[0]
        def delayed_sleep(seconds):now[0]=30
        with tempfile.TemporaryDirectory() as raw:
            destination=Path(raw)/'original'
            with patch.object(P.urllib.request,'urlopen',side_effect=error) as opened, \
                    patch.object(P.time,'monotonic',side_effect=lambda:now[0]),patch.object(P.time,'sleep',side_effect=delayed_sleep):
                with self.assertRaises(urllib.error.URLError) as observed:
                    P.acquire('https://source.invalid/original',self.expected(),destination,None,30)
            self.assertIs(observed.exception,error);self.assertEqual(opened.call_count,1)
            self.assertFalse(destination.exists())

    def test_permanent_or_unverified_inputs_never_retry_or_publish(self):
        import ssl
        failures=[urllib.error.HTTPError('https://source.invalid/original',404,'missing',{},None),
                  urllib.error.URLError(ssl.SSLCertVerificationError('fixture untrusted certificate'))]
        for error in failures:
            with self.subTest(error=type(error).__name__),tempfile.TemporaryDirectory() as raw:
                destination=Path(raw)/'original'
                with patch.object(P.urllib.request,'urlopen',side_effect=error) as opened,patch.object(P.time,'sleep') as sleep:
                    with self.assertRaises(type(error)) as observed:
                        P.acquire('https://source.invalid/original',self.expected(),destination,None,30)
                self.assertIs(observed.exception,error);self.assertEqual(opened.call_count,1)
                sleep.assert_not_called();self.assertFalse(destination.exists())
        for response in [self.response(b'other!'),self.response(b'too long'),self.response(url='http://source.invalid/original')]:
            with self.subTest(response=response),tempfile.TemporaryDirectory() as raw:
                destination=Path(raw)/'original'
                with patch.object(P.urllib.request,'urlopen',return_value=response) as opened,patch.object(P.time,'sleep') as sleep:
                    with self.assertRaises(ValueError):
                        P.acquire('https://source.invalid/original',self.expected(),destination,None,30)
                self.assertEqual(opened.call_count,1);sleep.assert_not_called();self.assertFalse(destination.exists())

    def test_bundle_sqlite_uses_verified_acquisition_before_original_compiler(self):
        import socket
        # Execute the original preparation body with explicit compiler ports;
        # importing the real producer would also require the Python SDK stack.
        import ast
        import types
        source=P.ROOT/'scripts/prepare-native-runtime-bundle-components.py'
        body=next(node for node in ast.parse(source.read_text()).body
                  if isinstance(node,ast.FunctionDef) and node.name=='prepare')
        selected=types.SimpleNamespace(SOURCE=None,build_process_import=None)
        fields={'ROOT':P.ROOT,'Path':Path,'subprocess':subprocess,'time':P.time,
                'json':json,'hashlib':hashlib,'urllib':P.urllib,'SQLITE':selected,'INPUTS':P}
        exec(compile(ast.Module(body=[body],type_ignores=[]),str(source),'exec'),fields)
        bundle=types.SimpleNamespace(**fields)
        class CompilerReached(Exception):pass
        error=urllib.error.URLError(socket.gaierror(8,'fixture DNS failure'))
        with tempfile.TemporaryDirectory() as raw:
            root=Path(raw);recipe=root/'source.json'
            recipe.write_text(json.dumps({'upstream':{'url':'https://source.invalid/original',**self.expected()}}))
            destination=root/'components'
            with patch.object(bundle.SQLITE,'SOURCE',root), \
                    patch.object(bundle.subprocess,'check_output',side_effect=['a'*40,'']), \
                    patch.object(P.urllib.request,'urlopen',side_effect=[error,self.response()]) as opened, \
                    patch.object(P.time,'sleep'),patch.object(P.time,'monotonic',return_value=0), \
                    patch.object(bundle.SQLITE,'build_process_import',side_effect=CompilerReached) as compiler:
                with self.assertRaises(CompilerReached):
                    bundle.prepare('a'*40,'darwin-arm64',root/'clang',root/'sdk',None,destination,30)
            archive=destination/'sqlite-original.zip'
            self.assertEqual(archive.read_bytes(),b'pinned');self.assertEqual(opened.call_count,2)
            compiler.assert_called_once_with('a'*40,archive,root/'clang',root/'sdk',destination/'sqlite',30,
                                             command_heap=True)

    def test_bundle_crypto_uses_pinned_acquisition_same_deadline_and_explicit_original(self):
        import ast
        import types
        # Execute only the actual orchestration body. The real input verifier
        # runs; explicit compiler ports stop at Crypto entry without any build.
        source=P.ROOT/'scripts/prepare-native-runtime-bundle-components.py'
        body=next(node for node in ast.parse(source.read_text()).body
                  if isinstance(node,ast.FunctionDef) and node.name=='prepare')
        for mode in ('download','bad-pin','expired','explicit'):
            with self.subTest(mode=mode),tempfile.TemporaryDirectory() as raw:
                root=Path(raw);sqlite_root=root/'sqlite-source';crypto_root=root/'crypto-source'
                sqlite_root.mkdir();crypto_root.mkdir()
                sqlite_bytes=b'original SQLite Source';crypto_bytes=b'original OpenSSL Source'
                for directory,url,data in ((sqlite_root,'https://sqlite.invalid/source',sqlite_bytes),
                                           (crypto_root,'https://crypto.invalid/source',crypto_bytes)):
                    (directory/'source.json').write_text(json.dumps({'upstream':{
                        'url':url,'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()}}))
                sqlite=types.SimpleNamespace(SOURCE=sqlite_root,build_process_import=None)
                crypto=types.SimpleNamespace(SOURCE=crypto_root,produce_darwin_source=None)
                fields={'ROOT':P.ROOT,'Path':Path,'subprocess':subprocess,'time':P.time,
                        'json':json,'SQLITE':sqlite,'CRYPTO':crypto,'INPUTS':P}
                exec(compile(ast.Module(body=[body],type_ignores=[]),str(source),'exec'),fields)
                bundle=types.SimpleNamespace(**fields)
                now=[0];events=[];destination=root/'components'
                explicit=root/'explicit-openssl.tar.gz'
                explicit.write_bytes(crypto_bytes)
                if mode=='explicit':(crypto_root/'source.json').unlink()
                refusal=ValueError('original Crypto archive refusal')
                class CryptoReached(Exception):pass
                def download(request,*,timeout):
                    events.append(('download',request.full_url,timeout))
                    if request.full_url=='https://sqlite.invalid/source':
                        now[0]+=3
                        return self.response(sqlite_bytes,url=request.full_url)
                    self.assertEqual(request.full_url,'https://crypto.invalid/source')
                    self.assertNotEqual(mode,'explicit','Explicit archive must not fall back to a download')
                    self.assertEqual(timeout,50)
                    now[0]=60 if mode=='expired' else 17
                    return self.response(b'changed OpenSSL Source' if mode=='bad-pin' else crypto_bytes,
                                         url=request.full_url)
                def sqlite_compiler(*args, command_heap):
                    self.assertTrue(command_heap)
                    events.append(('sqlite',args[-1]))
                    self.assertEqual(args,('a'*40,destination/'sqlite-original.zip',root/'clang',
                                           root/'sdk',destination/'sqlite',57))
                    self.assertEqual(args[1].read_bytes(),sqlite_bytes)
                    now[0]+=7
                    return {}
                def crypto_compiler(*args,**kwargs):
                    events.append(('crypto',args[-1]))
                    selected=explicit if mode=='explicit' else destination/'openssl-original.tar.gz'
                    self.assertEqual(args,(destination/'crypto-source',root/'clang',root/'sdk',
                                           50 if mode=='explicit' else 43))
                    self.assertEqual(kwargs,{'source_archive':selected,'component_output':destination/'crypto',
                                             'command_heap':True})
                    self.assertEqual(selected.read_bytes(),crypto_bytes)
                    if mode=='explicit':raise refusal
                    raise CryptoReached
                with patch.object(bundle.subprocess,'check_output',
                                  side_effect=['a'*40,'']),\
                        patch.object(P.time,'monotonic',side_effect=lambda:now[0]),\
                        patch.object(P.time,'sleep',side_effect=AssertionError('no transport retry expected')),\
                        patch.object(P.urllib.request,'urlopen',side_effect=download) as opened,\
                        patch.object(sqlite,'build_process_import',side_effect=sqlite_compiler) as sqlite_entry,\
                        patch.object(crypto,'produce_darwin_source',side_effect=crypto_compiler) as crypto_entry:
                    invoke=lambda:bundle.prepare('a'*40,'darwin-arm64',root/'clang',root/'sdk',None,
                        destination,60,openssl_source_archive=explicit if mode=='explicit' else None)
                    if mode=='bad-pin':
                        with self.assertRaisesRegex(ValueError,'Pinned original HTTP preparation download differs'):invoke()
                    elif mode=='expired':
                        with self.assertRaisesRegex(ValueError,'Bundle component preparation budget exhausted'):invoke()
                    elif mode=='explicit':
                        with self.assertRaises(ValueError) as observed:invoke()
                        self.assertIs(observed.exception,refusal)
                    else:
                        with self.assertRaises(CryptoReached):invoke()
                    sqlite_entry.assert_called_once()
                    if mode in ('bad-pin','expired'):crypto_entry.assert_not_called()
                    else:crypto_entry.assert_called_once()
                    self.assertEqual(opened.call_count,1 if mode=='explicit' else 2)
                self.assertEqual([event[0] for event in events],
                    ['download','sqlite']+([] if mode=='explicit' else ['download'])+
                    ([] if mode in ('bad-pin','expired') else ['crypto']))
                self.assertEqual((destination/'openssl-original.tar.gz').exists(),mode in ('download','expired'))
                self.assertFalse((destination/'bundle-components.json').exists())


if __name__=='__main__':unittest.main()
