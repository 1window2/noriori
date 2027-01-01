# -*- coding: utf-8 -*-
# AltStore·SideStore 소스(altstore.json)를 GitHub Releases에서 만든다. 릴리스 워크플로가 새 판을 올릴 때마다 다시 만든다
# 소스 주소는 https://github.com/<저장소>/releases/latest/download/altstore.json 하나로 고정이다. 앱이 이 주소를 새로 읽어 업데이트를 알린다
#   gh api repos/<저장소>/releases --paginate --slurp > releases.json
#   python3 -I tools/altstore_source.py [--tag <태그>] releases.json altstore.json   (--tag: 아직 초안인 그 태그의 릴리스도 공개된 것처럼 넣는다)
#   python3 -I tools/altstore_source.py --check-build <빌드> <태그> releases.json   (태그 전 검사: 빌드 번호, 그 판의 영어 노트, 그림·권한)
#   python3 -I tools/altstore_source.py --check [releases.json]                    (자체 점검: 만든 소스가 두 앱의 형식에 맞는가)
# 버전마다 IPA 파일 이름은 noriori-<버전>-b<빌드>.ipa 다. 초안과 사전 릴리스는 넣지 않는다.
# 릴리스 워크플로는 초안에 IPA와 이 소스까지 다 올린 뒤에 공개한다. 그래서 지금 올리는 태그의 초안만 --tag로 받아 공개 뒤의 주소로 적는다
#
# 글은 모두 영어이고 저장소의 파일에서 온다(distribution/altstore/). 릴리스 본문(한국어 Markdown)은 읽지 않는다
#   description.txt          앱 설명. notes/<버전>.txt  판마다의 새 소식
#   AltStore는 글을 평문으로 그리고 SideStore는 Markdown으로 그린다. 둘에서 같게 보이도록 Markdown 기호 없이
#   대문자 머리(NEW·IMPROVED·FIXED)와 「• 」 글머리만 쓴다
# 그림 주소는 그 판의 태그에 고정한 raw.githubusercontent.com 주소다(?v= 꼬리를 손으로 올리지 않는다). 크기는 PNG 머리에서 읽는다
# 권한은 Info.plist의 NS…UsageDescription에서 만든다. 서명 없는 IPA라 entitlements는 비어 있다. 소스가 앱에 없는 권한을 내세우지 않는다
import sys,os,json,re,struct,plistlib,glob
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE=os.path.join(ROOT,'distribution','altstore')
def read(full):
    with open(full,encoding='utf-8') as f:return f.read()
META=json.loads(read(os.path.join(BASE,'meta.json')))
IPA=re.compile(r'^noriori-(\d+\.\d+\.\d+)-b(\d+)\.ipa$')
PRIVACY=re.compile(r'NS\w+UsageDescription')
# 요즘 iPhone 세로 화면(9:19.5). 1206×2622(0.4600)·1290×2796(0.4614)·1320×2868(0.4603). AltStore는 이 비율이면 모서리를 둥글린다
SHOT_RATIO=(0.45,0.47)
# 두 앱이 받는 앱 갈래 (AltStore 소스 형식)
CATEGORIES={'developer','entertainment','games','lifestyle','other','photo-video','social','utilities'}

class SourceError(SystemExit):pass

def fail(msg):raise SourceError(msg)
def path(rel):
    full=os.path.join(ROOT,rel)
    if not os.path.isfile(full):fail(f'파일이 없습니다: {rel}')
    return full
def text(rel):return read(path(rel)).strip()
def png_size(rel):
    with open(path(rel),'rb') as f:head=f.read(24)
    if head[:8]!=b'\x89PNG\r\n\x1a\n' or head[12:16]!=b'IHDR':fail(f'PNG가 아닙니다: {rel}')
    return struct.unpack('>II',head[16:24])
def version_key(v):return tuple(int(x) for x in v.split('.'))
def tag_version(tag):
    m=re.fullmatch(r'v(\d+\.\d+\.\d+)',tag)
    if not m:fail(f'태그 꼴이 v1.2.3이 아닙니다: {tag}')
    return m.group(1)

