from pathlib import Path
import json,os,platform,subprocess,time
env=dict(os.environ)
root=Path.cwd()
node=env['PHP_DARWIN_NODE']
sample=int(env['SAMPLE'])
mode=['php','mongodb','all'][(sample-1)//2]
names=['apcu','imagick','mongodb','memcached','amqp','yaml','ssh2','rdkafka','redis']
extensions={'php':[],'mongodb':['mongodb'],'all':['xdebug','pcov']+names}[mode]
env.update({'INPUT_PHP-VERSION':'8.7','INPUT_EXTENSIONS':', '.join(extensions),'INPUT_INI-FILE':'production',
    'INPUT_GITHUB-TOKEN':env.pop('ACTION_TOKEN'),'INPUT_TOOLS':'none',
    'BASH_ENV':str(root/'tools/scripts/tests/helpers/setup-php-installer.sh'),'BENCH_ROOT':str(root),
    'PHP_DARWIN_TEST_INSTALLER':str(root/'local.sh')})
for k in ['PACKS','XDEBUG','PCOV']:env['PHP_DARWIN_REQUIRE_'+k]=str(mode=='all').lower()
tmp=Path(env['RUNNER_TEMP'])
log=tmp/'php-darwin-setup-install.log'
order=['control','combined','combined','control'] if sample%2 else ['combined','control','control','combined']
out=[]
for i,method in enumerate(order):
    env['METHOD']=method
    log.unlink(missing_ok=True)
    envfile=tmp/'bench.env'
    envfile.write_text('')
    env['GITHUB_ENV']=str(envfile)
    env['GITHUB_PATH']=str(tmp/'bench.path')
    start=time.monotonic_ns()
    rc=subprocess.call([node,'tools/scripts/tests/helpers/run-setup-php.cjs','action'],env=env)
    seconds=round((time.monotonic_ns()-start)/1e9,6)
    text=log.read_text() if log.exists() else ''
    if rc or 'Installed PHP 8.7' not in text or 'fallback remains' in text or 'unavailable' in text:
        print(text[-3500:])
        raise RuntimeError(('installer',mode,i,method,rc))
    for name in names:
        assert (f'Installed {name} from its separate extension cache' in text)==(name in extensions),name
    count=sum(1 for line in text.splitlines() if line.startswith('Downloading ') and ' cache (' in line)
    expected=9 if mode=='all' else len(extensions)
    assert 'Retrying ' not in text
    if method=='combined':
        checkpack=json.load(open('kit/packs/extensions-8.7-manifest.json'))['assets']
        for pack in checkpack:
            if 'compact' not in pack:continue
            meta=pack['compact']
            assert f"Downloading {pack['name']} cache ({meta['bytes']} bytes)" in text
            prefix=Path('/opt/homebrew' if platform.machine()=='arm64' else '/usr/local')
            store=prefix/'var/php-darwin/extensions'/meta['sha256']
            recipe=json.loads((store/'metadata.json').read_text())
            for keg in recipe['php_kegs']:
                link=store/'kegs'/keg
                assert link.is_symlink() and link.resolve()==prefix/'Cellar'/keg,link
            assert not (store/'kegs/icu4c@79/79.1').exists()
        print('Verified exact shared PHP Cellar targets',flush=True)
    assert count==expected,(i,count,expected,text[-1200:])
    for line in envfile.read_text().splitlines():
        key,sep,value=line.partition('=')
        if key in ['SASL_PATH','MAGICK_CONFIGURE_PATH','MAGICK_FILTER_MODULE_PATH','MAGICK_CODER_MODULE_PATH']:env[key]=value
    check="if (!str_starts_with(PHP_VERSION,'8.7.') || !str_starts_with(INTL_ICU_VERSION,'79.') || Normalizer::normalize(\"e\\u{301}\") !== 'é') exit(1);"
    if mode!='php':check+=r"""$id='abcdef123456abcdef123456'; if ((string)new MongoDB\BSON\ObjectId($id)!==$id) exit(2);"""
    if mode=='all':check+="""$im=new Imagick();$im->newImage(2,2,'red','png'); if(!strlen($im->getImageBlob()))exit(3);"""
    subprocess.run(['php','-r',check],env=env,check=True)
    if i in (0,3) or method not in order[:i]:
        subprocess.run(['bash','tools/scripts/tests/e2e/setup-php.test.sh'],env=env,check=True)
    data=dict(method=method,mode=mode,index=i,cold=i==0,seconds=seconds,downloads=count)
    print('SETUP',json.dumps(data),flush=True)
    out.append(data)
    Path('evidence/setup.json').write_text(json.dumps(out))
