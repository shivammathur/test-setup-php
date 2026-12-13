"""Return offsets in the existing uncompressed tar. No member reordering."""
def cuts(version,kind,rows,size):
    def start(path):
        return next(offset for name,offset in rows if name.startswith(path))
    if kind=='base':
        php=start('Cellar/php@'+version+'/')
        candidates={'base2':[php]}
        if version=='8.7':
            pq=start('Cellar/libpq/')
            links=start('bin/')
            candidates.update(base3=[pq,php],base4=[pq,php,links])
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
    return (dict(control=('base','aspell'),base2=('base2','aspell'),
                 aspell2=('base','aspell2'),both=('base2','aspell2')) if version=='8.1'
            else {key:(key if key!='control' else 'base','aspell')
                  for key in ['control','base2','base3','base4']})
