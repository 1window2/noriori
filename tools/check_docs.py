# -*- coding: utf-8 -*-
# 문서가 낡지 않았는가 (ARCHITECTURE §4.4).
#   1. 저장소의 Markdown이 가리키는 파일과 제목(#닻)이 있는가. 있는지는 git이 추적하는가로 본다: 이 기기에만 있는 파일을 가리키면 다른 사람에게는 깨진 링크다
#   2. docs/TODO.md에 적은 남은 지적의 수(전체·현행·옛)가 docs/research/audit9-open.csv의 행 수와 같은가
# 코드로 적은 글(`…`, ``` 토막)은 링크가 아니다. 바깥 주소는 보지 않는다(네트워크를 쓰지 않는다)
# 환승 기준판(tools/dev/regression/transfer_baseline.json)의 판이 지금 판과 다르면 알리기만 한다
#   python3 -I tools/check_docs.py      (tools/ci_local.sh의 docs 단계)
import csv,html,json,os,posixpath,re,subprocess,sys,unicodedata,urllib.parse
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TODO,OPEN='docs/TODO.md','docs/research/audit9-open.csv'
INLINE=re.compile(r'\]\(\s*<?((?:[^\s()<>]|\([^\s()]*\))+)>?(?:\s+"[^"]*")?\s*\)')
OTHER=(re.compile(r'<(?:img|a|source)\b[^>]*?\b(?:src|href|srcset)="([^"\s]+)"'),re.compile(r'^\s{0,3}\[[^\]^]+\]:\s*<?(\S+?)>?(?:\s|$)'))
COUNT=re.compile(r'audit9-open\.csv[`)]*\s*([\d,]+)행\(현행 ([\d,]+)·옛 ([\d,]+)')
def plain(text):
    """줄 수는 그대로 두고 코드 토막과 코드 글을 지운 것"""
    out=[];fence=None
    for line in text.split('\n'):
        m=re.match(r'\s*(`{3,}|~{3,})',line)
        if fence:
            if m and m.group(1)[0]==fence[0] and len(m.group(1))>=len(fence):fence=None
            out.append('');continue
        if m:fence=m.group(1);out.append('');continue
        out.append(re.sub(r'(`+)(?!`).*?(?<!`)\1(?!`)','',line))
    return out
def anchors(text):
    """GitHub가 제목에 붙이는 닻과 손으로 단 id"""
    out=set();seen={}
    fence=False
    for line in text.split('\n'):
        if re.match(r'\s*(```|~~~)',line):fence=not fence;continue
        m=None if fence else re.match(r'\s{0,3}#{1,6}\s+(.+?)\s*#*\s*$',line)
        out|=set(re.findall(r'<[a-z]+\b[^>]*?\b(?:id|name)="([^"]+)"',line))
        if not m:continue
        t=re.sub(r'!?\[([^\]]*)\]\([^)]*\)',r'\1',m.group(1));t=html.unescape(re.sub(r'<[^>]+>','',t)).replace('`','')
        # 글자·숫자·밑줄·붙임표와 결합 문자만 남기고 빈칸은 붙임표로
        s=''.join('-' if c==' ' else c for c in t.lower() if c in ' -_' or unicodedata.category(c)[0] in 'LNM')
        n=seen.get(s,0);seen[s]=n+1;out.add(s if not n else f'{s}-{n}')
    return out
def problems(root):
    """[(파일, 줄, 까닭)]"""
    tracked=set(subprocess.run(['git','-C',root,'ls-files','-z'],check=True,stdout=subprocess.PIPE).stdout.decode('utf-8').split('\0'))-{''}
    tracked={f for f in tracked if os.path.exists(os.path.join(root,f))}
    dirs={''};known={}
    for f in tracked:
        d=posixpath.dirname(f)
        while d not in dirs:dirs.add(d);d=posixpath.dirname(d)
    def read(f):
        with open(os.path.join(root,f),encoding='utf-8-sig') as o:return o.read()
    bad=[]
    for f in sorted(x for x in tracked if x.endswith('.md')):
        for i,line in enumerate(plain(read(f)),1):
            for url in INLINE.findall(line)+[u for r in OTHER for u in r.findall(line)]:
                url=html.unescape(url)
                if re.match(r'[a-zA-Z][a-zA-Z0-9+.-]*:|//',url):continue
                path,_,frag=url.partition('#');path=urllib.parse.unquote(path.split('?')[0]);frag=urllib.parse.unquote(frag)
                to=f if not path else posixpath.normpath(path[1:] if path.startswith('/') else posixpath.join(posixpath.dirname(f),path))
                if to not in tracked and to.rstrip('/') not in dirs and to!='.':bad.append((f,i,f'없는 파일 {url}'));continue
                if frag and to.endswith('.md'):
                    if to not in known:known[to]=anchors(read(to))
                    if frag.lower() not in known[to]:bad.append((f,i,f'없는 제목 {url}'))
    if OPEN in tracked:
        with open(os.path.join(root,OPEN),encoding='utf-8-sig',newline='') as o:rows=list(csv.DictReader(o))
        now=(len(rows),sum(r.get('scope')=='현행' for r in rows),sum(r.get('scope')=='옛' for r in rows))
        found=[(i,tuple(int(x.replace(',','')) for x in m.groups())) for i,line in enumerate(read(TODO).split('\n') if TODO in tracked else [],1) for m in [COUNT.search(line)] if m]
        if not found:bad.append((TODO,0,f'남은 지적의 수가 없음. 「[audit9-open.csv](…) {now[0]:,}행(현행 {now[1]}·옛 {now[2]}…」로 적을 것'))
        bad+=[(TODO,i,f'남은 지적의 수가 목록과 다름: 문서 {got}, {OPEN} {now} (전체, 현행, 옛)') for i,got in found if got!=now]
    return bad
def main():
    bad=problems(ROOT)
    for f,i,why in bad:print(f'{f}:{i}: {why}')
    try:
        base=json.load(open(os.path.join(ROOT,'tools/dev/regression/transfer_baseline.json'),encoding='utf-8')).get('판')
        now=json.load(open(os.path.join(ROOT,'data/overrides/as_of.json'),encoding='utf-8'))['edition']
        if base!=now:print(f'알림: 환승 기준판이 옛 판입니다({base}, 지금 {now})')
    except (OSError,ValueError):pass
    print('문서 오류',len(bad))
    return 1 if bad else 0
if __name__=='__main__':sys.exit(main())
