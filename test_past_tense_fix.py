#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
Geçmiş zaman çeviri testi - Direkt Prolog testi
"""

from pyswip import Prolog
import sys

# Prolog'u başlat
prolog = Prolog()

print("=" * 60)
print("PROLOG MODÜLLERI YÜKLENİYOR")
print("=" * 60)

try:
    # Prolog dosyalarını yükle
    prolog.consult("translator/prolog/kb/kb_dynamic.pl")
    prolog.consult("translator/prolog/turkish/tr_phonology.pl")
    prolog.consult("translator/prolog/turkish/tr_verbs.pl")
    print("✓ Prolog modülleri yüklendi\n")
except Exception as e:
    print(f"✗ Hata: {e}")
    sys.exit(1)

print("=" * 60)
print("TEST VERİLERİ EKLENİYOR")
print("=" * 60)

# Test için fiil kökleri ekle
verbs = [
    ("git", "go", "motion"),
    ("gel", "come", "motion"),
    ("yap", "make", "action"),
    ("al", "take", "action"),
]

for tr, en, cat in verbs:
    query = f"assertz(kb_dynamic:verb_root({tr}, {en}, {cat}))"
    list(prolog.query(query))
    print(f"✓ Fiil kökü eklendi: {tr} -> {en}")

# Geçmiş zaman ekleri
tense_suffixes = [
    ("di", "past_simple", 100),
    ("dı", "past_simple", 100),
    ("du", "past_simple", 100),
    ("dü", "past_simple", 100),
    ("ti", "past_simple", 100),
    ("tı", "past_simple", 100),
    ("tu", "past_simple", 100),
    ("tü", "past_simple", 100),
]

for suffix, tense, priority in tense_suffixes:
    query = f"assertz(kb_dynamic:tense_suffix({suffix}, {tense}, {priority}))"
    list(prolog.query(query))

print("✓ Geçmiş zaman ekleri eklendi")

# Şahıs ekleri
person_suffixes = [
    ("m", 1, "singular", "past_simple"),
    ("n", 2, "singular", "past_simple"),
    ("k", 1, "plural", "past_simple"),
    ("nız", 2, "plural", "past_simple"),
    ("niz", 2, "plural", "past_simple"),
    ("lar", 3, "plural", "past_simple"),
    ("ler", 3, "plural", "past_simple"),
    ("''", 3, "singular", "past_simple"),  # boş string için özel
]

for suffix, person, plurality, tense in person_suffixes:
    if suffix == "''":
        query = f"assertz(kb_dynamic:person_suffix('', {person}, {plurality}, {tense}))"
    else:
        query = f"assertz(kb_dynamic:person_suffix({suffix}, {person}, {plurality}, {tense}))"
    list(prolog.query(query))

print("✓ Şahıs ekleri eklendi\n")

print("=" * 60)
print("GEÇMİŞ ZAMAN FİİLLERİ TEST EDİLİYOR")
print("=" * 60)

test_words = [
    "gittim",   # git + ti + m
    "geldim",   # gel + di + m
    "gitti",    # git + ti
    "geldi",    # gel + di
    "yaptım",   # yap + tı + m
    "aldım",    # al + dı + m
]

for word in test_words:
    print(f"\n>> Test: '{word}'")
    query = f"tr_verbs:analyze_turkish('{word}', Analysis)"
    
    try:
        results = list(prolog.query(query))
        
        if results:
            analysis = results[0]['Analysis']
            print(f"   ✓ Başarılı!")
            print(f"   Analiz: {analysis}")
        else:
            print(f"   ✗ Başarısız - sonuç bulunamadı")
    except Exception as e:
        print(f"   ✗ Hata: {e}")

print("\n" + "=" * 60)
print("TEST TAMAMLANDI")
print("=" * 60)
