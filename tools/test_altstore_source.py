# -*- coding: utf-8 -*-
# tools/altstore_source.py 단위 시험. 만든 소스가 AltStore·SideStore 형식에 맞는가와 실패 조건마다 걸리는지 본다.
#   python3 -I tools/test_altstore_source.py      (tools/all.sh가 부른다)
import os,sys,copy,struct,tempfile,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import altstore_source as A

def built():return A.source(A.sample_releases())

class Source(unittest.TestCase):
    def test_sample_is_valid(self):
        src=A.validate(built())
        app=src['apps'][0]
        version,build=A.pubspec()
        self.assertEqual(app['versions'][0]['version'],version)
        self.assertEqual(app['versions'][0]['buildVersion'],build)
        self.assertEqual(app['versions'][0]['marketingVersion'],version)
        # 판마다 영어 노트 파일 그대로다
        for v in app['versions']:self.assertEqual(v['localizedDescription'],A.notes(v['version']))
        self.assertEqual(src['featuredApps'],[app['bundleIdentifier']])
        self.assertNotIn('screenshotURLs',app)
        self.assertEqual(src['news'][0]['notify'],False)
        self.assertEqual(src['news'][0]['caption'],A.notes(version).split('\n')[0])

    def test_urls_pinned_to_latest_tag(self):
        src=built();version=src['apps'][0]['versions'][0]['version']
        urls=[src['iconURL'],src['headerURL'],src['apps'][0]['iconURL'],src['news'][0]['imageURL']]+[s['imageURL'] for s in src['apps'][0]['screenshots']['iphone']]
        for u in urls:
            self.assertTrue(u.startswith(f'https://raw.githubusercontent.com/{A.repo()}/v{version}/distribution/altstore/'),u)
            self.assertNotIn('?',u)

    def test_screenshot_sizes_from_png(self):
        for s,rel in zip(built()['apps'][0]['screenshots']['iphone'],A.META['app']['screenshots']['iphone']):
            self.assertEqual((s['width'],s['height']),A.png_size(rel))
            self.assertTrue(0.45<=s['width']/s['height']<=0.47)

    def test_permissions_from_info_plist(self):
        perm=built()['apps'][0]['appPermissions']
        self.assertEqual(perm['entitlements'],[])
        self.assertEqual(list(perm['privacy']),['NSLocationWhenInUseUsageDescription'])

    def test_sha256_only_from_digest(self):
        rel=A.sample_releases()
        rel[-1]['assets'][0]['digest']=None
        vs=A.versions(rel)
        self.assertNotIn('sha256',vs[0])
        self.assertEqual(vs[1]['sha256'],'0'*64)

    def test_drafts_and_prereleases_left_out(self):
        rel=A.sample_releases()
        rel[-1]['prerelease']=True;rel[-2]['draft']=True
        got=[v['version'] for v in A.versions(rel)]
        self.assertNotIn(rel[-1]['tag_name'][1:],got);self.assertNotIn(rel[-2]['tag_name'][1:],got)
        # 빌드 번호 검사는 시험판 IPA도 센다
        self.assertIn(rel[-1]['tag_name'][1:],[v['version'] for v in A.versions(rel,pre=True)])

class Publishing(unittest.TestCase):
    """워크플로는 초안에 IPA와 소스를 다 올린 뒤에 공개한다. 그때의 목록에서 새 판은 초안이다"""
    def drafted(self):
        rel=A.sample_releases();r=rel[-1];tag=r['tag_name'];a=r['assets'][0]
        r.update(draft=True,published_at=None,created_at='2027-01-01T00:00:00Z',html_url=f'https://github.com/{A.repo()}/releases/tag/untagged-0123abcd')
        a.update(updated_at='2027-01-01T01:00:00Z',browser_download_url=f"https://github.com/{A.repo()}/releases/download/untagged-0123abcd/{a['name']}")
        return rel,tag
    def test_draft_of_the_tag_reads_as_public(self):
        rel,tag=self.drafted();src=A.validate(A.source(A.publishing(rel,tag)));v=src['apps'][0]['versions'][0]
        self.assertEqual('v'+v['version'],tag);self.assertEqual(v['date'],'2027-01-01T01:00:00Z')
        self.assertEqual(v['downloadURL'],f"https://github.com/{A.repo()}/releases/download/{tag}/noriori-{v['version']}-b{v['buildVersion']}.ipa")
        self.assertEqual(src['news'][0]['url'],f'https://github.com/{A.repo()}/releases/tag/{tag}')
        self.assertNotIn('untagged',str(src))
    def test_other_drafts_stay_out(self):
        rel,tag=self.drafted();rel[-2]['draft']=True
        self.assertNotIn(rel[-2]['tag_name'][1:],[v['version'] for v in A.versions(A.publishing(rel,tag))])
        self.assertNotIn(tag[1:],[v['version'] for v in A.versions(rel)])
    def test_published_release_is_unchanged(self):
        rel=A.sample_releases();self.assertEqual(A.publishing(rel,rel[-1]['tag_name']),rel)
    def test_missing_or_double_ipa_stops(self):
        rel,tag=self.drafted()
        for r in (rel[:-1],rel+[rel[-1]],rel[:-1]+[dict(rel[-1],assets=[])]):
            with self.assertRaises(SystemExit) as e:A.publishing(r,tag)
            self.assertIn(tag,str(e.exception.code))

