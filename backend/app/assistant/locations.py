"""Known RaahSetu locations.

Generated from ``lib/core/utils/locations.dart`` so the app and the assistant
agree on ids, coordinates and the stored label format. If the Flutter list
changes, update this file (``test_assistant_locations`` checks internal
consistency; keep the two lists in sync by hand).
"""

from __future__ import annotations

import difflib
import re
import unicodedata
from dataclasses import dataclass


@dataclass(frozen=True)
class Location:
    id: str
    name: str
    town: str
    address: str
    latitude: float
    longitude: float
    map_x: float
    map_y: float

    @property
    def short_label(self) -> str:
        """Same format as ``AppLocation.shortLabel`` in the Flutter app."""
        return f"{self.name}, {self.town}"

    def public(self) -> dict:
        return {"id": self.id, "name": self.name, "label": self.short_label}


LOCATIONS: tuple[Location, ...] = (
    Location("tumakuru", "Tumakuru", "Tumakuru", "Tumakuru, Karnataka", 13.3400, 77.3200, 0.5, 0.5),
    Location("hoskote", "Hoskote", "Hoskote", "Hoskote, Karnataka", 13.1000, 77.8200, 0.45, 0.55),
    Location("bengaluru", "Bengaluru", "Bengaluru", "Bengaluru, Karnataka", 12.9716, 77.5946, 0.5, 0.5),
    Location("devanahalli", "Devanahalli", "Devanahalli", "Devanahalli, Karnataka", 13.1931, 77.7190, 0.52, 0.58),
    Location("doddaballapur", "Doddaballapur", "Doddaballapur", "Doddaballapur, Karnataka", 13.3000, 77.5000, 0.52, 0.45),
    Location("nelamangala", "Nelamangala", "Nelamangala", "Nelamangala, Karnataka", 13.1000, 77.2000, 0.48, 0.5),
    Location("chikkaballapur", "Chikkaballapur", "Chikkaballapur", "Chikkaballapur, Karnataka", 13.0900, 77.5000, 0.46, 0.48),
    Location("ramanagara", "Ramanagara", "Ramanagara", "Ramanagara, Karnataka", 12.9300, 77.3000, 0.47, 0.46),
    Location("jigani", "Jigani", "Jigani", "Jigani, Karnataka", 12.9000, 77.6500, 0.51, 0.53),
    Location("whitefield", "Whitefield", "Whitefield", "Whitefield, Bengaluru", 12.9450, 77.7600, 0.53, 0.57),
    Location("peenya", "Peenya", "Peenya", "Peenya, Bengaluru", 13.0000, 77.5700, 0.49, 0.5),
    Location("bidadi", "Bidadi", "Bidadi", "Bidadi, Karnataka", 12.8000, 77.5000, 0.44, 0.46),
    Location("magadi", "Magadi", "Magadi", "Magadi, Karnataka", 13.0000, 77.5000, 0.48, 0.42),
)

BY_ID: dict[str, Location] = {loc.id: loc for loc in LOCATIONS}

# Spoken / written variants (English, Hindi, Kannada) -> location id.
_ALIASES: dict[str, tuple[str, ...]] = {
    "tumakuru": ('tumkur', 'tumkuru', 'तुमकुरु', 'तुमकूर', 'तुमकुर', 'ತುಮಕೂರು',),
    "hoskote": ('होसकोटे', 'होस्कोटे', 'ಹೊಸಕೋಟೆ',),
    "bengaluru": ('bangalore', 'bengalooru', 'bengaluru city', 'बेंगलुरु', 'बेंगलूरु', 'बैंगलोर', 'बंगलौर', 'बंगलुरु', 'बेंगलोर', 'ಬೆಂಗಳೂರು',),
    "devanahalli": ('devanhalli', 'देवनहल्ली', 'ದೇವನಹಳ್ಳಿ',),
    "doddaballapur": ('dodballapur', 'doddaballapura', 'दोड्डबल्लापुर', 'दोड्डाबल्लापुर', 'ದೊಡ್ಡಬಳ್ಳಾಪುರ',),
    "nelamangala": ('नेलमंगला', 'नेलमंगल', 'ನೆಲಮಂಗಲ',),
    "chikkaballapur": ('chikballapur', 'chickballapur', 'चिक्कबल्लापुर', 'चिकबल्लापुर', 'ಚಿಕ್ಕಬಳ್ಳಾಪುರ',),
    "ramanagara": ('ramnagar', 'ramanagaram', 'रामनगर', 'रामनगरा', 'ರಾಮನಗರ',),
    "jigani": ('जिगनी', 'जिगणी', 'ಜಿಗಣಿ',),
    "whitefield": ('white field', 'व्हाइटफील्ड', 'वाइटफील्ड', 'वाइट फील्ड', 'ವೈಟ್\u200cಫೀಲ್ಡ್',),
    "peenya": ('peenia', 'पीन्या', 'पीनिया', 'ಪೀಣ್ಯ',),
    "bidadi": ('bidadhi', 'बिदादी', 'बिडदी', 'बिडादी', 'ಬಿಡದಿ',),
    "magadi": ('magadi road', 'मागडी', 'मगडी', 'ಮಾಗಡಿ',),
}



def _norm(text: str) -> str:
    text = unicodedata.normalize("NFKC", text or "").casefold().strip()
    # Drop zero-width joiners, punctuation and spaces so "White field" == "whitefield".
    text = re.sub(r"[\u200b-\u200d\ufeff]", "", text)
    return re.sub(r"[\s,.\-_/()]+", "", text)


_INDEX: dict[str, str] = {}
for _loc in LOCATIONS:
    for _key in (_loc.id, _loc.name, _loc.short_label, *_ALIASES.get(_loc.id, ())):
        _INDEX[_norm(_key)] = _loc.id


def resolve(query: str, *, limit: int = 3) -> dict:
    """Map a spoken/typed town to a known location.

    Returns ``{"match": Location | None, "candidates": [Location, ...]}``.
    ``match`` is set only for an exact (alias) hit or one clearly-best fuzzy
    hit; otherwise ``candidates`` lists the closest options so the agent can
    ask the user to choose instead of guessing.
    """
    key = _norm(query)
    if not key:
        return {"match": None, "candidates": []}
    if key in _INDEX:
        return {"match": BY_ID[_INDEX[key]], "candidates": []}
    # Latin-script fuzzy match only; other scripts rely on the alias table.
    close = difflib.get_close_matches(key, list(_INDEX), n=limit * 2, cutoff=0.72)
    ids: list[str] = []
    for hit in close:
        loc_id = _INDEX[hit]
        if loc_id not in ids:
            ids.append(loc_id)
    candidates = [BY_ID[i] for i in ids[:limit]]
    if len(candidates) == 1:
        return {"match": candidates[0], "candidates": []}
    return {"match": None, "candidates": candidates}


def find_by_label(label: str) -> Location | None:
    """Reverse lookup for a stored label such as ``"Tumakuru, Tumakuru"``."""
    loc_id = _INDEX.get(_norm(label))
    return BY_ID.get(loc_id) if loc_id else None


def label_matches(label: str, loc: Location) -> bool:
    return _norm(loc.name) in _norm(label)
