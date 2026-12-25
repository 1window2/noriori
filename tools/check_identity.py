# -*- coding: utf-8 -*-
# 커밋과 주석 태그의 신원이 가명 하나인지 본다. 다른 이름이나 주소가 하나라도 있으면 멈춘다. Data 워크플로와 tools/ci_local.sh가 함께 쓴다
#   python3 -I tools/check_identity.py [저장소 폴더]
# GitHub 웹에서 병합하면 GitHub 서버가 커밋을 만든다(커미터 noreply@github.com, 작성자는 계정의 표시 이름과 기본 메일). 의도된 것이라 뺀다.
# 직접 만든 병합 커밋은 여느 커밋처럼 본다. 남의 신원이 로그에 다시 찍히지 않게 값은 적지 않고 커밋 해시만 알린다
import os,subprocess,sys
NAME='1window2';MAIL='162031103+1window2@users.noreply.github.com';WEB='noreply@github.com'
# 올리는 것만 본다: 갈래·태그와 지금 커밋. stash처럼 이 기기에만 남는 ref는 뺀다
REFS=('HEAD','--branches','--remotes','--tags')
def git(root,*a):return subprocess.run(('git','-C',root)+a,check=True,stdout=subprocess.PIPE).stdout.decode('utf-8','replace')
def problems(root):
    """가명이 아닌 신원이 든 커밋·태그의 [(종류, 짧은 해시나 태그 이름, 어느 칸)]"""
    out=[]
    for l in git(root,'log',*REFS,'--format=%h%x00%an%x00%ae%x00%cn%x00%ce').splitlines():
        h,an,ae,cn,ce=l.split('\0')
        if ce==WEB:continue
        bad=[k for k,v,w in (('작성자 이름',an,NAME),('작성자 주소',ae,MAIL),('커미터 이름',cn,NAME),('커미터 주소',ce,MAIL)) if v!=w]
        if bad:out.append(('커밋',h,bad))
    for l in git(root,'for-each-ref','refs/tags','--format=%(refname:short)%00%(taggername)%00%(taggeremail)').splitlines():
        t,tn,te=l.split('\0')
        if te and te!=f'<{WEB}>' and (tn,te)!=(NAME,f'<{MAIL}>'):out.append(('태그',t,['태그를 만든 사람']))
    return out
def main(a):
    bad=problems(a[0] if a else os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    for k,h,v in bad[:20]:print(k,h,'·'.join(v))
    print(f'가명이 아닌 신원 {len(bad)}개');return 1 if bad else 0
if __name__=='__main__':sys.exit(main(sys.argv[1:]))
