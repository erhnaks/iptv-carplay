#!/usr/bin/env python3
"""Compile key-selection logic with the actual app flags; never print SDK keys."""
from pathlib import Path
import os
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / 'App/Subscriptions/RevenueCatConfiguration.swift'
VARIANTS = {
    'Debug': (['-D', 'DEBUG'], 'test'),
    'CarPlay': (['-D', 'DEBUG', '-D', 'HARBOR_CARPLAY'], 'apple'),
    'Release': ([], 'apple'),
    'CarPlayRelease': (['-D', 'HARBOR_CARPLAY'], 'apple'),
}
with tempfile.TemporaryDirectory(prefix='eazy-billing-flags-') as directory:
    root = Path(directory)
    main = root / 'main.swift'
    main.write_text('''import Foundation
let expected = CommandLine.arguments[1]
let selected = RevenueCatConfiguration.usesTestStore ? "test" : "apple"
precondition(selected == expected, "Incorrect billing key for this build configuration")
precondition(RevenueCatConfiguration.apiKey.hasPrefix(expected == "apple" ? "appl_" : "test_"))
''')
    for name, (flags, expected) in VARIANTS.items():
        binary = root / name
        subprocess.run(['xcrun', 'swiftc', *flags, str(SOURCE), str(main), '-o', str(binary)], check=True)
        env = dict(os.environ)
        env.pop('HARBOR_REVENUECAT_STORE', None)
        subprocess.run([str(binary), expected], env=env, check=True)
        env['HARBOR_REVENUECAT_STORE'] = 'test'
        subprocess.run([str(binary), expected], env=env, check=True)
        env['HARBOR_REVENUECAT_STORE'] = 'appstore'
        subprocess.run([str(binary), 'apple'], env=env, check=True)
        print(f'{name}: billing key selection passed')
