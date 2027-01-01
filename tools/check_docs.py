# -*- coding: utf-8 -*-
# 문서가 낡지 않았는가 (ARCHITECTURE §4.4).
#   1. 저장소의 Markdown이 가리키는 파일과 제목(#닻)이 있는가. 있는지는 git이 추적하는가로 본다: 이 기기에만 있는 파일을 가리키면 다른 사람에게는 깨진 링크다
#   2. docs/TODO.md에 적은 남은 지적의 수(전체·현행·옛)가 docs/research/audit9-open.csv의 행 수와 같은가
#   3. README 3개 언어와 앱 소스 설명에 적은 데이터 판과 수(노선·역·운행 계통·이름 있는 열차)가 data/overrides/as_of.json·docs/db-status.md와 같은가
# 코드로 적은 글(`…`, ``` 토막)은 링크가 아니다. 바깥 주소는 보지 않는다(네트워크를 쓰지 않는다)
# 환승 기준판(tools/dev/regression/transfer_baseline.json)의 판이 지금 판과 다르면 알리기만 한다
#   python3 -I tools/check_docs.py      (tools/ci_local.sh의 docs 단계)
import csv,html,json,os,posixpath,re,subprocess,sys,unicodedata,urllib.parse
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TODO,OPEN='docs/TODO.md','docs/research/audit9-open.csv'
INLINE=re.compile(r'\]\(\s*<?((?:[^\s()<>]|\([^\s()]*\))+)>?(?:\s+"[^"]*")?\s*\)')
OTHER=(re.compile(r'<(?:img|a|source)\b[^>]*?\b(?:src|href|srcset)="([^"\s]+)"'),re.compile(r'^\s{0,3}\[[^\]^]+\]:\s*<?(\S+?)>?(?:\s|$)'))
COUNT=re.compile(r'audit9-open\.csv[`)]*\s*([\d,]+)행\(현행 ([\d,]+)·옛 ([\d,]+)')
AS_OF,STATUS='data/overrides/as_of.json','docs/db-status.md'
# 문서의 수를 적은 꼴. 문장을 고쳐 꼴이 달라지면 「수가 없음」으로 걸리므로 여기도 함께 고친다
HEADLINE={
 'README.md':dict(노선=r'([\d,]+) lines and',역=r'lines and ([\d,]+) stations',계통=r'([\d,]+) past and present rail services',열차=r'([\d,]+) named trains'),
 'docs/README.ko.md':dict(노선=r'노선 ([\d,]+)개',역=r'역 ([\d,]+)곳',계통=r'운행 계통 ([\d,]+)개',열차=r'애칭 열차 ([\d,]+)개'),
 'docs/README.ja.md':dict(노선=r'([\d,]+)路線・[\d,]+駅',역=r'路線・([\d,]+)駅',계통=r'運行系統([\d,]+)件',열차=r'列車愛称([\d,]+)件'),
 'distribution/altstore/description.txt':dict(계통=r'([\d,]+) past and present rail services',열차=r'([\d,]+) named trains')}
TOTALS=dict(노선=r'^\| 앱에 실은 노선[^|]*\| ([\d,]+) /',역=r'^\| 노드 \|[^|]*공개 ([\d,]+)',계통=r'^\| 앱에 실은 노선[^|]*\| [\d,]+ / ([\d,]+)',열차=r'^\| 이름 있는 열차[^|]*\| ([\d,]+) /')
EDITION=re.compile(r'\d{4}-\d{2}-\d{2}\.\d+')
def headline(read,tracked):
    """README의 데이터 판과 수가 지금 판·현황 문서와 다른 곳. 현황 문서는 tools/status.py가 빌드 결과로 쓴다"""
    bad=[];num=lambda x:int(x.replace(',',''))
    edition=json.loads(read(AS_OF))['edition'];status=read(STATUS) if STATUS in tracked else '';want={}
    for k,r in TOTALS.items():
        m=re.search(r,status,re.M)
        if m:want[k]=num(m.group(1))
        else:bad.append((STATUS,0,f'{k} 수가 없음'))
    for f,rs in HEADLINE.items():
        if f not in tracked:bad.append((f,0,'없는 파일'));continue
        t=read(f);line=lambda i:t.count('\n',0,i)+1
        eds=list(EDITION.finditer(t))
        if not eds and f.endswith('.md'):bad.append((f,0,'데이터 판이 없음'))
        bad+=[(f,line(m.start()),f'데이터 판이 {m.group()}인데 지금 판은 {edition}') for m in eds if m.group()!=edition]
        for k,r in rs.items():
            ms=list(re.finditer(r,t))
            if not ms:bad.append((f,0,f'{k} 수가 없음'))
            bad+=[(f,line(m.start()),f'{k} 수가 {m.group(1)}인데 {STATUS}는 {want[k]:,}') for m in ms if k in want and num(m.group(1))!=want[k]]
    return bad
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
    if AS_OF in tracked:bad+=headline(read,tracked)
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
