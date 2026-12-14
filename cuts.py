"""Only split on complete tar member boundaries."""
def cuts(version,kind,rows,size):
    def start(path):
        return next(offset for name,offset in rows if name.startswith(path))
    if kind!='base':return {}
    php=start('Cellar/php@'+version+'/')
    pq=start('Cellar/libpq/')
    return dict(base2=[0,php,size],base4=[0,pq,php,start('bin/'),size],
                alternate4=[0,pq,start('Cellar/libvmaf/'),php,size])

def layouts(version):
    return {key:(key if key!='control' else 'base','aspell')
            for key in ['control','base4','alternate4','base2']}
