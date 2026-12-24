"""Looks for Windows user names in the .skp and .layout files in docs, before they are shared.

SketchUp and LayOut write the folder a file was saved in, and the temp folder, into the file itself. SketchUp also
checks its files for changes, so a name can only go by saving again: start SketchUp with TEMP set to a neutral folder,
open the file and save it to a neutral folder.

    python tools/find_names.py [FOLDER]
"""
import io
import os
import re
import sys
import zipfile

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'docs')
USERS = re.compile(rb'Users[\\/]([^\\/<>"|?*\x00-\x1f]{1,40})[\\/]', re.I)


def names(data):
    if data.find(b'PK\x03\x04') < 0 or not zipfile.is_zipfile(io.BytesIO(data)):
        return [m.group(1).decode('latin1') for m in USERS.finditer(data)]
    archive = zipfile.ZipFile(io.BytesIO(data))
    return [n for i in archive.namelist() for n in names(archive.read(i))]


def main(root=ROOT):
    bad = 0
    for folder, _, files in os.walk(root):
        for name in sorted(f for f in files if f.endswith(('.skp', '.layout'))):
            path = os.path.join(folder, name)
            with open(path, 'rb') as f:
                found = names(f.read())
            if found:
                bad += 1
                print(f'{os.path.relpath(path, root)}: {len(found)} x {", ".join(sorted(set(found)))}')
    print(f'{bad} files with a user name' if bad else 'No user names found')
    return bad


if __name__ == '__main__':
    sys.exit(1 if main(*sys.argv[1:2]) else 0)