class Failures(unittest.TestCase):
    def fails(self,src,word):
        with self.assertRaises(SystemExit) as e:A.validate(src)
        self.assertIn(word,str(e.exception.code))

    def test_missing_notes(self):
        rel=A.sample_releases();rel.append(copy.deepcopy(rel[-1]))
        rel[-1]['assets'][0]['name']='noriori-9.9.9-b999.ipa'
        with self.assertRaises(SystemExit) as e:A.source(rel)
        self.assertIn('9.9.9',str(e.exception.code))
        with self.assertRaises(SystemExit):A.static_checks('9.9.9')

    def test_markdown_and_hangul(self):
        for bad,word in [('## New','Markdown'),('* item','Markdown'),('- item','Markdown'),('Use `code`','Markdown'),('**bold**','Markdown'),('1. first','Markdown'),('새 기능','한글')]:
            src=built();src['apps'][0]['versions'][0]['localizedDescription']=bad
            self.fails(src,word)
        # 「• 」 글머리와 대문자 머리, 따옴표·하이픈 낱말은 괜찮다
        src=built();src['apps'][0]['versions'][0]['localizedDescription']='NEW\n\nSub Head\n• Shonan-Shinjuku Line "Show on map"'
        A.validate(src)

    def test_schema_breaks(self):
        cases=[
            (lambda s:s['apps'][0].update(screenshotURLs=['https://x/y.png']),'screenshotURLs'),
            (lambda s:s['apps'][0]['screenshots']['iphone'][0].update(width='1206'),'크기'),
            (lambda s:s['apps'][0]['screenshots']['iphone'][0].update(height=40000),'크기'),
            (lambda s:s['apps'][0].update(category='travel'),'category'),
            (lambda s:s['apps'][0]['versions'][0].update(sha256='sha256:abc'),'sha256'),
            (lambda s:s['apps'][0]['versions'][0].update(size='1'),'size'),
            (lambda s:s['apps'][0]['versions'][0].update(date='yesterday'),'date'),
            (lambda s:s['apps'][0]['versions'].reverse(),'최신'),
            (lambda s:s['apps'][0]['appPermissions']['privacy'].update(Location='x'),'privacy'),
            (lambda s:s['news'][0].update(notify=True),'notify'),
            (lambda s:s.update(featuredApps=['other.app']),'featuredApps'),
            (lambda s:s.update(iconURL='http://x/icon.png'),'iconURL'),
        ]
        for edit,word in cases:
            src=built();edit(src);self.fails(src,word)

    def test_png_checks(self):
        with tempfile.TemporaryDirectory(dir=A.ROOT) as d:
            def png(name,w,h):
                p=os.path.join(d,name)
                with open(p,'wb') as f:f.write(b'\x89PNG\r\n\x1a\n'+struct.pack('>I',13)+b'IHDR'+struct.pack('>II',w,h)+b'\x08\x06\x00\x00\x00')
                return os.path.relpath(p,A.ROOT)
            self.assertEqual(A.png_size(png('a.png',1290,2796)),(1290,2796))
            old=A.META['app']['screenshots']['iphone']
            try:
                for w,h in [(750,1334),(2622,1206),(1206,2000)]:
                    A.META['app']['screenshots']['iphone']=[png('s.png',w,h)]
                    with self.assertRaises(SystemExit):A.screenshots('1.0.0')
                A.META['app']['screenshots']['iphone']=[png('s.png',1320,2868)]
                self.assertEqual(A.screenshots('1.0.0')['iphone'][0]['width'],1320)
            finally:A.META['app']['screenshots']['iphone']=old
            with open(os.path.join(d,'x.png'),'wb') as f:f.write(b'GIF89a'+b'\0'*20)
            with self.assertRaises(SystemExit):A.png_size(os.path.relpath(os.path.join(d,'x.png'),A.ROOT))

    def test_tag_and_repo(self):
        self.assertEqual(A.tag_version('v1.0.4'),'1.0.4')
        with self.assertRaises(SystemExit):A.tag_version('1.0.4')
        env=os.environ.pop('GITHUB_REPOSITORY',None)
        try:self.assertEqual(A.repo(),'1window2/noriori')
        finally:
            if env is not None:os.environ['GITHUB_REPOSITORY']=env

if __name__=='__main__':
    unittest.main(verbosity=1)
