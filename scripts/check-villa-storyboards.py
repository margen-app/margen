"""Static checks only. Native acceptance requires ibtool and XCTest on macOS."""
from pathlib import Path
import re
import xml.etree.ElementTree as E

root = Path(__file__).resolve().parents[1]
app = root / 'Margen'
storyboards = app / 'Storyboards'
tools = app / 'Controladores/Herramientas'
names = ['Herramientas']
project = (root / 'Margen.xcodeproj/project.pbxproj').read_text('utf8')
sources = list(app.rglob('*.swift'))
all_source = '\n'.join(p.read_text('utf8') for p in sources)
scenes = []
for name in names:
    p = storyboards / (name + '.storyboard')
    xml = E.parse(p).getroot()
    identifiers = [e.get('id') for e in xml.iter() if e.get('id')]
    assert len(identifiers) == len(set(identifiers)), p.name
    for e in xml.iter():
        for key in ['destination', 'firstItem', 'secondItem']:
            assert not e.get(key) or e.get(key) in identifiers, (p.name, key, e.attrib)
    for vc in xml.iter('viewController'):
        cls = vc.get('customClass')
        assert vc.get('storyboardIdentifier') == cls
        scenes.append(cls)
        text = (tools / (cls + '.swift')).read_text('utf8')
        assert all_source.count('final class ' + cls + ':') == 1, cls
        assert set(re.findall(r'@IBOutlet private var (\w+)', text)) == {e.get('property') for e in vc.findall('./connections/outlet')}, cls
        assert 'super.init(coder: coder)' in text and 'static func fromStoryboard(' in text
        assert 'fatalError(' not in text
        for action in vc.iter('action'):
            assert re.search(r'func ' + action.get('selector').rstrip(':') + r'\(', text)
    assert project.count('path = ' + p.name + ';') == 1
assert len(scenes) == 7
for cls in scenes + ['VillaSheetComponents']:
    assert project.count('path = ' + cls + '.swift;') == 1
assert project.count('path = ReaderTextCell.xib;') == 1
# Every referenced project file is present and every PBX object has a unique ID.
object_ids = re.findall(r'^\s*([A-F0-9]{24}) /\* [^\n]+ \*/ = \{', project, re.M)
assert len(object_ids) == len(set(object_ids))
for cls in scenes:
    caller = 'Componentes/ReaderBlockViews.swift' if cls == 'ImagePreviewViewController' else 'Controladores/Lector/ReaderViewController.swift'
    assert cls + '.fromStoryboard(' in (app / caller).read_text('utf8')
for file in (app / 'Componentes').glob('*.xib'):
    if file.stem.startswith(('Reader', 'Note', 'BookSearch', 'ImagePreview', 'PDFPage')):
        E.parse(file)
print('Seven storyboard scenes, unique classes, outlets, typed creators, reader routes and project references checked.')
print('Swift build, Interface Builder, device behavior and visual acceptance are not validated by this script.')
