#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
Minimalist geçmiş zaman testi
"""

from pyswip import Prolog

# Prolog'u başlat
prolog = Prolog()

# Modülleri yükle
prolog.consult("translator/prolog/kb/kb_dynamic.pl")
prolog.consult("translator/prolog/turkish/tr_phonology.pl")
prolog.consult("translator/prolog/turkish/tr_verbs.pl")

# Fiil kökleri ekle
prolog.assertz("kb_dynamic:verb_root(git, go, motion)")
prolog.assertz("kb_dynamic:verb_root(gel, come, motion)")

# Geçmiş zaman ekleri
prolog.assertz("kb_dynamic:tense_suffix(ti, past_simple, 100)")
prolog.assertz("kb_dynamic:tense_suffix(di, past_simple, 100)")

# Şahıs ekleri
prolog.assertz("kb_dynamic:person_suffix(m, 1, singular, past_simple)")
prolog.assertz("kb_dynamic:person_suffix('', 3, singular, past_simple)")

# Test
print("Test: gittim")
results = list(prolog.query("tr_verbs:analyze_turkish(gittim, A)"))
print(f"Sonuç: {results}\n")

print("Test: geldim")
results = list(prolog.query("tr_verbs:analyze_turkish(geldim, A)"))
print(f"Sonuç: {results}")
