from pathlib import Path
unix = Path("action/src/scripts/tools/add_tools.sh")
text = unix.read_bytes()
start = text.index(b'    local scoped_bin="$scoped_dir/vendor/bin"')
newline = b'\r\n' if b'\r\n' in text else b'\n'
end = text.index(newline.join((b'', b'  fi', b'}')), start)
unix.write_bytes(text[:start] + b'    add_path "$scoped_dir"/vendor/bin' + text[end:])

win = Path("action/src/scripts/tools/add_tools.ps1")
text = win.read_bytes()
before = "    Add-Path $scoped_dir\\vendor\\bin -Force".encode()
assert text.count(before) == 1
win.write_bytes(text.replace(before, before.removesuffix(b' -Force')))
