#!/usr/bin/env python3
"""Host-JVM checks only: no Android SDK, device, network, signing or shared-Mac build action."""
from pathlib import Path
import argparse
import datetime as dt
import hashlib
import json
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--java', default='java')
    parser.add_argument('--javac', help='Optional javac binary. Omit to use the installed compiler module.')
    parser.add_argument('--release-11', action='store_true', help='Require a complete JDK supporting --release 11.')
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    sources = sorted((ROOT/'core/src').rglob('*.java')) + sorted((ROOT/'core/tests').rglob('*.java'))
    tracked = sources + sorted(p for p in (ROOT/'parity').rglob('*') if p.is_file())
    manifest = {str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in tracked}
    result = {'started_utc':dt.datetime.now(dt.timezone.utc).isoformat(), 'scope':'host JVM only',
              'source_sha256':manifest,'commands':[], 'results':[],
              'java_11_api_compatibility':bool(args.release_11),
              'qualification':'Java11 API compatibility checked only with --release-11; source/target alone uses installed runtime APIs.',
              'android_app_build':'not run', 'android_device_or_emulator':'not run'}
    def run(label, command, timeout):
        completed = subprocess.run([str(c) for c in command],capture_output=True,timeout=timeout)
        (args.output/(label+'.stdout.log')).write_bytes(completed.stdout)
        (args.output/(label+'.stderr.log')).write_bytes(completed.stderr)
        result['commands'].append({'label':label,'command':[str(c) for c in command],'exit_code':completed.returncode})
        if completed.returncode:
            raise RuntimeError(label+' failed: '+completed.stderr.decode(errors='replace')[-4000:])
        return completed.stdout.decode()
    try:
        run('java-version',[args.java,'-version'],10)
        classes=args.output/'classes';classes.mkdir()
        compiler=[args.javac] if args.javac else [args.java,'-m','jdk.compiler/com.sun.tools.javac.Main']
        compatibility=['--release','11'] if args.release_11 else ['-source','11','-target','11']
        run('compile',compiler+compatibility+['-encoding','UTF-8','-Xlint:all,-options','-d',classes]+sources,60)
        for label,main in [('core','com.afterglow.dispatch.core.CoreHarness'),('session','com.afterglow.dispatch.session.SessionHarness')]:
            output=run(label,[args.java,'-cp',classes,main,ROOT/'parity'],60)
            summary=json.loads(output.strip().splitlines()[-1]);result['results'].append(summary)
            if summary.get('failed')!=0 or not summary.get('passed'): raise RuntimeError('Incomplete or failed '+label+' checks')
        result['status']='passed'
    except Exception as failure:
        result['status']='failed';result['failure']=str(failure)
    finally:
        after={str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in tracked}
        result['source_unchanged']=after==manifest
        result['finished_utc']=dt.datetime.now(dt.timezone.utc).isoformat()
        (args.output/'report.json').write_text(json.dumps(result,indent=2)+'\n')
        print(json.dumps(result,indent=2))
    return 0 if result['status']=='passed' and result['source_unchanged'] else 1

if __name__=='__main__':sys.exit(main())
