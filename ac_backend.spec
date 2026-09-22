# -*- mode: python ; coding: utf-8 -*-


import os

datas, binaries, hiddenimports = collect_all('ortools')

# Aggiunge le librerie di runtime di sistema se presenti dinamicamente
sys32 = os.path.join(os.environ.get('SystemRoot', r'C:\Windows'), 'System32')
for dll in ('vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll'):
    dll_path = os.path.join(sys32, dll)
    if os.path.exists(dll_path):
        binaries.append((dll_path, '.'))

a = Analysis(
    ['backend\\main.py'],
    pathex=[],
    binaries=binaries,
    datas=datas,
    hiddenimports=hiddenimports,
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=['tensorflow', 'tensorboard', 'torch', 'cv2', 'transformers', 'matplotlib', 'PIL', 'tkinter', 'tk', 'notebook', 'nbconvert', 'nbformat', 'IPython', 'jedi'],
    noarchive=False,
    optimize=0,
)
pyz = PYZ(a.pure)

exe = EXE(
    pyz,
    a.scripts,
    a.binaries,
    a.datas,
    [],
    name='ac_backend',
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=True,
    upx_exclude=[],
    runtime_tmpdir=None,
    console=True,
    disable_windowed_traceback=False,
    argv_emulation=False,
    target_arch=None,
    codesign_identity=None,
    entitlements_file=None,
)