def notes(version):
    rel=f'distribution/altstore/notes/{version}.txt'
    if not os.path.isfile(os.path.join(ROOT,rel)):fail(f'{version}의 영어 노트가 없습니다: {rel}')
    return text(rel)

def repo():
    # 워크플로에서는 GITHUB_REPOSITORY다. 로컬에서는 소스 주소에서 읽는다
    env=os.environ.get('GITHUB_REPOSITORY')
    if env:return env
    m=re.match(r'https://github\.com/([^/]+/[^/]+)/',META['sourceURL'])
    if not m:fail('sourceURL에서 저장소를 읽지 못했습니다')
    return m.group(1)
def asset_url(rel,version):
    path(rel)
    return f'https://raw.githubusercontent.com/{repo()}/v{version}/{rel}'

def screenshots(version):
    out=[]
    for rel in META['app']['screenshots']['iphone']:
        w,h=png_size(rel)
        if not (h>w and SHOT_RATIO[0]<=w/h<=SHOT_RATIO[1]):fail(f'요즘 iPhone 세로(9:19.5) 화면이 아닙니다: {rel} {w}×{h}')
        out.append(dict(imageURL=asset_url(rel,version),width=w,height=h))
    if not out:fail('스크린숏이 없습니다')
    return dict(iphone=out)

def permissions():
    # 서명 파일이 생기면 IPA에 entitlements가 들어간다. 소스의 목록을 일부러 고치기 전에는 멈춘다(SideStore v2 검증이 설치를 막는다)
    ios=os.path.join(ROOT,'apps','noriori','ios')
    found=glob.glob(os.path.join(ios,'**','*.entitlements'),recursive=True)
    if found:fail(f'entitlements 파일이 생겼습니다. 소스의 appPermissions.entitlements를 고쳐야 합니다: {[os.path.relpath(f,ROOT) for f in found]}')
    for pbx in glob.glob(os.path.join(ios,'*.xcodeproj','project.pbxproj')):
        if 'CODE_SIGN_ENTITLEMENTS' in read(pbx):fail(f'CODE_SIGN_ENTITLEMENTS가 생겼습니다: {os.path.relpath(pbx,ROOT)}')
    with open(path(META['app']['infoPlist']),'rb') as f:plist=plistlib.load(f)
    privacy={k:v for k,v in sorted(plist.items()) if PRIVACY.fullmatch(k)}
    for k,v in privacy.items():
        if not isinstance(v,str) or not v.strip() or '$(' in v:fail(f'{k}의 설명이 비었거나 빌드 변수입니다')
    return dict(entitlements=[],privacy=privacy)

def static_checks(version):
    # 태그 전에 빌드 없이 볼 수 있는 것: 그 판의 노트, 설명, 그림 크기, 권한
    notes(version);text(META['app']['description'])
    screenshots(version)
    w,h=png_size(META['header'])
    if abs(w/h-1.5)>0.01:fail(f'머리 그림은 3:2여야 합니다: {w}×{h}')
    w,h=png_size(META['icon']);png_size(META['app']['icon'])
    if w!=h:fail(f'아이콘이 정사각형이 아닙니다: {w}×{h}')
    permissions()

def as_public(r):
    """초안 r이 공개된 뒤의 모습. GitHub은 초안의 쪽과 파일에 임시 주소(untagged-…)를 주고 published_at을 비워 둔다"""
    base=f"https://github.com/{repo()}/releases";tag=r['tag_name']
    assets=[dict(a,browser_download_url=f"{base}/download/{tag}/{a['name']}") for a in r.get('assets',[])]
    return dict(r,draft=False,html_url=f'{base}/tag/{tag}',published_at=r.get('published_at') or r.get('created_at') or '',assets=assets)
