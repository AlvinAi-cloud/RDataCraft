"""Exercise release privacy and package inventories with synthetic files."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import hashlib
import io
import subprocess
import tarfile
import zipfile

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from preflight import audit
from runtime_inventory import manifest
from sign_windows import signing_command, powershell_environment
import fetch_windows_components
from sign_macos import binary_paths
from unittest.mock import patch
import package_installers
from document_associations import windows_associations
from fetch_sources import download
from package_portable import verify_windows_runtime
import struct

checks = 0
def check(value, label):
    global checks
    if not value:
        raise AssertionError(label)
    checks += 1
    print("PASS:", label)

from release_native.download_native import archive_urls,fetch as fetch_native_archive
record={'url':'https://gnupg.org/ftp/gcrypt/libgcrypt/fixture.tar.bz2','archive':'fixture.tar.bz2','sha256':hashlib.sha256(b'pinned source').hexdigest()}
check(len(archive_urls(record))==3 and all(u.startswith('https://') for u in archive_urls(record)),
      'GnuPG source archives have two HTTPS mirror fallbacks without changing their checksum pin')
with tempfile.TemporaryDirectory() as folder:
    attempts=[]
    def fixture_curl(command,**kwargs):
        attempts.append(command[-1])
        if len(attempts)==1:return subprocess.CompletedProcess(command,22)
        Path(command[command.index('-o')+1]).write_bytes(b'pinned source')
        return subprocess.CompletedProcess(command,0)
    with patch('release_native.download_native.subprocess.run',fixture_curl):
        fetch_native_archive(record,Path(folder))
    check(len(attempts)==2 and (Path(folder)/record['archive']).read_bytes()==b'pinned source',
          'an unavailable canonical source falls back to a checksum-verified mirror')
with tempfile.TemporaryDirectory() as folder:
    def changed_curl(command,**kwargs):
        Path(command[command.index('-o')+1]).write_bytes(b'changed archive')
        return subprocess.CompletedProcess(command,0)
    blocked=False
    with patch('release_native.download_native.subprocess.run',changed_curl):
        try:fetch_native_archive(record,Path(folder))
        except ValueError:blocked=True
    check(blocked and not (Path(folder)/record['archive']).exists(),
          'a changed source archive still blocks the release instead of being accepted')

association_install = '\n'.join(windows_associations('0.42'))
association_remove = '\n'.join(windows_associations('0.42',uninstall=True))
check(all(ext in association_install and ext in association_remove for ext in ('.rdcraft','.rdatacraft')),
      'future Windows setup registers both study extensions and removes its own registrations')
check('RDataCraftDocument.ico' in association_install and '"%1' in association_install.replace('$\\"','"'),
      'Windows study association uses the document icon and quotes the opened filename')
check('UserChoice' not in association_install and '${If} $0 ==' in association_remove,
      'Windows registration preserves protected user choices and checks ownership before uninstall cleanup')
check(windows_associations('0.42') == windows_associations('0.99'),
      'Windows document identity stays stable across future versions')
upgrade = '\n'.join(package_installers.windows_upgrade(r'Software\Microsoft\Windows\CurrentVersion\Uninstall\RDataCraft'))
check('ExecWait' in upgrade and '_?=$2' in upgrade and 'upgrade_failed' in upgrade and 'RMDir /r' not in upgrade,
      'in-place upgrade uses the old app uninstaller and aborts safely without recursively deleting user files')
check((ROOT/'desktop/RDataCraftDocument.icns').read_bytes()[:4]==b'icns' and
      (ROOT/'desktop/windows/RDataCraftDocument.ico').read_bytes()[:4]==b'\x00\x00\x01\x00',
      'Mac and Windows document icon assets have valid native container headers')
check('RDataCraftDocument.ico' in (ROOT/'desktop/windows/RDataCraft.csproj').read_text() and
      'CFBundleTypeIconFile' in (ROOT/'scripts/build_desktop.py').read_text(),
      'both native build recipes carry their document icon')

with tempfile.TemporaryDirectory() as temporary:
    root = Path(temporary)
    for name in ["app.R", "README.md", "LICENSE", ".gitignore", "R/help.R",
                 "R/fit_constraints.R", "tests/fit_constraints.R", "tests/global_fits.R", "R/updates.R", "scripts/check_updates.R", "desktop/linux/rdatacraft.py", "scripts/package_linux.py", "scripts/test_linux_installer.py", "R/power.R", "R/power_pilot.R", "www/dropdowns.js", "www/grid.js", "www/rdatacraft.js", "tests/power_pilot.R",
                 "scripts/test.py", ".github/workflows/platform-builds.yml"]:
        file = root / name
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text("Original synthetic fixture\n")
    check(audit(root)["status"] == "passed", "minimal synthetic public source passes privacy checks")
    (root / "www/grid.js").unlink()
    check("Required source missing: www/grid.js" in audit(root)["findings"], "upload rejects a missing worksheet editor")
    (root / "www/grid.js").write_text("fixture")
    (root / "R/power_pilot.R").unlink()
    check(any("Required source missing: R/power_pilot.R" in x for x in audit(root)["findings"]), "upload rejects a missing pilot-analysis implementation")
    (root / "R/power_pilot.R").write_text("Original synthetic fixture\n")
    private = root / "study.rdatacraft"
    private.write_text('{"format":"rdatacraft"}')
    check(any("Unreviewed study" in x for x in audit(root)["findings"]), "private studies outside curated examples are rejected")
    private.unlink()
    credential = root / "configuration.txt"
    credential.write_text("gh" + "p_" + "a" * 36)
    check(any("token" in x for x in audit(root)["findings"]), "credentials are detected without printing their values")
    credential.unlink()
    target = root / "README.md"
    target.write_text("[broken](does-not-exist.md)")
    check(any("Broken local link" in x for x in audit(root)["findings"]), "broken repository documentation links are detected")
    target.write_text("Fixture")
    # Package inventory covers recommended packages and respects app precedence.
    home, library = root / "engine", root / "packages"
    for folder, name, version, priority in [
        (home/"library", "base", "4.6.1", "base"),
        (home/"library", "stats", "4.6.1", "base"),
        (home/"library", "translations", "4.6.1", ""),
        (home/"library", "survival", "3.8-6", "recommended"),
        (home/"library", "MASS", "7.3-65", "recommended"),
        (library, "survival", "3.8-12", "")]:
        file = folder/name/"DESCRIPTION"
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(f"Package: {name}\nVersion: {version}\nPriority: {priority}\nLicense: " +
                        ("Part of R 4.6.1" if name == "translations" else "GPL-3") + "\n")
    data = manifest(home, library, "fixture-platform")
    versions = {p["package"]: p["version"] for p in data["packages"]}
    check(set(versions) == {"MASS", "survival"}, "runtime inventory includes recommended packages and excludes R core components")
    check(versions["survival"] == "3.8-12", "runtime inventory records the package actually selected by the app library")

    # The official R installer leaves a 32-bit maintenance utility beside its
    # x64 runtime. Exclude that utility, while rejecting actual x86 engine code.
    winhome, winlib = root/'win-R', root/'win-library'
    engine=winhome/'bin/x64/Rscript.exe'; engine.parent.mkdir(parents=True)
    def pe(machine):
        data=bytearray(128);data[:2]=b'MZ';struct.pack_into('<I',data,0x3c,64)
        data[64:68]=b'PE\0\0';struct.pack_into('<H',data,68,machine);return data
    engine.write_bytes(pe(0x8664))
    (winhome/'unins000.exe').write_bytes(pe(0x14c))
    desc=winlib/'Fixture/DESCRIPTION';desc.parent.mkdir(parents=True)
    desc.write_text('Package: Fixture\nBuilt: R 4.6.1; x86_64-w64-mingw32; 2026-10-01; windows\n')
    check(verify_windows_runtime(winhome,winlib)['x64_pe_files']==1,
          'R installer maintenance utilities do not invalidate the x64 engine audit')
    engine.write_bytes(pe(0x14c))
    try:verify_windows_runtime(winhome,winlib)
    except ValueError:check(True,'Windows packaging still rejects a 32-bit R engine')
    else:raise AssertionError('A 32-bit R engine passed the x64 audit')

    with patch.dict('os.environ',{'PSMODULEPATH':'fixture-incompatible-modules'}):
        check(not any(k.upper()=='PSMODULEPATH' for k in powershell_environment()),
              'Windows signature checks do not inherit modules from a different PowerShell version')
    component=root/'vendor-installer.exe';component.write_bytes(b'original synthetic component')
    pin={'webview2':{'sha256':hashlib.sha256(component.read_bytes()).hexdigest()}}
    with patch.object(fetch_windows_components,'PIN',pin), patch.object(fetch_windows_components.os,'name','nt'), patch('sign_windows.shutil.which',return_value='pwsh.exe'), patch.object(fetch_windows_components.subprocess,'run',side_effect=subprocess.CalledProcessError(1,['fixture'])):
        try:fetch_windows_components.verify(component)
        except subprocess.CalledProcessError:check(True,'a failed Microsoft signature check rejects the runtime')
        else:raise AssertionError('A failed signature was accepted')
    component.write_bytes(b'tampered component')
    with patch.object(fetch_windows_components,'PIN',pin):
        try:fetch_windows_components.verify(component)
        except ValueError:check(True,'Windows component checksum rejects a changed installer before execution')
        else:raise AssertionError('A changed component was accepted')

    # Bad signing configuration must fail before any installer mutation.
    for certificate, timestamp in [("not-a-thumbprint", "https://timestamp.example.com"),
                                   ("a"*40, "http://timestamp.example.com"),
                                   ("a"*40, "https://user:secret@timestamp.example.com")]:
        try:
            signing_command("signtool.exe", certificate, timestamp, Path("setup.exe"))
        except ValueError:
            check(True, "invalid signing identity or timestamp origin is rejected")
        else:
            raise AssertionError("Invalid signing configuration was accepted")
    command = signing_command("signtool.exe", "a"*40, "https://timestamp.example.com", Path("setup.exe"))
    check(command[command.index('/fd')+1] == 'SHA256' and command[command.index('/td')+1] == 'SHA256',
          "Windows signing requests SHA-256 for both file and timestamp")
    app = root / "fixture.app"
    (app / "Contents/MacOS").mkdir(parents=True)
    (app / "Contents/MacOS/fixture").write_bytes(bytes.fromhex('cffaedfe') + b'synthetic')
    (app / "Contents/Example.class").write_bytes(bytes.fromhex('cafebabe') + b'synthetic')
    check(binary_paths(app) == [Path('Contents/MacOS/fixture')], "Mac signing inventory excludes Java class files")
    with patch.object(package_installers.subprocess, 'run'), patch.object(package_installers.subprocess, 'check_output',
             return_value='Signature=adhoc\nCodeDirectory flags=0x0(none)'):
        try:
            package_installers.mac(app, 'x86_64', distribution=True)
        except SystemExit as error:
            check('Developer ID' in str(error), "distribution packaging refuses an ad-hoc Mac signature")
        else:
            raise AssertionError('Ad-hoc signature passed the distribution gate')

    # Recover from a mirror outage without weakening corresponding-source pins.
    archive = io.BytesIO()
    description = b'Package: FixturePackage\nVersion: 1.0\n'
    with tarfile.open(fileobj=archive, mode='w:gz') as tar:
        entry = tarfile.TarInfo('FixturePackage/DESCRIPTION')
        entry.size = len(description)
        tar.addfile(entry, io.BytesIO(description))
    data = archive.getvalue()
    sources = root/'source-downloads'
    sources.mkdir()
    pin = {'FixturePackage_1.0.tar.gz': {'sha256': hashlib.sha256(data).hexdigest()}}
    def mirror(command, **kwargs):
        if 'https://cran.r-project.org/' in ' '.join(command):
            return subprocess.CompletedProcess(command, 22, b'', b'fixture mirror unavailable')
        Path(command[command.index('--output')+1]).write_bytes(data)
        return subprocess.CompletedProcess(command, 0, b'', b'')
    with patch('fetch_sources.subprocess.run', side_effect=mirror):
        downloaded = download('FixturePackage', '1.0', sources, pin)
    check(downloaded['source'].startswith('https://cloud.r-project.org/') and downloaded['sha256'] == pin[downloaded['archive']]['sha256'],
          'source collection recovers through the CRAN mirror while retaining the pinned checksum')
    try:
        download('FixturePackage', '1.0', sources, {'FixturePackage_1.0.tar.gz': {'sha256': '0'*64}})
    except RuntimeError:
        check(True, 'source collection still rejects archives that differ from the pinned checksum')
    else:
        raise AssertionError('Source pin validation was bypassed')

release = json.loads((ROOT/'config/release.json').read_text(encoding='utf-8'))
version = release['version']
check(all(f'v{version}' in (ROOT/name).read_text(encoding='utf-8') for name in ['R/ui.R','desktop/RDataCraft.swift','app.R']) and
      f'app_version = "{version}"' in (ROOT/'R/project.R').read_text(encoding='utf-8'),
      "UI, native About and new study metadata agree with the release version")

import release_assets
import publish_release
import os
import release_plan

# Exercise the actual CLI boundary, including UTF-8 draft updates and an interrupted upload.
def request_body(command):
    path = Path(command[command.index('--input') + 1])
    assert command[command.index('--method') + 1] == 'PATCH'
    return path.read_bytes()
with patch.object(publish_release.subprocess, 'check_output', side_effect=request_body):
    body = dict(body="New in v" + version + " \u2192 curves\n" * 1200, draft=True)
    check(publish_release.api('repos/example/releases/7', body) == body,
          'release API sends the entire Unicode draft body from a seekable file')

with tempfile.TemporaryDirectory() as temporary:
    file = Path(temporary) / 'installer.dmg'
    file.write_bytes(b'example')
    good = dict(name=file.name, state='uploaded', size=7, digest='sha256:'+release_assets.digest(file))
    draft = dict(tag_name='v'+version, target_commitish='a'*40, draft=True, assets=[])
    send = lambda: publish_release.upload_files('example/RDataCraft', 'v'+version, 'a'*40, 'draft', [file])
    transient = subprocess.CompletedProcess([], 1, '', 'HTTP 502')
    with patch.object(publish_release, 'api', side_effect=[draft, dict(draft, assets=[good])]), \
         patch.object(publish_release.time, 'sleep'), patch.object(publish_release.subprocess, 'run', return_value=transient) as upload:
        send()
        check(upload.call_count == 1, 'a completed upload survives a dropped acknowledgement without replacement')
    partial = dict(draft, assets=[dict(good, state='starter', size=0, digest=None)])
    with patch.object(publish_release, 'api', side_effect=[draft, partial]), \
         patch.object(publish_release.time, 'sleep'), patch.object(publish_release.subprocess, 'run', side_effect=[transient, subprocess.CompletedProcess([], 0)]) as upload:
        send()
        check(upload.call_count == 2 and '--clobber' not in upload.call_args_list[0].args[0] and '--clobber' in upload.call_args.args[0],
              'only a partial draft upload is replaced after a transient failure')
    with patch.object(publish_release, 'api', return_value=dict(draft, draft=False)), patch.object(publish_release.subprocess, 'run') as upload:
        try: send()
        except ValueError: check(not upload.called, 'published assets cannot be modified during upload')
        else: raise AssertionError('Uploaded to a published release')

# Exercise a real Git history: Ubuntu-only source changes may preserve tested
# platforms, but shared code or their actual build steps must force a new build.
with tempfile.TemporaryDirectory() as temporary:
    root=Path(temporary)
    def git(*args):return subprocess.check_output(['git',*args],cwd=root,text=True).strip()
    git('init','-q','-b','main');git('config','user.name','Release fixture');git('config','user.email','test@example.invalid')
    (root/'R').mkdir();(root/'R/plot.R').write_text('original scientific code')
    (root/'scripts').mkdir();(root/'scripts/package_linux.py').write_text('original Ubuntu packaging')
    (root/'.github/workflows').mkdir(parents=True)
    workflow=(ROOT/'.github/workflows/platform-builds.yml').read_text()
    (root/'.github/workflows/platform-builds.yml').write_text(workflow)
    git('add','.');git('commit','-qm','original tested application');base_commit=git('rev-parse','HEAD')
    (root/'config').mkdir();plan=dict(version=version,commit=base_commit,run_id='41',preserve=list(release_plan.PRESERVED),rebuild=['ubuntu-amd64'])
    (root/'config/release-reuse.json').write_text(json.dumps(plan));(root/'scripts/package_linux.py').write_text('corrected Ubuntu packaging')
    git('add','.');git('commit','-qm','Ubuntu-only correction')
    check(release_plan.load_reuse(root,version)==plan,'targeted preservation accepts Ubuntu-only changes in a real Git history')
    current=dict(version=version,commit=git('rev-parse','HEAD'),run_id='42')
    record=dict(version=version,commit=base_commit,run_id='41',platform='windows-x64',status='passed',reports={k:dict(version=version,status='passed') for k in ('native','source','installer')})
    release_plan.verify_report(record,current,'windows-x64',plan)
    check(record['commit']==base_commit and record['run_id']=='41','preservation retains the original passing installer commit and run')
    bad=dict(record,reports=dict(record['reports'],installer=dict(version=version,status='failed')))
    try:release_plan.verify_report(bad,current,'windows-x64',plan)
    except ValueError:check(True,'a failed original installation check blocks preservation')
    else:raise AssertionError('Failed installer validation was preserved')
    bad=dict(record,commit=current['commit'])
    try:release_plan.verify_report(bad,current,'windows-x64',plan)
    except ValueError:check(True,'a preserved report cannot be relabeled with the replacement commit')
    else:raise AssertionError('Relabeled validation was accepted')
    previous=dict(name='Native platform validation',path='.github/workflows/platform-builds.yml',head_sha=base_commit,head_branch='main',repository=dict(full_name='example/RDataCraft'),event='push',status='completed')
    jobs=dict(jobs=[dict(name=name,status='completed',conclusion='success') for name in ('mac (macos-15, arm64)','mac (macos-15-intel, x86_64)','windows')])
    release_plan.verify_prior_run(plan,'example/RDataCraft',lambda path:jobs if '/jobs?' in path else previous)
    check(True,'preservation verifies all three original successful platform jobs and their repository/commit')
    wrong=dict(previous,head_sha='b'*40)
    try:release_plan.verify_prior_run(plan,'example/RDataCraft',lambda path:jobs if '/jobs?' in path else wrong)
    except ValueError:check(True,'a previous run from a different commit cannot supply preserved installers')
    else:raise AssertionError('Wrong original run accepted')
    (root/'.github/workflows/platform-builds.yml').write_text(workflow.replace("r-version: '4.6.1'","r-version: '9.9.9'"))
    git('add','.');git('commit','-qm','changed Windows runtime input')
    try:release_plan.load_reuse(root,version)
    except ValueError:check(True,'changes to actual Windows build inputs block installer preservation')
    else:raise AssertionError('Changed Windows workflow was allowed')
    (root/'.github/workflows/platform-builds.yml').write_text(workflow);(root/'R/plot.R').write_text('changed scientific code');git('add','.');git('commit','-qm','changed application')
    try:release_plan.load_reuse(root,version)
    except ValueError:check(True,'a shared scientific-code change blocks preservation')
    else:raise AssertionError('Changed shared application was allowed')
    check(release_plan.load_reuse(root,version+'1') is None,'a prior version’s preservation plan cannot carry into a future release')

with tempfile.TemporaryDirectory() as temporary:
    root = Path(temporary)
    inputs = root / 'inputs'
    inputs.mkdir()
    (root / 'artifacts').mkdir()
    env = dict(GITHUB_SHA='a' * 40, GITHUB_RUN_ID='42', GITHUB_REF='refs/heads/main',
               GITHUB_EVENT_NAME='push', GITHUB_REPOSITORY='example/RDataCraft')
    base = dict(version=version, commit=env['GITHUB_SHA'], run_id='42')
    installers = []
    for platform in release_assets.PLATFORMS:
        name = release_assets.installer_name(platform)
        installer = inputs / name
        installer.write_bytes(('synthetic installer ' + platform).encode())
        installers.append(installer)
        check(version not in name, 'installer filename remains stable while provenance retains the release version')
        release_assets.write_json(inputs / (platform + '-validation.json'), dict(
            **base, status='passed', platform=platform, installer=name, sha256=release_assets.digest(installer)))
    for platform in (*release_assets.PLATFORMS, 'native'):
        archive = inputs / f'RDataCraft-{version}-{platform}-sources.tar.gz'
        with tarfile.open(archive, 'w:gz'):
            pass
        release_assets.write_json(inputs / (platform + '-source-record.json'), dict(
            **base, archive=archive.name, sha256=release_assets.digest(archive)))
    def application_archive(command, **kwargs):
        destination = next(v.split('=', 1)[1] for v in command if v.startswith('--output='))
        with tarfile.open(destination, 'w'):
            pass
    with patch.dict(os.environ, env), patch.object(release_assets, 'ROOT', root), patch.object(release_assets.subprocess, 'run', side_effect=application_archive):
        output = root / 'release'
        release_assets.assemble(inputs, output)
        check(len(list(output.glob('*.dmg'))) == 2 and len(list(output.glob('*-setup.exe'))) == 1 and len(list(output.glob('*.deb'))) == 1,
              'release assembly retains precisely four tested platform installers')
        report = json.loads((output / f'RDataCraft-{version}-validation.json').read_text())
        check(report['commit'] == env['GITHUB_SHA'] and len(report['platforms']) == 4,
              'release validation binds all four installers to one commit and Actions run')
        with tarfile.open(output / f'RDataCraft-{version}-sources.tar.gz') as archive:
            check(len([n for n in archive.getnames() if n.endswith('-sources.tar.gz')]) == 5 and 'application-source.tar' in archive.getnames(),
                  'release source bundle includes the current application and five dependency source parts')
        preserved_inputs=root/'preserved-inputs'
        __import__('shutil').copytree(inputs,preserved_inputs)
        replacement=dict(env,GITHUB_SHA='c'*40,GITHUB_RUN_ID='43')
        preserve_plan=dict(version=version,commit=env['GITHUB_SHA'],run_id='42',preserve=list(release_plan.PRESERVED),rebuild=['ubuntu-amd64'])
        for platform in release_assets.PLATFORMS:
            path=preserved_inputs/(platform+'-validation.json');value=json.loads(path.read_text())
            value['size']=(preserved_inputs/value['installer']).stat().st_size
            value['reports']={k:dict(version=version,status='passed') for k in ('native','source','installer')}
            if platform=='ubuntu-amd64':value.update(commit=replacement['GITHUB_SHA'],run_id='43')
            release_assets.write_json(path,value)
        for path in preserved_inputs.glob('*-source-record.json'):
            value=json.loads(path.read_text());platform=value.get('platform',path.name.removesuffix('-source-record.json'))
            if platform not in release_plan.PRESERVED:value.update(commit=replacement['GITHUB_SHA'],run_id='43')
            # Existing fixture records predate per-platform fields; actual records carry them.
            if platform!='native':value['platform']=platform
            release_assets.write_json(path,value)
        with patch.dict(os.environ,replacement),patch.object(release_assets,'load_reuse',return_value=preserve_plan):
            preserved_output=root/'preserved-release';release_assets.assemble(preserved_inputs,preserved_output)
            report=json.loads((preserved_output/f'RDataCraft-{version}-validation.json').read_text())
            check(all(release_assets.digest(preserved_output/p.name)==release_assets.digest(p) for p in installers),'targeted release preserves the exact previously tested installer bytes')
            check(all(r['commit']==(replacement['GITHUB_SHA'] if r['platform']=='ubuntu-amd64' else env['GITHUB_SHA']) for r in report['platforms']),'targeted release honestly retains each platform’s actual build commit')
            with tarfile.open(preserved_output/f'RDataCraft-{version}-sources.tar.gz') as archive:
                check('application-source-'+env['GITHUB_SHA']+'.tar' in archive.getnames() and 'application-source.tar' in archive.getnames(),'targeted source release includes both original and corrected application commits')
            victim=preserved_inputs/installers[0].name;original_bytes=victim.read_bytes();victim.write_bytes(b'changed after original validation')
            try:release_assets.assemble(preserved_inputs,root/'tampered-preserved')
            except ValueError:check(True,'targeted preservation still rejects modified installer bytes')
            else:raise AssertionError('Changed preserved bytes accepted')
            victim.write_bytes(original_bytes)
        original = installers[0].read_bytes()
        installers[0].write_bytes(b'tampered fixture')
        try:
            release_assets.assemble(inputs, root / 'tampered')
        except ValueError:
            check(True, 'release assembly rejects installer bytes changed after validation')
        else:
            raise AssertionError('Changed installer passed release assembly')
        installers[0].write_bytes(original)
        first = inputs / (release_assets.PLATFORMS[0] + '-validation.json')
        record = json.loads(first.read_text())
        record['commit'] = 'b' * 40
        release_assets.write_json(first, record)
        try:
            release_assets.assemble(inputs, root / 'wrong-commit')
        except ValueError:
            check(True, 'release assembly rejects a passing report from a different commit')
        else:
            raise AssertionError('Wrong commit passed release assembly')
        record['commit'] = env['GITHUB_SHA']
        release_assets.write_json(first, record)
        source_record = inputs / 'native-source-record.json'
        source_record.unlink()
        try:
            release_assets.assemble(inputs, root / 'missing-source')
        except ValueError:
            check(True, 'release assembly refuses installers without matching native source material')
        else:
            raise AssertionError('Missing sources passed release assembly')

    # A published release cannot be replaced by a later main-branch build.
    previous = Path.cwd()
    try:
        os.chdir(root)
        (root / 'dist').mkdir()
        shutil = __import__('shutil')
        shutil.copytree(output, root / 'dist/release')
        with patch.dict(os.environ, env), patch.object(publish_release, 'api', return_value=[dict(tag_name='v'+version, draft=False)]) as remote, patch.object(publish_release.subprocess, 'run') as command:
            try: publish_release.main()
            except ValueError:
                check(remote.call_count == 1 and command.call_count == 0, 'release publication refuses to modify an already published version')
            else: raise AssertionError('Published release was overwritten')

        # Emulate a real unpublished draft: the tag lookup returns 404 and
        # the numeric release ID remains usable before a tag is published.
        def publication_fixture(publish, problem=None, existing=False, fixture_env=None):
            active_env = fixture_env or env
            state = dict(published=False, tag=False, assets_checked=False)
            release = dict(id=7, tag_name='v'+version, target_commitish=active_env['GITHUB_SHA'], draft=True, assets=[])
            original_open = Path.open
            def windows_text_open(path, mode='r', *args, **kwargs):
                # Reproduce both a Windows legacy locale and CRLF translation.
                # UTF-8 bytes and decoded text must match on every test host.
                if path.name == 'release-notes.md' and 'b' not in mode:
                    if kwargs.get('encoding') in (None, 'locale'):
                        kwargs['encoding'] = 'cp1252'
                    if any(flag in mode for flag in ('w', 'a', 'x')) and kwargs.get('newline') is None:
                        kwargs['newline'] = '\r\n'
                return original_open(path, mode, *args, **kwargs)
            def command(args, **kwargs):
                if args[:2] == ['gh', 'api']:
                    if problem == 'tag':
                        return subprocess.CompletedProcess(args, 0, json.dumps(dict(object=dict(type='commit',sha='b'*40))), '')
                    return subprocess.CompletedProcess(args, 1, '', 'HTTP 404')
                return subprocess.CompletedProcess(args, 0, '', '')
            def remote(path, payload=None, method='PATCH'):
                if '/releases/tags/' in path:
                    raise AssertionError('Unpublished drafts must not be looked up by a published tag URL')
                if '/releases?' in path: return [release] if existing else []
                if '/assets?' in path:
                    state['assets_checked'] = True
                    values = [dict(name=f.name,size=f.stat().st_size,state='uploaded',digest='sha256:'+release_assets.digest(f)) for f in (root/'dist/release').iterdir() if f.is_file()]
                    if problem == 'digest': values[0]['digest'] = 'sha256:' + '0'*64
                    if problem == 'missing': values.pop()
                    return values
                if path.endswith('/git/refs'):
                    assert method=='POST' and payload==dict(ref='refs/tags/v'+version,sha=active_env['GITHUB_SHA']) and state['assets_checked']
                    state['tag'] = True
                    return dict(object=dict(type='commit',sha=active_env['GITHUB_SHA']))
                if '/git/ref/' in path:
                    assert state['tag']
                    return dict(object=dict(type='commit',sha=active_env['GITHUB_SHA']))
                if payload is not None:
                    if 'body' in payload:
                        assert 'Copy with headers' in payload['body'] and 'Clear cells' in payload['body']
                        assert 'Figure settings \u2192 XY lines & fitted curves' in payload['body']
                        assert 'First pasted row \u2192 Column names' in payload['body'] and '\u2318V' in payload['body']
                        assert payload['body'] == (root/'artifacts/release-notes.md').read_bytes().decode('utf-8')
                    if payload.get('draft') is False:
                        assert state['assets_checked'] and state['tag']
                        state['published'] = True
                    release.update(payload)
                return release
            with patch.dict(os.environ, active_env), patch.object(publish_release, 'api', side_effect=remote), patch.object(publish_release.subprocess, 'run', side_effect=command), patch.object(Path, 'open', windows_text_open):
                try: publish_release.main(publish=publish)
                except ValueError:
                    if not problem: raise
                else:
                    if problem: raise AssertionError('Invalid remote release passed publication')
            return state['published']
        check(not publication_fixture(False), 'default release preparation leaves a draft unpublished')
        check(publication_fixture(True), 'new draft is verified by numeric ID and published with the tested tag')
        check(publication_fixture(True,existing=True), 'existing unpublished draft can be completed without a tag lookup')
        note_bytes = (root/'artifacts/release-notes.md').read_bytes()
        check('\u2192' in note_bytes.decode('utf-8') and b'\r' not in note_bytes,
              'release notes retain exact UTF-8 and LF bytes under Windows cp1252 and CRLF defaults')
        for problem in ('digest','missing','tag'):
            check(not publication_fixture(True,problem), 'publication rejects remote '+problem+' mismatch')
        shutil.rmtree(root/'dist/release');shutil.copytree(preserved_output,root/'dist/release')
        with patch.object(publish_release,'load_reuse',return_value=preserve_plan):
            check(publication_fixture(True,fixture_env=replacement),'targeted Ubuntu release publishes with the original three installer reports intact')
            notes=(root/'artifacts/release-notes.md').read_text(encoding='utf-8')
            check(preserve_plan['commit'] in notes and 'only Ubuntu was rebuilt' in notes,'targeted release notes disclose original installer provenance')
    finally:
        os.chdir(previous)

print(checks, "release-tool checks passed.")

# Release gating retains core failures and does not run extended UI sequences.
import plistlib
spec = importlib.util.spec_from_file_location('mac_bundle_validation', ROOT/'scripts/test_macos_bundle.py')
mac_validation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mac_validation)
for failing in ('studio', None):
    with tempfile.TemporaryDirectory() as temporary:
        output = Path(temporary)/'native'
        def fake_run(command, **kwargs):
            if command[1] == 'attach':
                app = output/'mounted/Fixture.app/Contents'
                app.mkdir(parents=True)
                (app/'Info.plist').write_bytes(plistlib.dumps({
                    'CFBundleShortVersionString':json.loads((ROOT/'config/release.json').read_text())['version'],
                    'UTExportedTypeDeclarations':[
                        {'UTTypeIdentifier':identifier,'UTTypeTagSpecification':{'public.filename-extension':[ext]}}
                        for identifier,ext in [('org.rdatacraft.study','rdcraft'),('org.rdatacraft.project','rdatacraft')]]}))
                (app/'Resources').mkdir()
                (app/'Resources/RDataCraftDocument.icns').write_bytes((ROOT/'desktop/RDataCraftDocument.icns').read_bytes())
        class FakeProcess:
            def __init__(self, command, **kwargs):
                mode = command[1].split('-test=')[0][2:]
                directory = Path(command[1].split('=',1)[1]);directory.mkdir()
                (directory/'report.json').write_text(json.dumps({'status':'passed','checks':['fixture check']}))
                self.returncode = 1 if mode == failing else 0
            def poll(self):
                return self.returncode
        with patch.object(sys,'argv',['test','--dmg','fixture.dmg','--output',str(output)]), patch.object(mac_validation.subprocess,'run',fake_run), patch.object(mac_validation.subprocess,'Popen',FakeProcess):
            blocked = False
            try:
                mac_validation.main()
            except RuntimeError:
                blocked = True
            if failing == 'studio':
                check(blocked,'required core native failure still blocks release')
            else:
                summary = json.loads((output/'validation.json').read_text())
                check(not blocked and all(v['status']=='not_run' for v in summary['advisory_workflows'].values()) and set(summary['workflows'])=={'studio','multiwindow','graph'},'default installer validation runs core checks without extended UI sequences')
print(checks, 'total release-tool checks passed.')
