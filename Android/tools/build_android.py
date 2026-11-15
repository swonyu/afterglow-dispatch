#!/usr/bin/env python3
"""Coordinated offline unsigned packaging. Never downloads, signs, installs or operates devices."""
from pathlib import Path
import argparse
import hashlib
import json
import os
import signal
import stat
import sys
import time
import uuid
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT.parent/'Tools'))
from qa_slot import validate_slot_receipt
from qa_process import now, run_owned_command, write_json

LOCK = Path('/tmp/dot-ios-build.lock')
ANDROID = '{http://schemas.android.com/apk/res/android}'

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--slot-receipt', type=Path, required=True)
    parser.add_argument('--debug-candidate', action='store_true')
    parser.add_argument('--output',type=Path,required=True,help='A fresh isolated output directory')
    parser.add_argument('--sdk-root',type=Path,default=Path('/opt/homebrew/share/android-commandlinetools'))
    parser.add_argument('--jdk-home',type=Path,default=Path('/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home'))
    args=parser.parse_args()
    admission=validate_slot_receipt(args.slot_receipt,workspace='5e2ff0092f08',project_root=ROOT.parent,
        modes=['android-debug-apk' if args.debug_candidate else 'android-release-apk'])
    deadline=admission['deadline_monotonic']
    args.output.mkdir(parents=True,exist_ok=False)
    token=uuid.uuid4().hex
    report={'started':now(),'mode':'android-debug-apk' if args.debug_candidate else 'android-release-apk',
        'scope':'unsigned packaging only','acknowledgment':admission['receipt'],'commands':[],
        'installed':False,'signed':False,'runtime_validation':'unrun','status':'preflight'}
    held_identity=None;owner_identity=None;owner_bytes=None;clean=True
    toolchain=args.sdk_root/'build-tools/36.0.0'
    android_jar=args.sdk_root/'platforms/android-36/android.jar'
    sources=sorted((ROOT/'core/src').rglob('*.java'))+sorted((ROOT/'app/src/main/java').rglob('*.java'))
    manifest=ROOT/'app/src/main/AndroidManifest.xml'
    tracked=sources+[manifest]+sorted(p for p in (ROOT/'app/src/main/res').rglob('*') if p.is_file())
    tracked+=sorted((ROOT/'tools').glob('*.py'))+[ROOT.parent/'Tools/qa_slot.py']
    before={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in tracked}
    report['source_sha256']=before
    env=os.environ.copy();env['JAVA_HOME']=str(args.jdk_home)
    def save():write_json(args.output/'report.json',report)
    def run(label,command,seconds):
        nonlocal clean
        budget=min(seconds,deadline-time.monotonic()-admission['cleanup_reserve_seconds'])
        if budget<=0:raise RuntimeError('Acknowledged window exhausted; no further command started')
        def started(receipt):report['active_command']=dict(receipt,label=label);save()
        def finished(receipt):
            nonlocal clean
            report['commands'].append(dict(receipt,label=label))
            clean=clean and receipt['cleanup']['clean']
            if receipt['cleanup']['clean']:report['active_command']=None
            save()
        receipt=run_owned_command([str(x) for x in command],cwd=ROOT,log=args.output/(label+'.log'),
            timeout=budget,env=env,on_start=started,on_finish=finished,term_grace=3,kill_grace=2)
        if receipt['exit_code']!=0 or not receipt['cleanup']['clean']:raise RuntimeError(label+' failed; inspect retained log')
        return (args.output/(label+'.log')).read_text(errors='replace')
    def interrupted(signum,frame):raise KeyboardInterrupt('Owned packaging received '+str(signum))
    try:
        for sig in (signal.SIGINT,signal.SIGTERM):signal.signal(sig,interrupted)
        for path in [args.jdk_home/'bin/java',args.jdk_home/'bin/javac',android_jar,
                     toolchain/'core-lambda-stubs.jar',toolchain/'aapt2',toolchain/'d8',toolchain/'zipalign']:
            if not path.is_file():raise RuntimeError('Required installed tool missing: '+str(path))
        previous_mask=signal.pthread_sigmask(signal.SIG_BLOCK,{signal.SIGINT,signal.SIGTERM})
        try:
            LOCK.mkdir(mode=0o700) # One immediate attempt; no waiter or stale-lock removal.
            st=LOCK.lstat();held_identity=(st.st_dev,st.st_ino)
            owner_bytes=(json.dumps({'owner':'afterglow-android-5e2ff0092f08','pid':os.getpid(),'token':token,
                'output':str(args.output),'slot_receipt':str(args.slot_receipt)},sort_keys=True)+'\n').encode()
            fd=os.open(LOCK/'owner.json',os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600)
            with os.fdopen(fd,'wb') as out:
                st=os.fstat(out.fileno());owner_identity=(st.st_dev,st.st_ino);out.write(owner_bytes);out.flush();os.fsync(out.fileno())
        finally:signal.pthread_sigmask(signal.SIG_SETMASK,previous_mask)
        report['lock_acquired']=now();report['status']='running';save()
        run('java-version',[args.jdk_home/'bin/java','-version'],10)
        tree=ET.parse(manifest);application=tree.getroot().find('application')
        if application is None:raise RuntimeError('Missing application')
        permissions=tree.getroot().findall('uses-permission')
        if permissions:raise RuntimeError('Offline candidate unexpectedly requests a permission')
        application.set(ANDROID+'debuggable','true' if args.debug_candidate else 'false')
        if args.debug_candidate:application.set(ANDROID+'label','Afterglow (Test)')
        manifest_copy=args.output/'AndroidManifest.xml';tree.write(manifest_copy,encoding='utf-8',xml_declaration=True)
        generated=args.output/'generated';generated.mkdir()
        config=generated/'com/afterglow/dispatch/BuildConfig.java';config.parent.mkdir(parents=True)
        config.write_text('package com.afterglow.dispatch; public final class BuildConfig { public static final boolean LOCAL_REWARD_PREVIEW = '+('true' if args.debug_candidate else 'false')+'; }\n')
        resources=args.output/'resources.zip';package=args.output/'resources.ap_'
        run('resources-compile',[toolchain/'aapt2','compile','--dir',ROOT/'app/src/main/res','-o',resources],40)
        package_id='com.afterglow.dispatch.qa' if args.debug_candidate else 'com.afterglow.dispatch'
        run('resources-link',[toolchain/'aapt2','link','--manifest',manifest_copy,'-I',android_jar,
            '--java',generated,'--custom-package','com.afterglow.dispatch','--rename-manifest-package',package_id,
            '--min-sdk-version','26','--target-sdk-version','36','-o',package,resources],40)
        classes=args.output/'classes';classes.mkdir()
        run('app-compile',[args.jdk_home/'bin/javac','-source','8','-target','8','-encoding','UTF-8',
            '-Xlint:all,-options','-bootclasspath',str(toolchain/'core-lambda-stubs.jar')+os.pathsep+str(android_jar),
            '-d',classes,*sources,*sorted(generated.rglob('*.java'))],90)
        class_jar=args.output/'classes.jar'
        with zipfile.ZipFile(class_jar,'w',zipfile.ZIP_DEFLATED) as archive:
            for path in sorted(classes.rglob('*.class')):archive.write(path,str(path.relative_to(classes)))
        dex=args.output/'dex';dex.mkdir()
        run('dex',[toolchain/'d8','--lib',android_jar,'--min-api','26','--output',dex,class_jar],90)
        unaligned=args.output/'Afterglow-unaligned-unsigned.apk'
        with zipfile.ZipFile(package) as base,zipfile.ZipFile(unaligned,'w',zipfile.ZIP_DEFLATED) as archive:
            for item in base.infolist():archive.writestr(item,base.read(item))
            for path in sorted(dex.glob('*.dex')):archive.write(path,path.name)
        apk=args.output/('Afterglow-test-unsigned.apk' if args.debug_candidate else 'Afterglow-release-unsigned.apk')
        run('align',[toolchain/'zipalign','-P','16','-f','4',unaligned,apk],20)
        run('verify-align',[toolchain/'zipalign','-c','-P','16','4',apk],20)
        badging=run('manifest',[toolchain/'aapt2','dump','badging',apk],20)
        if 'uses-permission:' in badging:raise RuntimeError('Packaged app unexpectedly requests permissions')
        if "package: name='"+package_id+"'" not in badging:raise RuntimeError('Packaged application identity mismatch')
        if (not args.debug_candidate) and 'application-debuggable' in badging:raise RuntimeError('Release candidate is debuggable')
        report['apk']={'path':str(apk),'bytes':apk.stat().st_size,'sha256':hashlib.sha256(apk.read_bytes()).hexdigest(),'application_id':package_id}
        report['status']='packaged-unsigned-runtime-unverified'
    except BaseException as error:
        report['status']='blocked' if held_identity is None else 'failed';report['error']=repr(error)
    finally:
        report['source_unchanged']=before=={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in tracked}
        if not report['source_unchanged']:report['status']='source-changed'
        if held_identity is not None:
            try:
                st=LOCK.lstat()
                if not clean or not stat.S_ISDIR(st.st_mode) or (st.st_dev,st.st_ino)!=held_identity:
                    raise RuntimeError('Exact owned lock identity/child cleanup not established')
                fd=os.open(LOCK,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
                try:
                    st=os.fstat(fd)
                    if (st.st_dev,st.st_ino)!=held_identity or os.listdir(fd)!=['owner.json']:raise RuntimeError('Lock changed; retained')
                    marker=os.open('owner.json',os.O_RDONLY|os.O_NOFOLLOW,dir_fd=fd)
                    with os.fdopen(marker,'rb') as stream:
                        st=os.fstat(stream.fileno())
                        if (st.st_dev,st.st_ino)!=owner_identity or stream.read()!=owner_bytes:raise RuntimeError('Lock owner changed; retained')
                    os.unlink('owner.json',dir_fd=fd)
                finally:os.close(fd)
                LOCK.rmdir();report['lock_released']=now()
            except BaseException as error:report['status']='cleanup-unresolved';report['cleanup_error']=repr(error)
        report['finished']=now();save();print(json.dumps({'status':report['status'],'report':str(args.output/'report.json')}))
    return 0 if report['status']=='packaged-unsigned-runtime-unverified' else 1

if __name__=='__main__':sys.exit(main())
