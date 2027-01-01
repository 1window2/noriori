# -*- coding: utf-8 -*-
# 앱은 같은 판이면 받아 둔 팩을 그대로 쓴다. 내용이 바뀌었는데 판 번호(data/overrides/as_of.json의 edition)가 그대로인 팩을 막는다
#   python3 -I tools/check_edition.py                 앱 자산으로 옮기기 전(tools/sync_pack.sh): build/의 파일이 build/manifest.json과 맞는지, 앱 자산에 있던 팩과 견줘 내용만 바뀌지 않았는지
#   python3 -I tools/check_edition.py --since <태그>   릴리스 전(Release 워크플로): 그 태그 뒤 데이터나 팩을 만드는 도구가 바뀌었는데 판이 그대로가 아닌지
import json,os,subprocess,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from common import file_sha256
from gen_stamp import closure
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# 팩을 만드는 도구와 그 도구가 불러오는 모듈(손으로 적은 목록은 새 모듈을 놓친다). service_ends의 명령줄만 부르는 감사 둘은 팩에 닿지 않는다
MAKERS=('compile.py','gen_tiles.py','gen_glyphs.py');AUDIT=('audit_services.py','service_limits.py')
# 보정 행의 근거 글(provenance)은 컴파일이 읽지 않아 팩에 들어가지 않는다
DATA=('data/source','data/overrides','data/sources.json','data/base',':!data/overrides/as_of.json',':!data/overrides/provenance')
def pack_tools():return ['tools/'+f for f in closure(MAKERS) if f not in AUDIT]
def unlike(build,manifest):
    """매니페스트에 적힌 크기·해시와 다르거나 없는 build/ 파일. 배포판 master.sqlite의 원본은 pack-master.sqlite다"""
    out=[]
    for f,x in sorted(manifest['files'].items()):
        p=os.path.join(build,'pack-master.sqlite' if f=='master.sqlite' else f)
        if not os.path.exists(p) or os.path.getsize(p)!=x['size'] or file_sha256(p)!=x['sha256']:out.append(f)
    return out
def before_sync(root):
    new=json.load(open(os.path.join(root,'build','manifest.json'),encoding='utf-8'));bad=unlike(os.path.join(root,'build'),new)
    if bad:return f'build/의 파일이 build/manifest.json과 다릅니다: {bad[:5]}. 컴파일만 다시 돌렸거나 타일 단계를 건너뛴 build/입니다. bash tools/all.sh를 다시 돌리세요'
    p=os.path.join(root,'apps','noriori','assets','pack','manifest.json')
    if os.path.exists(p):
        old=json.load(open(p,encoding='utf-8'))
        if old['edition']==new['edition'] and old['files']!=new['files']:return '내용이 바뀌었는데 판이 그대로입니다. data/overrides/as_of.json의 edition을 올리세요'
def since(root,tag):
    git=lambda *a:subprocess.run(('git','-C',root)+a,check=True,stdout=subprocess.PIPE).stdout.decode('utf-8')
    changed=git('diff','--name-only',tag,'HEAD','--',*DATA[:4],*pack_tools(),*DATA[4:]).splitlines()
    # 타일을 굽는 tippecanoe의 판이 바뀌면 같은 입력에서도 타일의 바이트가 달라진다. 잠금 파일의 다른 줄(받은 원자료의 해시)은 팩에 닿지 않는다
    def tiler(rev):
        if not git('ls-tree','--name-only',rev,'--','data/sources.lock'):return None
        return json.loads(git('show',f'{rev}:data/sources.lock')).get('tools',{}).get('tippecanoe')
    a,b=tiler(tag),tiler('HEAD')
    if a!=b:changed.append(f'data/sources.lock(tippecanoe {a} → {b})')
    if not changed:return None
    ed=lambda rev:json.loads(git('show',f'{rev}:data/overrides/as_of.json'))['edition']
    if ed(tag)==ed('HEAD'):return f'{tag} 뒤 데이터나 팩을 만드는 도구가 바뀌었는데 판이 {ed(tag)} 그대로입니다: {changed[:8]}'
if __name__=='__main__':
    a=sys.argv[1:]
    if a and (a[0]!='--since' or len(a)!=2):sys.exit('쓰는 법: check_edition.py [--since <태그>]')
    sys.exit(since(ROOT,a[1]) if a else before_sync(ROOT))
