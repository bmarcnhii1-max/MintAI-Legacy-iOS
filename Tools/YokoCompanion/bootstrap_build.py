#!/usr/bin/env python3
"""Prepare pinned Linux x86_64 legacy iOS build dependencies in this directory only."""
import concurrent.futures, hashlib, json, pathlib, shutil, subprocess as sp, platform
R=pathlib.Path(__file__).resolve().parent
P=json.loads((R/'provenance.json').read_text())
assert platform.system()=='Linux' and platform.machine()=='x86_64'
def run(*cmd):sp.run(list(map(str,cmd)),check=True)
def check(p,sha):
 with open(p,'rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()==sha
def download(url,p,sha):
 if p.is_file() and check(p,sha):return p
 part=p.with_suffix(p.suffix+'.partial')
 run('curl','--proto','=https','--retry','2','-fsSL',url,'-o',part)
 if not check(part,sha):raise RuntimeError('download checksum mismatch: '+str(p))
 part.replace(p);return p
for k in ['sdk','arch','dist']:(R/k).mkdir(exist_ok=True)
t=P['clang11_toolchain']
file=download(t['url'],R/'dist/tool.xz',t['sha256'])
if not (R/'arch/linux/iphone/bin/clang').is_file():run('tar','-xf',file,'-C',R/'arch')
k=P['sdk_6_1']; repo=R/'sdk/complete61'
if not repo.is_dir():run('git','clone','--no-checkout','--depth=1',k['git'],repo)
if sp.run(['git','-C',repo,'cat-file','-e',k['rev']+'^{commit}'],capture_output=True).returncode:
 run('git','-C',repo,'fetch','--depth=1','origin',k['rev'])
run('git','-C',repo,'checkout',k['rev'],'--',k['path'])
run('git','-C',repo,'diff','--quiet',k['rev'],'--',k['path'])
k=P['sdk_7_1']
def get(a):
 url=a['url'].replace('https://github.com/qianjigui/iOS-sdks/raw/','https://raw.githubusercontent.com/qianjigui/iOS-sdks/')
 return download(url,R/'dist'/url.rsplit('/',1)[-1],a['sha256'])
with concurrent.futures.ThreadPoolExecutor(5) as e: parts=list(e.map(get,k['parts']))
if not (R/'sdk/iPhoneOS7.1.sdk/usr/include').is_dir():
 with (R/'dist/sdk71.zip').open('wb') as o:
  for p in parts:
   with p.open('rb') as f:shutil.copyfileobj(f,o)
 run('unzip','-qo',R/'dist/sdk71.zip','-d',R/'sdk')
print('Pinned compiler and SDKs ready. Set YC_TOOLS, YC_IOS6, YC_IOS7 and YC_SDK_ZIP as documented; run python3 build.py <new-output-dir>.')
