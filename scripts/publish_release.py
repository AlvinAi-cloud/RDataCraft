#!/usr/bin/env python3
"""Assemble a draft, or publish verified installers when explicitly requested."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time
from release_assets import installer_name, VERSION, digest, PLATFORMS
from release_plan import load_reuse,verify_report


def api(path, payload=None, method="PATCH"):
    args = ['gh', 'api', path]
    if payload is None:
        return json.loads(subprocess.check_output(args))
    # Give gh a complete, seekable request body, including when updating a draft.
    with tempfile.TemporaryDirectory() as folder:
        body = Path(folder) / 'request.json'
        body.write_bytes(json.dumps(payload, ensure_ascii=False).encode('utf-8'))
        return json.loads(subprocess.check_output(args + ['--method', method, '--input', str(body)]))


def same_asset(asset, path):
    return (asset.get('state') == 'uploaded' and asset.get('size') == path.stat().st_size
            and asset.get('digest') == 'sha256:' + digest(path))


def upload_files(repo, tag, sha, release_path, files):
    # Avoid concurrent large uploads. Only replace files in this commit's draft.
    for path in files:
        for attempt in range(3):
            current = api(release_path)
            if not current['draft'] or current['tag_name'] != tag or current['target_commitish'] != sha:
                raise ValueError('Draft identity changed during upload.')
            asset = next((a for a in current['assets'] if a['name'] == path.name), None)
            if asset and same_asset(asset, path):
                break
            print(f'Uploading {path.name} ({path.stat().st_size} bytes)', flush=True)
            args = ['gh', 'release', 'upload', tag, '--repo', repo]
            if asset:
                args.append('--clobber')
            result = subprocess.run(args + [str(path)], capture_output=True, text=True)
            if result.returncode == 0:
                break
            if attempt == 2 or not re.search(r'\b(408|429|5\d\d|EOF)\b|timed? out|timeout|connection reset|broken pipe',
                                             result.stderr, re.I):
                raise RuntimeError(f'Upload failed for {path.name}: {result.stderr}')
            # GitHub may have received the entire file before the connection dropped.
            # Re-read its digest before deciding whether to send it again.
            time.sleep(5 * (attempt + 1))


def main(publish=False):
    if os.environ.get('GITHUB_REF') != 'refs/heads/main' or os.environ.get('GITHUB_EVENT_NAME') not in ('push', 'workflow_dispatch'):
        raise SystemExit('Draft releases can only be prepared from main.')
    repo = os.environ['GITHUB_REPOSITORY']
    if not re.fullmatch(r'[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+', repo):
        raise ValueError('Invalid repository.')
    sha = os.environ['GITHUB_SHA']
    output = Path('dist/release')
    validation = json.loads((output / f'RDataCraft-{VERSION}-validation.json').read_text())
    if validation['status'] != 'passed' or validation['commit'] != sha or validation['run_id'] != os.environ['GITHUB_RUN_ID']:
        raise ValueError('Release validation differs from this workflow.')
    plan=load_reuse(Path.cwd(),VERSION)
    if plan:
        records=validation.get('platforms',[])
        if len(records)!=len(PLATFORMS) or {r.get('platform') for r in records}!=set(PLATFORMS):raise ValueError('Missing preserved platform provenance.')
        current=dict(version=VERSION,commit=sha,run_id=os.environ['GITHUB_RUN_ID'])
        for r in records:
            verify_report(r,current,r['platform'],plan)
            file=output/installer_name(r['platform'])
            if digest(file)!=r.get('sha256') or file.stat().st_size!=r.get('size'):raise ValueError('Preserved installer bytes differ from their original tested report.')
    expected = {installer_name(p) for p in PLATFORMS}
    if {p.name for p in output.iterdir() if p.suffix in ('.exe', '.dmg', '.deb')} != expected:
        raise ValueError('Expected precisely the four platform installers.')
    checksums = output / f'RDataCraft-{VERSION}-SHA256SUMS.txt'
    files = {p.name: p for p in output.iterdir() if p.is_file()}
    pending = set(files) - {checksums.name}
    for line in checksums.read_text().splitlines():
        value, name = line.split('  ', 1)
        if name not in pending or Path(name).name != name or digest(output / name) != value:
            raise ValueError('Release checksum verification failed.')
        pending.remove(name)
    if pending:
        raise ValueError('Missing release checksums: ' + ', '.join(sorted(pending)))
    tag = 'v' + VERSION
    # Draft releases do not have a published tag URL yet. Find them through
    # the authenticated collection and retain the numeric release identity.
    page = 1
    existing = None
    while True:
        releases = api(f'repos/{repo}/releases?per_page=100&page={page}')
        existing = next((r for r in releases if r['tag_name'] == tag), None)
        if existing is not None or len(releases) < 100:
            break
        page += 1
    if existing is not None and not existing['draft']:
        raise ValueError('This version is already published. Published releases are never overwritten.')
    probe = subprocess.run(['gh', 'api', f'repos/{repo}/git/ref/tags/{tag}'], capture_output=True, text=True)
    if probe.returncode:
        if '404' not in probe.stderr:
            raise RuntimeError('Cannot inspect the release tag: ' + probe.stderr)
        ref = None
    else:
        ref = json.loads(probe.stdout)['object']
        if ref['type'] != 'commit':
            raise ValueError('A manually annotated release tag requires review before updating.')
        if ref['sha'] != sha:
            if existing is None:
                raise ValueError('Existing tag differs from the tested commit.')
            comparison = api(f'repos/{repo}/compare/{ref["sha"]}...{sha}')
            if comparison['status'] != 'ahead':
                raise ValueError('Refusing to move the draft tag to a divergent commit.')
            api(f'repos/{repo}/git/refs/tags/{tag}', dict(sha=sha, force=False))
    notes = Path('artifacts/release-notes.md')
    # Binary UTF-8 keeps LF line endings identical on Windows and Unix hosts.
    notes.write_bytes((
        f'RDataCraft {tag}\n\n'
        'R-powered scientific plotting and statistics for Mac, Windows and Ubuntu.\n\n'
        f'## What’s new in {tag}\n\n'
        '- Compare dose-response curves, test Hill = 1 against a free coefficient, and include zero-dose controls. '
        'Review fit warnings and fixed parameters alongside the results.\n'
        '- Analyze matched observations at each X, fit longitudinal random-intercept models, '
        'estimate concentrations by inverse prediction and calculate bootstrap intervals.\n'
        '- Export a reproducible R analysis with data, code, settings, package versions and reference results. '
        'Review its contents before sharing.\n'
        '- Navigate directly to Setup, Results, Summary and Details. Nonlinear fits run in the background. '
        'After an interruption, look for a recovery copy on the welcome screen.\n'
        '- Review flagged observations on a worksheet copy, check the analysis locally or draft a Methods section. '
        'AI suggestions and Advanced R scripts still require review.\n\n'
        'Use **Figure settings → XY lines & fitted curves** to control graph layers. '
        'With the assistant open on a narrow screen, use **Settings ↓** to reach controls below the graph.\n\n'
        '## Downloads\n\n'
        f'- [Intel Mac](https://github.com/{repo}/releases/download/{tag}/RDataCraft-macos-x86_64.dmg)\n'
        f'- [Apple Silicon Mac](https://github.com/{repo}/releases/download/{tag}/RDataCraft-macos-arm64.dmg)\n'
        f'- [Windows x64](https://github.com/{repo}/releases/download/{tag}/RDataCraft-windows-x64-setup.exe)\n'
        f'- [Ubuntu 24.04 amd64](https://github.com/{repo}/releases/download/{tag}/RDataCraft-ubuntu-amd64.deb)\n\n'
        'Mac and Windows include R and the required packages. On Ubuntu, install the .deb with a package manager '
        'to resolve the system R 4.3 dependency. The app includes its R package library. '
        'Ubuntu uses SVG/PDF export for vector transfer. In-app package installation is available on Mac and Windows.\n\n'
        'Mac apps are ad-hoc signed and have no Apple notarization. Windows setup is unsigned. '
        'The Ubuntu download is a standalone .deb. Verify downloads with the attached SHA-256 checksums.\n\n'
        'New studies use .rdcraft. Older .rdatacraft studies remain readable. '
        'Studies with matched comparisons at each X require v0.7 or later (schema 16).\n\n'
        f'[GitHub Actions validation](https://github.com/{repo}/actions/runs/{validation["run_id"]}) '
        'covers the four installers. The attached validation report records the tested commit and run for each one. '
        'Live provider accounts and vector paste into outside design apps are outside the automated tests.\n\n'
        f'Release commit `{sha}`.\n'
        + (f'The tested Mac and Windows installers are preserved from `{plan["commit"]}` (run {plan["run_id"]}); only Ubuntu was rebuilt. Corresponding application source for both commits is included.\n' if plan else '')).encode('utf-8'))
    payload = dict(tag_name=tag, target_commitish=sha, name='RDataCraft ' + tag,
                   body=notes.read_text(encoding='utf-8'), draft=True)
    if existing is None:
        release = api(f'repos/{repo}/releases', payload, method='POST')
    else:
        release = api(f'repos/{repo}/releases/{existing["id"]}', payload)
    release_path = f'repos/{repo}/releases/{release["id"]}'
    upload_files(repo, tag, sha, release_path, sorted(files.values()))
    if publish:
        release = api(release_path)
        if not release['draft'] or release['tag_name'] != tag or release['target_commitish'] != sha:
            raise ValueError('Expected an unpublished draft before final verification.')
        assets = api(f'repos/{repo}/releases/{release["id"]}/assets?per_page=100')
        if len(assets) != len(files) or {a['name'] for a in assets} != set(files):
            raise ValueError('Uploaded release assets differ from the verified release folder.')
        for asset in assets:
            path = files[asset['name']]
            if not same_asset(asset, path):
                raise ValueError('Uploaded asset size/checksum mismatch: ' + asset['name'])
        if ref is None:
            api(f'repos/{repo}/git/refs', dict(ref='refs/tags/' + tag, sha=sha), method='POST')
        verified_ref = api(f'repos/{repo}/git/ref/tags/{tag}')['object']
        if verified_ref['type'] != 'commit' or verified_ref['sha'] != sha:
            raise ValueError('Release tag differs from the tested commit.')
        api(release_path, dict(draft=False, make_latest='true'))
        if api(release_path)['draft']:
            raise ValueError('GitHub did not publish the release.')
        print(f'Published: https://github.com/{repo}/releases/tag/{tag}')
    else:
        print(f'Draft ready: https://github.com/{repo}/releases (not published)')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--publish', action='store_true', help='Publish after verifying all uploaded assets and the tested release tag.')
    main(publish=parser.parse_args().publish)
