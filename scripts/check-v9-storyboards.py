"""Check the academic storyboard layout and target resources without Xcode."""
from collections import Counter
from pathlib import Path
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / 'Margen'
PROJECT = (ROOT / 'Margen.xcodeproj/project.pbxproj').read_text()
EXPECTED = {
    'Main': {'RootContainerViewController', 'MargenTabBarController', 'HomeViewController',
             'LibraryViewController', 'AccountViewController', 'RepasoHomeViewController'},
    'Importacion': {'ImportOptionsViewController', 'ImportProgressViewController'},
    'Repaso': {'RepasoViewController'},
    'Lector': {'ReaderViewController', 'ReaderSettingsViewController', 'ParagraphHelpViewController',
               'BookAudioSheetViewController', 'ScannedPagesViewController'},
    'Herramientas': {'NoteEditorViewController', 'ReaderNoteDetailViewController', 'ImagePreviewViewController',
                     'PDFPageImageViewController', 'BookSearchViewController', 'ReaderContentsViewController',
                     'ReaderFolioViewController'},
}

storyboards = {path.stem: path for path in APP.rglob('*.storyboard')}
assert set(storyboards) == set(EXPECTED)
for name, path in storyboards.items():
    assert path.parent == APP / 'Storyboards'
    document = ET.parse(path).getroot()
    identifiers = [node.attrib[key] for node in document.iter()
                   for key in ('id', 'sceneID') if key in node.attrib]
    assert len(identifiers) == len(set(identifiers)), path
    for node in document.iter():
        for key in ('destination', 'firstItem', 'secondItem'):
            assert key not in node.attrib or node.attrib[key] in identifiers, (path, node.attrib)
    assert not document.findall('.//viewControllerPlaceholder'), path
    classes = {controller.get('customClass') for scene in document.findall('scenes/scene')
               for controller in scene.findall('objects/*') if controller.get('sceneMemberID') == 'viewController'
               and controller.get('customClass')}
    assert classes == EXPECTED[name], (name, classes)
    for node in document.findall('.//viewController[@customClass]'):
        assert node.get('customModule') == 'Margen' and node.get('storyboardIdentifier') == node.get('customClass')
    if name == 'Main':
        launch = document.find('.//viewController[@customClass="RootContainerViewController"]//view[@customClass="LaunchOverlayView"]')
        assert launch.find('.//imageView[@image="MargiPresentation"]') is not None
        assert launch.find('.//label[@text="Margen"]') is not None
        tabs = document.find('.//tabBarController[@customClass="MargenTabBarController"]')
        assert document.get('initialViewController') == tabs.get('id')
        assert len(tabs.findall('./connections/segue[@relationship="viewControllers"]')) == 3
        assert tabs.find('./connections/segue[@identifier="MostrarCuenta"]') is not None
        roots = {link.get('destination') for link in document.findall('.//segue[@relationship="rootViewController"]')}
        assert roots == {controller.get('id') for controller in document.findall('.//viewController[@customClass]')
                         if controller.get('customClass') != 'RootContainerViewController'}
    if name == 'Repaso':
        assert document.find('.//viewController[@customClass="RepasoViewController"]//scrollView[@customClass="ChooseScreen"]') is not None
        assert not document.findall('.//containerView')

all_visual_files = list(storyboards.values()) + list(APP.rglob('*.xib'))
assert len(all_visual_files) == 15
resources = PROJECT.split('/* Begin PBXResourcesBuildPhase section */')[1].split('/* End PBXResourcesBuildPhase section */')[0]
registered = Counter(re.findall(r'/\* ([\w]+\.(?:storyboard|xib)) in Resources \*/', resources))
assert registered == Counter(path.name for path in all_visual_files), registered
for path in all_visual_files:
    assert PROJECT.count(f'path = {path.name};') == 1, path
    if path.suffix == '.xib':
        assert path.parent == APP / 'Componentes'
        ET.parse(path)
for folder in (APP, ROOT / 'MargenTests'):
    for swift in folder.rglob('*.swift'):
        for name in re.findall(r'UIStoryboard\(name:\s*"([^"]+)"', swift.read_text()):
            assert name in EXPECTED, (swift, name)
print('Five registered storyboards, 21 controller responsibilities and ten registered reusable XIBs.')