def publishing(releases,tag):
    """태그 tag의 초안을 공개된 것으로 바꾼 목록. 그 판의 IPA가 꼭 하나 있어야 한다(목록이 늦거나 IPA를 안 올렸으면 새 판이 빠진 소스가 나간다)"""
    out=[as_public(r) if r.get('draft') and r.get('tag_name')==tag else r for r in releases]
    n=sum(v['version']==tag_version(tag) for v in versions([r for r in out if r.get('tag_name')==tag]))
    if n!=1:fail(f'{tag} 릴리스의 IPA가 하나여야 하는데 {n}개입니다')
    return out
def versions(releases,pre=False):
    # 소스에는 정식 릴리스만 넣는다. 빌드 번호 검사(--check-build)는 시험판(pre-release) IPA도 센다
    o=[]
    for r in releases:
        if r.get('draft') or (r.get('prerelease') and not pre):continue
        for a in r.get('assets',[]):
            m=IPA.match(a['name'])
            if not m:continue
            # IPA를 다시 올리면 그 시각이 날짜다
            v=dict(version=m.group(1),buildVersion=m.group(2),marketingVersion=m.group(1),
                   date=max(r['published_at'],a.get('updated_at') or ''),
                   downloadURL=a['browser_download_url'],size=a['size'],minOSVersion=META['app']['minOSVersion'],
                   release=r.get('html_url'))
            # GitHub이 자산마다 주는 digest(sha256:<hex>). SideStore는 받은 IPA를 이 값으로 확인한다
            digest=a.get('digest') or ''
            if digest.startswith('sha256:'):v['sha256']=digest.split(':',1)[1].lower()
            o.append(v)
    # 최신이 앞이다
    return sorted(o,key=lambda v:(version_key(v['version']),int(v['buildVersion'])),reverse=True)

def source(releases):
    found=versions(releases)
    if not found:fail('IPA가 붙은 릴리스가 없습니다')
    latest=found[0]['version']
    meta=META['app']
    vs=[]
    for v in found:
        page=v.pop('release')
        vs.append(dict(v,localizedDescription=notes(v['version'])))
        if v['version']==latest:release_page=page
    icon=asset_url(meta['icon'],latest)
    app=dict(name=meta['name'],bundleIdentifier=meta['bundleIdentifier'],developerName=meta['developerName'],
             subtitle=meta['subtitle'],localizedDescription=text(meta['description']),iconURL=icon,
             tintColor=meta['tintColor'],category=meta['category'],screenshots=screenshots(latest),
             appPermissions=permissions(),versions=vs)
    header=asset_url(META['header'],latest)
    # 새 판 소식 하나. 알림(notify)은 보내지 않는다: 켜면 구독자 모두에게 푸시가 간다
    news=[dict(identifier=f'release-{latest}',title=f"{meta['name']} {latest}",caption=vs[0]['localizedDescription'].split('\n',1)[0],
               date=vs[0]['date'],tintColor=META['tintColor'],imageURL=header,appID=meta['bundleIdentifier'],
               url=release_page or f'https://github.com/{repo()}/releases/tag/v{latest}',notify=False)]
    return dict(name=META['name'],identifier=META['identifier'],sourceURL=META['sourceURL'],subtitle=META['subtitle'],
                description=META['description'],website=META['website'],iconURL=asset_url(META['icon'],latest),
                headerURL=header,tintColor=META['tintColor'],featuredApps=META['featuredApps'],apps=[app],news=news)

