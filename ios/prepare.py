"""Generate XcodeGen targets with a separate app sandbox for each journal."""
from pathlib import Path
import argparse, hashlib, json, plistlib, re

HERE = Path(__file__).resolve().parent
PROJECTS = {
    'TravelCompanion': ('travel-companion','explorar.html','Travel Companion'),
    'RealWorldMemory': ('real-world-memory','memory.html','Real World Memory'),
    'Workbench': ('workbench','workbench.html','Workbench')
}
PROFILES = {
    'TravelCompanion': ('travel', ['travel/v1']),
    'RealWorldMemory': ('memory', ['memory/v1', 'memory/backup-v1']),
    'Workbench': ('workbench', ['workbench.v1']),
}
DAT = 'https://github.com/meta/meta-wearables-dat-ios.git'
ENTITLEMENTS = {'com.apple.developer.networking.HotspotConfiguration': True,
                'com.apple.developer.networking.wifi-info': True}

def make(siblings, selected, prefix, out):
    if not re.fullmatch(r'[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z0-9-]+)+',prefix):
        raise ValueError('Usa un prefijo de organización en formato DNS inverso')
    config={'name':'Wearables', 'packages':{'MetaWearablesDAT':{'url':DAT,'exactVersion':'1.2.0'}},
            'settings':{'base':{'SWIFT_VERSION':'5.0','IPHONEOS_DEPLOYMENT_TARGET':'17.2','TARGETED_DEVICE_FAMILY':'1',
                                'MARKETING_VERSION':'0.1.0','CURRENT_PROJECT_VERSION':'1',
                                'ENABLE_USER_SCRIPT_SANDBOXING':'YES','CODE_SIGN_STYLE':'Automatic',
                                'GENERATE_INFOPLIST_FILE':'NO'}}, 'targets':{}, 'schemes':{}}
    # Read the complete selection before touching any existing app resource.
    documents = {}
    for target in selected:
        folder,html,_=PROJECTS[target]
        src=siblings/folder/'dist'/html
        if not src.is_file() or src.is_symlink() or src.resolve().parent != siblings.resolve()/folder/'dist':
            raise ValueError(f'{src}: compila el HTML en su carpeta dist antes de continuar')
        data=src.read_bytes()
        if not all(token in data for token in (b'wearables:capture', b'WearablesBridge')) or b'<html' not in data.lower():
            raise ValueError(f'{src}: falta el documento autónomo con el contrato de cámara v1')
        # All three pages include the same bridge. Check which client the
        # page actually opens before pinning its bytes in the target plist.
        app = PROFILES[target][0]
        clients = re.findall(rb"""\bWearablesBridge\s*\.\s*create\s*\(\s*(['"])([\w-]+)\1\s*\)""", data)
        if {name for _, name in clients} != {app.encode('ascii')}:
            raise ValueError(f'{src}: se esperaba solo el cliente de captura {app}')
        documents[target]=data
    out.mkdir(exist_ok=True,parents=True)
    for target,data in documents.items():
        name=PROJECTS[target][2]
        app,schemas=PROFILES[target]
        resource=out/target
        resource.mkdir(exist_ok=True)
        (resource/'journal.html').write_bytes(data)
        bundle=prefix+'.'+target.lower()
        scheme=prefix.replace('.','-').lower()+'-'+target.lower()
        props={'CFBundleDisplayName':name,'CFBundleName':'$(PRODUCT_NAME)','CFBundleExecutable':'$(EXECUTABLE_NAME)',
            'CFBundleIdentifier':'$(PRODUCT_BUNDLE_IDENTIFIER)','CFBundlePackageType':'APPL',
            'CFBundleInfoDictionaryVersion':'6.0','CFBundleVersion':'$(CURRENT_PROJECT_VERSION)',
            'CFBundleShortVersionString':'$(MARKETING_VERSION)','UILaunchScreen':{},
            'CFBundleDevelopmentRegion':'$(DEVELOPMENT_LANGUAGE)',
            'UIApplicationSceneManifest':{'UIApplicationSupportsMultipleScenes':False},
            'CFBundleURLTypes':[{'CFBundleURLSchemes':[scheme],'CFBundleTypeRole':'Editor',
                                 'CFBundleURLName':'$(PRODUCT_BUNDLE_IDENTIFIER)'}],
            'JournalID':app, 'ExportSchemas':schemas,
            'JournalSHA256':hashlib.sha256(data).hexdigest(),
            'WearablesScheme':scheme,'AllowEmbeddings':target=='RealWorldMemory',
            'MWDAT':{'AppLinkURLScheme':scheme+'://','MetaAppID':'0','TeamID':'$(DEVELOPMENT_TEAM)',
                     'Analytics':{'OptOut':True}},
            'UIBackgroundModes':['bluetooth-central','bluetooth-peripheral'],
            'NSBluetoothAlwaysUsageDescription':'Conectar con tus gafas al solicitar una captura.',
            'NSBonjourServices':['_bonjour._tcp'],
            'NSLocalNetworkUsageDescription':'Recibir la imagen de tus gafas por la conexión local.',
            'NSCameraUsageDescription':'Adjuntar una foto si eliges la cámara del teléfono.',
            'NSPhotoLibraryUsageDescription':'Elegir una foto para el borrador activo.'}
        if app == 'memory':
            props['NSMicrophoneUsageDescription']='Grabar una nota de voz cuando lo pidas.'
        (resource/'Info.plist').write_bytes(plistlib.dumps(props))
        (resource/'App.entitlements').write_bytes(plistlib.dumps(ENTITLEMENTS))
        path=f'Generated/{target}'
        config['targets'][target]={
            'type':'application','platform':'iOS','deploymentTarget':'17.2',
            'sources':[{'path':'Sources'},{'path':f'{path}/journal.html','buildPhase':'resources'}],
            'settings':{'base':{'PRODUCT_BUNDLE_IDENTIFIER':bundle,'INFOPLIST_FILE':path+'/Info.plist',
                                'CODE_SIGN_ENTITLEMENTS':path+'/App.entitlements'}},
            'dependencies':[{'package':'MetaWearablesDAT','product':lib} for lib in ['MWDATCore','MWDATCamera']]}
        config['schemes'][target]={'build':{'targets':{target:'all'}},'run':{'config':'Debug'}}
        print(target, hashlib.sha256(data).hexdigest())
    # JSON is a valid XcodeGen spec. Keep it alongside Sources/, not in Generated/.
    (out.parent/'project.json').write_text(json.dumps(config,indent=2)+'\n')
    return config

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--prefix',default='dev.alvarovillalba.field')
    p.add_argument('--siblings',type=Path,default=HERE.parent.parent)
    p.add_argument('--target',choices=list(PROJECTS),action='append')
    a=p.parse_args()
    try:
        make(a.siblings,a.target or list(PROJECTS),a.prefix,HERE/'Generated')
    except (ValueError, OSError) as exc:
        p.error(str(exc))
