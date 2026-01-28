#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
Geçmiş zaman çeviri testi
"""

import os
import sys
import django

# Django ayarlarını yükle
project_path = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, project_path)
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'ceviri_projesi.settings')
django.setup()

from translator.services.prolog_service import PrologService

def test_past_tense():
    """Geçmiş zaman fiillerini test et"""
    prolog = PrologService()
    
    # Test kelimeleri
    test_words = [
        "gittim",
        "geldim", 
        "yaptım",
        "aldım",
        "gitti",
        "geldi",
        "yaptı",
        "aldı"
    ]
    
    print("=" * 60)
    print("GEÇMİŞ ZAMAN ÇEVİRİ TESTİ")
    print("=" * 60)
    
    for word in test_words:
        print(f"\nTest edilen kelime: {word}")
        result = prolog.translate_sentence(word)
        print(f"Sonuç: {result}")
        print("-" * 40)

if __name__ == "__main__":
    test_past_tense()
