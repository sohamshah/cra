#!/usr/bin/env python3
"""Release asset download failures (scripts/download-release.py, which scripts/fetch-engine.sh runs) and fallback integrity, without network or Chromium."""
import hashlib
import importlib.util
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/download-release.py"
spec = importlib.util.spec_from_file_location("pin_engine", SCRIPT.parent / "pin-engine.py")
pin = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pin)
URL = "https://github.com/crabrowser/cra/releases/download/engine-test/cra_framework_arm64.tar.xz"
# Before the repo moved to the crabrowser org (ENGINE_URL, an older checkout's fetch-engine.sh).
OLD_URL = "https://github.com/VictorKildahl/cra/releases/download/engine-test/cra_framework_arm64.tar.xz"
PAYLOAD = b"Engine archive fixture"

class DownloadTests(unittest.TestCase):
    def run_download(self, mode, url=URL, expected=()):
        folder = Path(self.temp.name)
        env = dict(os.environ, PATH=str(folder) + os.pathsep + os.environ['PATH'],
                   DOWNLOAD_MODE=mode, DOWNLOAD_LOG=str(folder / 'calls'))
        result = subprocess.run(['python3', str(SCRIPT), url, str(folder / 'archive'), *expected],
                                env=env, capture_output=True, text=True)
        calls = (folder / 'calls').read_text().splitlines()
        return result, calls, (folder / 'archive').read_bytes()

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        folder = Path(self.temp.name)
        (folder / 'archive').write_bytes(b'existing archive')
        curl = folder / 'curl'
        curl.write_text('''#!/usr/bin/env python3
import hashlib,json,os,sys
from pathlib import Path
args=sys.argv[1:]; url=args[-1]; mode=os.environ['DOWNLOAD_MODE']
with open(os.environ['DOWNLOAD_LOG'],'a') as log: log.write(url+'\\n')
if 'api.github.com' not in url:
    if mode != 'direct': sys.exit(22)
    data=b'Engine archive fixture'
elif '/releases/tags/' in url:
    if mode == 'metadata-error': sys.exit(22)
    asset={'id':123,'name':'cra_framework_arm64.tar.xz',
           'digest':'sha256:'+hashlib.sha256(b'Engine archive fixture').hexdigest()}
    if mode == 'missing-digest': asset.pop('digest')
    data=json.dumps({'assets':[] if mode == 'missing-asset' else [asset]}).encode()
else:
    data=b'corrupt archive' if mode == 'corrupt' else b'Engine archive fixture'
Path(args[args.index('--output')+1]).write_bytes(data)
''')
        curl.chmod(0o755)

    def test_direct_download_does_not_call_api(self):
        result,calls,data=self.run_download('direct')
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(calls,[URL]); self.assertEqual(data,PAYLOAD)

    def test_release_failure_uses_verified_api_asset(self):
        result,calls,data=self.run_download('fallback')
        self.assertEqual(result.returncode,0,'A failed release download must recover through the official API: '+result.stderr)
        self.assertEqual(data,PAYLOAD)
        self.assertEqual(calls[-1],'https://api.github.com/repos/crabrowser/cra/releases/assets/123')

    def test_an_old_owner_url_still_recovers_through_the_api(self):
        result,calls,data=self.run_download('fallback', OLD_URL)
        self.assertEqual(result.returncode,0,'A link from before the move must still recover: '+result.stderr)
        self.assertEqual(data,PAYLOAD)
        self.assertEqual(calls[-1],'https://api.github.com/repos/crabrowser/cra/releases/assets/123')

    def test_corrupt_fallback_preserves_existing_archive(self):
        result,_,data=self.run_download('corrupt')
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(data,b'existing archive')

    def test_metadata_failures_preserve_existing_archive(self):
        for mode in ['metadata-error','missing-asset','missing-digest']:
            with self.subTest(mode=mode):
                result,_,data=self.run_download(mode)
                self.assertNotEqual(result.returncode,0)
                self.assertEqual(data,b'existing archive')

    def test_custom_url_never_falls_back_to_cra_release(self):
        url='https://example.com/custom-engine.tar.xz'
        result,calls,data=self.run_download('fallback',url)
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(calls,[url]); self.assertEqual(data,b'existing archive')

    def test_a_file_replaced_on_github_is_refused(self):
        named = hashlib.sha256(PAYLOAD).hexdigest()
        result, _, data = self.run_download('direct', expected=[named])
        self.assertEqual(result.returncode, 0, result.stderr); self.assertEqual(data, PAYLOAD)
        # Its digest at GitHub is the new file's own, so only the one this checkout names tells.
        for mode in ['direct', 'fallback']:
            with self.subTest(mode=mode):
                (Path(self.temp.name) / 'archive').write_bytes(b'existing archive')
                result, _, data = self.run_download(mode, expected=['0' * 64])
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(data, b'existing archive')


class PinnedEngineTests(unittest.TestCase):
    TEXT = 'PINNED_RELEASE="engine-1"\nSHA256_arm64="a"\nSHA256_x64="b"\n'

    def test_a_new_release_empties_the_other_cpus_fingerprint(self):
        first = pin.pinned(self.TEXT, 'engine-2', 'arm64', 'c')
        self.assertEqual(first, 'PINNED_RELEASE="engine-2"\nSHA256_arm64="c"\nSHA256_x64=""\n')
        self.assertEqual(pin.pinned(first, 'engine-2', 'x64', 'd'), 'PINNED_RELEASE="engine-2"\nSHA256_arm64="c"\nSHA256_x64="d"\n')

    def test_the_pinned_release_is_the_one_the_build_downloads(self):
        text = (SCRIPT.parent / 'fetch-engine.sh').read_text()
        value = lambda name: re.search(rf'^{name}="(.*)"$', text, re.M).group(1)
        version = re.search(r'^ENGINE_VERSION="\$\{ENGINE_VERSION:-([\d.]+)\}"', text, re.M).group(1)
        suffix = re.search(r'^ENGINE_RELEASE="\$\{ENGINE_RELEASE:-engine-\$\{ENGINE_VERSION\}(-\d+)?\}"', text, re.M).group(1) or ''
        self.assertEqual(value('PINNED_RELEASE'), f'engine-{version}{suffix}')
        for cpu in ['arm64', 'x64']:
            self.assertRegex(value('SHA256_' + cpu), r'^[0-9a-f]{64}$')

    def test_an_engine_without_a_fingerprint_is_not_downloaded(self):
        with tempfile.TemporaryDirectory() as folder:
            scripts = Path(folder) / 'scripts'; scripts.mkdir()
            text = (SCRIPT.parent / 'fetch-engine.sh').read_text()
            # Another release's fingerprints: this one has none.
            (scripts / 'fetch-engine.sh').write_text(pin.pinned(text, 'engine-other', 'arm64', 'c'))
            env = {k: v for k, v in os.environ.items() if not k.startswith('ENGINE_')}
            result = subprocess.run(['bash', str(scripts / 'fetch-engine.sh')], env=dict(env, ENGINE_CPU='x64'), capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0); self.assertIn('no SHA-256', result.stderr)

if __name__ == '__main__': unittest.main()
