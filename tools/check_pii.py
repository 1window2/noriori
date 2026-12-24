# -*- coding: utf-8 -*-
# 개인을 가리킬 수 있는 글(개인 경로, 비밀 키, 개인 메일 주소)이 추적하는 파일과 커밋·태그 글에 없는지 본다. Data 워크플로와 tools/ci_local.sh가 함께 쓴다
#   python3 -I tools/check_pii.py [저장소 폴더]
# 무늬는 여기 한 곳에만 둔다(보정 행의 근거 글을 보는 check_override_keys.py도 PATHS를 쓴다). 걸린 글은 로그에 다시 찍지 않고 자리와 갈래만 알린다
import os,re,subprocess,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from check_identity import REFS
# 개인 경로: 홈·외장 볼륨·임시 폴더의 절대 경로와 file:// 주소. 앞 글자가 경로나 URL의 일부(웹 주소 안의 home 폴더 등)면 아니다
PATHS=r'/Users/[A-Za-z]|(?<![A-Za-z0-9._/~-])/(?:Volumes|home|private/tmp|var/folders)/[^/ "]|file:///?(?:Users|Volumes|home|private|var)/'
KINDS=(('개인 경로',re.compile(PATHS)),
       ('비밀 키',re.compile(r'BEGIN [A-Z ]*PRIVATE KEY')),
       ('개인 메일 주소',re.compile(r'@(?:gmail|googlemail|icloud|me|mac|naver|daum|hanmail|kakao|nate|outlook|hotmail|live|yahoo|proton|protonmail|privaterelay\.appleid)\.(?:com|net|me|co\.jp|co\.kr|ne\.jp)(?![A-Za-z0-9-])',re.I)))
def git(root,*a):return subprocess.run(('git','-C',root)+a,check=True,stdout=subprocess.PIPE).stdout
def hits(text):
    """글에 걸리는 [(줄 번호, 갈래)]"""
    out=[]
    for k,p in KINDS:
        last=0;n=1
        for m in p.finditer(text):
            n+=text.count('\n',last,m.start());last=m.start();out.append((n,k))
    return sorted(set(out))
def problems(root):
    out=[]
    for f in git(root,'ls-files','-z').decode('utf-8').split('\0'):
        p=os.path.join(root,f)
        if not f or os.path.islink(p) or not os.path.isfile(p):continue
        with open(p,'rb') as h:b=h.read()
        out+=[(f,0,k+'(파일 이름)') for _,k in hits(f)]
        if b'\0' not in b[:8000]:out+=[(f,n,k) for n,k in hits(b.decode('utf-8','replace'))]
    for l in git(root,'log',*REFS,'--format=%h%x00%B%x01').decode('utf-8','replace').split('\x01'):
        h,_,body=l.strip('\n').partition('\0')
        out+=[('커밋 글 '+h,n,k) for n,k in hits(body)]
    for l in git(root,'for-each-ref','refs/tags','--format=%(refname:short)%00%(contents)%01').decode('utf-8','replace').split('\x01'):
        t,_,body=l.strip('\n').partition('\0')
        out+=[('태그 글 '+t,n,k) for n,k in hits(body)]
    return out
def main(a):
    bad=problems(a[0] if a else os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    for f,n,k in bad[:40]:print(f'{f}:{n} {k}')
    print(f'개인 정보 무늬 {len(bad)}건');return 1 if bad else 0
if __name__=='__main__':sys.exit(main(sys.argv[1:]))