# ---- 두 앱의 형식 점검 (AltStore 소스 형식 문서와 SideStore의 Source·StoreApp·AppVersion·AppScreenshot·AppPermission 해석기)
HANGUL=re.compile(r'[\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]')
# 평문으로 그리는 AltStore에서 기호가 그대로 보이는 Markdown. 줄 머리의 #·*·-·「1.」, 굵게(**), 인라인 코드(`), 밑줄 기울임(_말_)
MARKDOWN=re.compile(r'^\s*(#|[*-]\s|\d+\.\s)|\*\*|`|(^|\s)_\S',re.M)
ISO=re.compile(r'^\d{4}-\d{2}-\d{2}(T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:?\d{2}))?$')
HEX=re.compile(r'^#[0-9A-Fa-f]{6}$')
def validate(src):
    errs=[]
    def need(obj,key,kind,where):
        if not isinstance(obj.get(key),kind):errs.append(f'{where}.{key}: {kind.__name__ if isinstance(kind,type) else kind} 아님')
        return obj.get(key)
    def url(u,where):
        if not (isinstance(u,str) and u.startswith('https://')):errs.append(f'{where}: https 주소 아님')
    def plain(s,where):
        if isinstance(s,str) and MARKDOWN.search(s):errs.append(f'{where}: Markdown 기호 {MARKDOWN.search(s).group(0)!r}')
    for k in ('name','identifier','sourceURL','subtitle','description','website','iconURL','headerURL','tintColor'):need(src,k,str,'source')
    for k in ('sourceURL','website','iconURL','headerURL'):url(src.get(k),f'source.{k}')
    if not HEX.match(src.get('tintColor') or ''):errs.append('source.tintColor')
    plain(src.get('description'),'source.description')
    apps=need(src,'apps',list,'source') or []
    ids={a.get('bundleIdentifier') for a in apps}
    featured=need(src,'featuredApps',list,'source') or []
    if not featured or len(featured)>5 or not set(featured)<=ids:errs.append('source.featuredApps: 1~5개, 소스의 앱이어야 함')
    if len(apps)!=1:errs.append('source.apps: 앱 하나')
    for a in apps:
        w=f"app[{a.get('bundleIdentifier')}]"
        for k in ('name','bundleIdentifier','developerName','subtitle','localizedDescription','iconURL','tintColor','category'):need(a,k,str,w)
        url(a.get('iconURL'),f'{w}.iconURL');plain(a.get('localizedDescription'),f'{w}.localizedDescription')
        if a.get('category') not in CATEGORIES:errs.append(f'{w}.category')
        if not HEX.match(a.get('tintColor') or ''):errs.append(f'{w}.tintColor')
        if 'screenshotURLs' in a:errs.append(f'{w}: 옛 screenshotURLs는 SideStore가 9:16 틀에 넣는다')
        shots=(need(a,'screenshots',dict,w) or {}).get('iphone')
        if not isinstance(shots,list) or not shots:errs.append(f'{w}.screenshots.iphone')
        for i,s in enumerate(shots or []):
            url(s.get('imageURL'),f'{w}.screenshots.iphone[{i}]')
            # SideStore는 크기를 Int16으로 읽는다
            if not all(isinstance(s.get(k),int) and 0<s[k]<=32767 for k in ('width','height')):errs.append(f'{w}.screenshots.iphone[{i}] 크기')
        perm=need(a,'appPermissions',dict,w) or {}
        if not isinstance(perm.get('entitlements'),list):errs.append(f'{w}.appPermissions.entitlements')
        priv=perm.get('privacy')
        if not isinstance(priv,dict) or not all(PRIVACY.fullmatch(k) and isinstance(v,str) and v for k,v in priv.items()):errs.append(f'{w}.appPermissions.privacy')
        vs=need(a,'versions',list,w) or []
        if not vs:errs.append(f'{w}.versions 비었음')
        if [version_key(v.get('version','0.0.0')) for v in vs]!=sorted((version_key(v.get('version','0.0.0')) for v in vs),reverse=True):errs.append(f'{w}.versions: 최신이 앞이 아님')
        for v in vs:
            vw=f"{w}.versions[{v.get('version')}]"
            for k in ('version','buildVersion','date','localizedDescription','downloadURL','minOSVersion'):need(v,k,str,vw)
            if not (isinstance(v.get('size'),int) and v['size']>=0):errs.append(f'{vw}.size')
            if not ISO.match(v.get('date') or ''):errs.append(f'{vw}.date')
            if not re.fullmatch(r'\d+',v.get('buildVersion') or ''):errs.append(f'{vw}.buildVersion')
            if 'sha256' in v and not re.fullmatch(r'[0-9a-f]{64}',v['sha256']):errs.append(f'{vw}.sha256')
            url(v.get('downloadURL'),f'{vw}.downloadURL');plain(v.get('localizedDescription'),f'{vw}.localizedDescription')
    for i,n in enumerate(src.get('news') or []):
        nw=f'news[{i}]'
        for k in ('identifier','title','caption','date','tintColor','appID'):need(n,k,str,nw)
        if n.get('appID') not in ids:errs.append(f'{nw}.appID')
        if n.get('notify') is not False:errs.append(f'{nw}.notify: 푸시를 보내지 않는다')
        if not ISO.match(n.get('date') or ''):errs.append(f'{nw}.date')
    # 글은 영어만이다
    dumped=json.dumps(src,ensure_ascii=False)
    if HANGUL.search(dumped):errs.append(f'한글이 있음: …{dumped[max(0,HANGUL.search(dumped).start()-30):HANGUL.search(dumped).start()+10]}…')
    if errs:fail('AltStore 소스 형식 오류:\n  '+'\n  '.join(errs))
    return src

