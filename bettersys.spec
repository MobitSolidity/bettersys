# -*- mode: python ; coding: utf-8 -*-
#
# PyInstaller spec for bettersys (Python edition).
# Build a single, self-contained bettersys.exe with:
#   pyinstaller bettersys.spec
#
# Produces dist/bettersys.exe  (no console window, GUI only).

import os

block_cipher = None

# Embed the icon if present (copied from the original project).
icon_path = "bettersys.ico" if os.path.exists("bettersys.ico") else None

a = Analysis(
    ["bettersys_gui.py"],
    pathex=[],
    binaries=[],
    datas=[],
    hiddenimports=["psutil", "engine"],
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=[],
    win_no_prefer_redirects=False,
    win_private_assemblies=False,
    cipher=block_cipher,
    noarchive=False,
)

pyz = PYZ(a.pure, a.zipped_data, cipher=block_cipher)

exe = EXE(
    pyz,
    a.scripts,
    a.binaries,
    a.zipfiles,
    a.datas,
    [],
    name="bettersys",
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=True,
    upx_exclude=[],
    runtime_tmpdir=None,
    console=False,           # GUI app: no black console window
    disable_windowed_traceback=False,
    argv_emulation=False,
    target_arch=None,
    codesign_identity=None,
    entitlements_file=None,
    icon=icon_path,
    uac_admin=True,          # auto-request Administrator (UAC) on launch
    version="version_info.txt" if os.path.exists("version_info.txt") else None,
)
