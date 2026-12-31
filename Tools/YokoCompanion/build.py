#!/usr/bin/env python3
"""Build two minimum-privilege Yoko companion user app IPAs; never install or publish."""
import hashlib, os, pathlib as P, plistlib, re, shutil, subprocess as sp, sys, zipfile
src=P.Path(__file__).resolve().parent
out=P.Path(sys.argv[1]).resolve();out.mkdir(parents=True,exist_ok=True)
tools=P.Path(os.environ['YC_TOOLS']).resolve(); sdkzip=P.Path(os.environ['YC_SDK_ZIP']).resolve()
def digest(p):
 with open(p,'rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
assert digest(sdkzip)=='593df8c02f5c64cc643ca6e90352a82a21d25091a2b981fcc71a8d70b28afaa0'
sdkroot=out/'sdk';sdkroot.mkdir(exist_ok=True)
with zipfile.ZipFile(sdkzip) as z:z.extractall(sdkroot)
sdk=sdkroot/'Yoko'
for line in (sdk/'SHA256SUMS').read_text().splitlines():
 h,rel=line.split(None,1);assert digest(sdk/rel)==h
env=dict(os.environ,PATH=str(tools)+':'+os.environ['PATH'])
def run(*args,**kw):
 return sp.run([str(a) for a in args],check=True,env=env,**kw)
def get(*args):return run(*args,capture_output=True).stdout
sp.run(['cc','-std=c99','-fsanitize=undefined','-Wall','-Wextra','-Werror',src/'ContainerPolicy.c',src/'test_policy.c','-o',out/'policy-test'],check=True)
run(out/'policy-test')
sp.run(['cc','-std=c99','-fsanitize=undefined','-Wall','-Wextra','-Werror','-pthread',src/'Probe.c',src/'test_probe.c','-o',out/'probe-test'],check=True)
run(out/'probe-test')
files=['bootstrap_build.py','provenance.json','Probe.c','Probe.h','test_probe.c','main.m','ContainerPolicy.c','ContainerPolicy.h','test_policy.c','Status.html','README.md','SOURCES.txt','build.py','LICENSE']
def archive(path,root,items,execs=()):
 with zipfile.ZipFile(path,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
  for f in sorted(items):
   zi=zipfile.ZipInfo(f.relative_to(root).as_posix(),(2021,1,1,0,0,0));zi.create_system=3
   zi.external_attr=(0o100755 if f in execs else 0o100644)<<16
   zi.compress_type=zipfile.ZIP_DEFLATED
   with f.open('rb') as inp,z.open(zi,'w') as dest:shutil.copyfileobj(inp,dest,1024*1024)
 with zipfile.ZipFile(path) as z: assert z.testzip() is None
for arch,minos,sdkvar in [('armv7','6.0','YC_IOS6'),('arm64','7.0','YC_IOS7')]:
 target=out/arch;app=target/'Payload'/'YokoCompanion.app'
 for d in ('Frameworks','Notices','Sources'):(app/d).mkdir(parents=True,exist_ok=True)
 args=['-target',arch+'-apple-ios'+minos,'-isysroot',os.environ[sdkvar],'-B'+str(tools),'-Os','-Werror','-Wall','-Wextra','-Wno-unused-parameter','-Wno-deprecated-declarations']
 run(tools/'clang',*args,'-fobjc-arc','-I'+str(sdk),'-c',src/'main.m','-o',target/'main.o')
 run(tools/'clang',*args,'-std=c99','-c',src/'ContainerPolicy.c','-o',target/'policy.o')
 run(tools/'clang',*args,'-std=c99','-c',src/'Probe.c','-o',target/'probe.o')
 exe=app/'YokoCompanion';dylib=app/'Frameworks'/'libyoko.dylib'
 run(tools/'clang',*args,target/'main.o',target/'policy.o',target/'probe.o','-framework','UIKit','-framework','Foundation','-framework','CoreGraphics','-lobjc','-o',exe)
 run(tools/'lipo',sdk/'libyoko.dylib','-thin',arch,'-output',dylib)
 run(tools/'ldid','-S',dylib);run(tools/'ldid','-S',exe)
 for f in [exe,dylib]:
  assert not get(tools/'ldid','-e',f).strip(), 'Unexpected entitlement'
  assert 'LC_CODE_SIGNATURE' in get(tools/'otool','-l',f).decode()
  assert arch in get(tools/'lipo','-info',f).decode()
 for n in ['icudtl.dat','content_shell.pak','snapshot_blob.bin']:
  if (sdk/n).is_file():shutil.copyfile(sdk/n,app/n)
 for n in ['LICENSE','LICENSE-Chromium','NOTICE','Chromium-credits.html','SHA256SUMS','README.md']:shutil.copyfile(sdk/n,app/'Notices'/n)
 for n in files:shutil.copyfile(src/n,app/'Sources'/n)
 shutil.copyfile(src/'Status.html',app/'Status.html');shutil.copyfile(src/'SOURCES.txt',app/'SOURCES.txt')
 info={'CFBundleDevelopmentRegion':'ru','CFBundleExecutable':'YokoCompanion','CFBundleIdentifier':'org.mintai.yokocompanion','CFBundleInfoDictionaryVersion':'6.0','CFBundleDisplayName':'Yoko Companion','CFBundleName':'Yoko Companion','CFBundlePackageType':'APPL','CFBundleShortVersionString':'0.3','CFBundleVersion':'3','LSRequiresIPhoneOS':True,'MinimumOSVersion':minos,'UIDeviceFamily':[1,2],'UIRequiredDeviceCapabilities':[arch],'UISupportedInterfaceOrientations':['UIInterfaceOrientationPortrait']}
 (app/'Info.plist').write_bytes(plistlib.dumps(info));path=out/('YokoSDK-Companion_0.3_stock_'+arch+'.ipa');archive(path,target,[f for f in app.rglob('*') if f.is_file()],[exe,dylib]);print(path,path.stat().st_size,digest(path),flush=True)
path=out/'YokoSDK-Companion_0.3_stock_source.zip';archive(path,src,[src/f for f in files]);print(path,path.stat().st_size,digest(path))