def load(path_):
    rel=json.loads(read(path_))
    # --slurp는 쪽마다 배열 하나를 담은 배열을 준다
    return [r for page in rel for r in page] if rel and isinstance(rel[0],list) else rel

def pubspec():
    m=re.search(r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)',read(os.path.join(ROOT,'apps','noriori','pubspec.yaml')),re.M)
    return m.group(1),m.group(2)

def sample_releases():
    # 릴리스 목록 없이 자체 점검할 때 쓰는 가짜 목록: 노트가 있는 모든 판과 지금 pubspec 판
    version,build=pubspec()
    have=sorted({os.path.basename(p)[:-4] for p in glob.glob(os.path.join(BASE,'notes','*.txt'))}|{version},key=version_key)
    out=[]
    for i,v in enumerate(have):
        b=int(build)-(len(have)-1-i)
        out.append(dict(tag_name=f'v{v}',draft=False,prerelease=False,published_at=f'2026-12-{18+min(i,9):02d}T00:00:00Z',
                        html_url=f'https://github.com/{repo()}/releases/tag/v{v}',
                        assets=[dict(name=f'noriori-{v}-b{b}.ipa',size=1,updated_at=None,digest='sha256:'+'0'*64,
                                     browser_download_url=f'https://github.com/{repo()}/releases/download/v{v}/noriori-{v}-b{b}.ipa')]))
    return out

if __name__=='__main__':
    args=sys.argv[1:]
    if args and args[0]=='--check-build':
        build,tag=int(args[1]),args[2]
        static_checks(tag_version(tag))
        prev=[int(v['buildVersion']) for v in versions([r for r in load(args[3]) if r.get('tag_name')!=tag],pre=True)]
        if prev and build<=max(prev):fail(f'빌드 번호 {build}가 앞선 IPA의 {max(prev)}보다 크지 않습니다')
        print('빌드 번호',build,'앞선 최대',max(prev) if prev else None,'· 노트·그림·권한 확인');sys.exit(0)
    if args and args[0]=='--check':
        static_checks(pubspec()[0])
        releases=load(args[1]) if len(args)>1 else sample_releases()
        out=validate(source(releases))
        app=out['apps'][0]
        print('AltStore 소스 점검 통과',[v['version'] for v in app['versions']],
              '스크린숏',[f"{s['width']}x{s['height']}" for s in app['screenshots']['iphone']],
              '권한',list(app['appPermissions']['privacy']));sys.exit(0)
    tag=None
    if args and args[0]=='--tag':tag,args=args[1],args[2:]
    releases=load(args[0])
    out=validate(source(publishing(releases,tag) if tag else releases))
    with open(args[1],'w',encoding='utf-8') as f:json.dump(out,f,ensure_ascii=False,indent=1)
    print('AltStore 소스',[v['version'] for v in out['apps'][0]['versions']])
