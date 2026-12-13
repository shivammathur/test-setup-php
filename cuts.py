"""Return offsets in the existing uncompressed tar. No member reordering."""
def cuts(version,kind,rows,size):
    def start(path):
        return next(offset for name,offset in rows if name.startswith(path))
    if kind=='base':
        php=start('Cellar/php@'+version+'/')
        pq=start('Cellar/libpq/')
        links=start('bin/')
        candidates={'base4':[pq,php,links]}
        if version=='8.7':
            middle=start('Cellar/libvmaf/')
            candidates.update(alternate4=[pq,middle,php],base5=[pq,middle,php,links])
    elif kind=='aspell':
        assert version=='8.1' and all(name.startswith('Cellar/aspell/') for name,_ in rows)
        # Continue at the next whole file, including any PAX header.
        name,pivot=min(rows, key=lambda row:abs(2*row[1]-size))
        assert '/lib/aspell-0.60/' in name
        candidates={'aspell2':[pivot]}
    else:
        candidates={}
    return {label:[0]+points+[size] for label,points in candidates.items()}

def layouts(version):
    return (dict(control=('base','aspell'),base4=('base4','aspell'),
                 aspell2=('base','aspell2'),both4=('base4','aspell2')) if version=='8.1'
            else {key:(key if key!='control' else 'base','aspell')
                  for key in ['control','base4','alternate4','base5']})
