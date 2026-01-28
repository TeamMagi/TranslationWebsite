#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
Geçmiş zaman çeviri testi - Basit Prolog testi
"""

from pyswip import Prolog

# Prolog'u başlat
prolog = Prolog()

# tr_verbs.pl dosyasını yükle
prolog.consult("translator/prolog/kb/kb_dynamic.pl")
prolog.consult("translator/prolog/turkish/tr_phonology.pl")
prolog.consult("translator/prolog/turkish/tr_verbs.pl")

# Test için fiil kökleri ve zaman eklerini ekle
print("Fiil kökleri ve zaman ekleri ekleniyor...")

# Git fiili
prolog.assertz("kb_dynamic:verb_root(git, go, action)")
prolog.assertz("kb_dynamic:verb_root(gel, come, motion)")
prolog.assertz("kb_dynamic:verb_root(yap, make, action)")
prolog.assertz("kb_dynamic:verb_root(al, take, action)")

# Geçmiş zaman ekleri
prolog.assertz("kb_dynamic:tense_suffix(di, past_simple, 100)")
prolog.assertz("kb_dynamic:tense_suffix(dı, past_simple, 100)")
prolog.assertz("kb_dynamic:tense_suffix(ti, past_simple, 100)")
prolog.assertz("kb_dynamic:tense_suffix(tı, past_simple, 100)")

# Şahıs ekleri
prolog.assertz("kb_dynamic:person_suffix(m, 1, singular, past_simple)")
prolog.assertz("kb_dynamic:person_suffix('', 3, singular, past_simple)")
prolog.assertz("kb_dynamic:person_suffix(n, 2, singular, past_simple)")

print("\nTest ediliyor...")

test_words = ["gittim", "geldim", "gitti", "geldi"]

for word in test_words:
    print(f"\n--- Test: {word} ---")
    query = f"tr_verbs:analyze_turkish('{word}', Analysis)"
    results = list(prolog.query(query))
    
    if results:
        print(f"✓ Başarılı: {results[0]}")
    else:
        print(f"✗ Başarısız - sonuç bulunamadı")
