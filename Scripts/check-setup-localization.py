#!/usr/bin/env python3
"""Check connection form and settings translations and format arguments without third-party packages."""
from collections import Counter
from pathlib import Path
import json
import re
import subprocess

ROOT = Path(__file__).resolve().parent.parent
LANGUAGES = ('en', 'de', 'fr', 'es', 'it', 'pt', 'nl', 'pl', 'tr', 'ar')

def catalog(language):
    path = ROOT / 'App' / 'Resources' / f'{language}.lproj' / 'Localizable.strings'
    return json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', str(path)]))

english = catalog('en')
source = '\n'.join((ROOT / path).read_text() for path in ('App/SetupView.swift', 'App/Core/PlaylistSetupDraft.swift', 'App/AppModel.swift', 'App/CategorySelector.swift', 'App/Playback/PlayerView.swift', 'App/Playback/PlaybackSeekSlider.swift', 'App/EPGViews.swift'))
library = (ROOT / 'App/LibraryView.swift').read_text()
source += library[library.index('private enum AppAppearance:'):library.index('struct LibraryView:')]
source += library[library.index('private struct SettingsView:'):library.index('private struct PlayerPresentation:')]
literals = set(re.findall(r'"((?:[^"\\]|\\.)*)"', source))
required = literals.intersection(english)
required.update(('Favourites', 'Add favourite', 'Remove favourite', 'Play from beginning', 'Remove watch history', 'Remove last episode history', 'Content actions', 'Unavailable in current library', 'No favourites yet', 'Clear watch history', 'Clear watch history for this playlist?', 'Favourites, connections and library content will be kept.', 'Watch history', "Library changes couldn't be saved. Try again."))
required.update(('Untitled item', 'Show previous', 'Show All', 'Close categories', 'No items in this category', 'Try again'))
required.update(('Recently watched', 'No recently watched items yet'))
detail = (ROOT / 'App/DetailMetadataView.swift').read_text() + (ROOT / 'App/MediaDetailView.swift').read_text() + (ROOT / 'App/MediaDetailState.swift').read_text()
required.update(set(re.findall(r'"([^"\\]*)"', detail)).intersection(english))
required.update(('Watch progress', 'Episode progress', 'Watched', 'Episode watched', "Watch progress couldn't be saved or loaded on this device.", 'Play', 'Overview', 'Episodes', 'Loading details…', 'Release date', 'Duration', 'Genre', 'Cast', 'Director', 'Rating', 'Country', 'Language', 'Video', 'Audio', 'Season %@', 'Episode %@', "Details couldn't be refreshed. Your saved information is still available.", "More episodes couldn't be loaded. Try again."))
format_pattern = re.compile(r'%(?:\d+\$)?(?:\.\d+)?[@dfu]')
for language in LANGUAGES:
    translated = catalog(language)
    missing = required.difference(translated)
    assert not missing, f'{language}: missing {sorted(missing)}'
    for key in required:
        assert translated[key].strip(), f'{language}: empty {key}'
        assert Counter(format_pattern.findall(key)) == Counter(format_pattern.findall(translated[key])), f'{language}: format mismatch in {key}'
print(f'Playlist setup/settings: {len(required)} strings checked across {len(LANGUAGES)} languages; placeholders match.')
