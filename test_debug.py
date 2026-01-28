#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
Debug geçmiş zaman parsing
"""

from pyswip import Prolog

prolog = Prolog()

# Modülleri yükle
prolog.consult("translator/prolog/kb/kb_dynamic.pl")
prolog.consult("translator/prolog/turkish/tr_phonology.pl")
prolog.consult("translator/prolog/turkish/tr_verbs.pl")

# Veriler ekle
prolog.assertz("kb_dynamic:verb_root(git, go, motion)")
prolog.assertz("kb_dynamic:tense_suffix(ti, past_simple, 100)")
prolog.assertz("kb_dynamic:person_suffix(m, 1, singular, past_simple)")

print("=== DEBUG 1: Fiil kökü var mı? ===")
results = list(prolog.query("kb_dynamic:verb_root(git, _, _)"))
print(f"verb_root(git): {results}\n")

print("=== DEBUG 2: Zaman eki var mı? ===")
results = list(prolog.query("kb_dynamic:tense_suffix(ti, T, P)"))
print(f"tense_suffix(ti): {results}\n")

print("=== DEBUG 3: Şahıs eki var mı? ===")
results = list(prolog.query("kb_dynamic:person_suffix(m, P, Pl, T)"))
print(f"person_suffix(m): {results}\n")

print("=== DEBUG 4: find_matching_root testi ===")
results = list(prolog.query("tr_verbs:find_matching_root(git, Root)"))
print(f"find_matching_root(git): {results}\n")

print("=== DEBUG 5: find_matching_root gitt testi ===")
results = list(prolog.query("tr_verbs:find_matching_root(gitt, Root)"))
print(f"find_matching_root(gitt): {results}\n")

print("=== DEBUG 6: find_tense_and_root testi (gitti) ===")
results = list(prolog.query("tr_verbs:find_tense_and_root(gitti, Root, Tense, Rem)"))
print(f"find_tense_and_root(gitti): {results}\n")

print("=== DEBUG 7: find_tense_and_root testi (gittim) ===")
results = list(prolog.query("tr_verbs:find_tense_and_root(gittim, Root, Tense, Rem)"))
print(f"find_tense_and_root(gittim): {results}\n")

print("=== DEBUG 8: Tam analiz (gittim) ===")
results = list(prolog.query("tr_verbs:analyze_turkish(gittim, Analysis)"))
print(f"analyze_turkish(gittim): {results}")
