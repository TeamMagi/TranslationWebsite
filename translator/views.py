from django.shortcuts import render, redirect
from django.contrib import messages
import json
import os
import sys
import pandas as pd
import io
from datetime import datetime
from django.http import HttpResponse



# -----------------------------------------------------------------------------
# 1. MONGO API IMPORT
# -----------------------------------------------------------------------------
try:
    from translator.mongo_api import (
        insert_document,
        delete_document,
        get_mongo_db,
        insert_many_documents
    )
    import translator.mongo_api as mongo_api_module
except ImportError:
    try:
        from .mongo_api import (
            insert_document,
            delete_document,
            get_mongo_db,
            insert_many_documents
        )
        from . import mongo_api as mongo_api_module
    except ImportError:
        current_dir = os.path.dirname(os.path.abspath(__file__))
        if current_dir not in sys.path:
            sys.path.append(current_dir)

        import mongo_api as mongo_api_module
        insert_document = mongo_api_module.insert_document
        delete_document = mongo_api_module.delete_document
        get_mongo_db = mongo_api_module.get_mongo_db
        insert_many_documents = mongo_api_module.insert_many_documents

# -----------------------------------------------------------------------------
# 2. SERVİS KATMANI IMPORT (Çeviri Motoru)
# -----------------------------------------------------------------------------
try:
    from translator.services.orchestrator import TranslatorEngine
except ImportError:
    print("UYARI: 'TranslatorEngine' bulunamadı.")
    TranslatorEngine = None

# -----------------------------------------------------------------------------
# 3. SINGLETON ENGINE (MongoDB ile birlikte)
# -----------------------------------------------------------------------------
engine_instance = None

def get_engine():
    """
    Sunucu çalıştığında motoru (AI + Prolog + MongoDB) sadece bir kere yükler.
    MongoDB bağlantısını da Prolog'a geçirir.
    """
    global engine_instance

    if engine_instance is None and TranslatorEngine is not None:
        try:
            print("\n" + "="*70)
            print("  ÇEVİRİ MOTORU İLK KEZ BAŞLATILIYOR")
            print("="*70)

            # MongoDB bağlantısını kontrol et
            db = get_mongo_db()
            if db is not None:
                print("[OK] MongoDB baglantisi basarili")
                collections = db.list_collection_names()
                print(f"  Mevcut koleksiyonlar: {', '.join(collections)}")
            else:
                print("[UYARI] MongoDB baglantisi yok - Sadece AI kullanilabilir")

            # Motoru mongo_api modülü ile başlat
            engine_instance = TranslatorEngine(mongo_api=mongo_api_module)

            print("="*70 + "\n")

        except Exception as e:
            print(f"\n[HATA] KRITIK HATA: Motor baslatilamadi: {e}")
            import traceback
            print(traceback.format_exc())
            return None

    return engine_instance


def reload_engine():
    """
    Motoru yeniden yükler (veri güncellendiğinde).
    """
    global engine_instance

    if engine_instance and hasattr(engine_instance, 'reload_data'):
        try:
            engine_instance.reload_data(mongo_api_module)
            return True
        except Exception as e:
            print(f"❌ Motor yeniden yükleme hatası: {e}")
            import traceback
            print(traceback.format_exc())
            return False
    return False


# =============================================================================
# VIEW FONKSİYONLARI
# =============================================================================

def translation_page(request):
    """
    Ana Çeviri Sayfası.
    Kullanıcıdan metni alır -> Orchestrator'a gönderir -> Sonucu basar.
    """
    context = {}

    if request.method == "POST":
        text_input = request.POST.get('text_input', '').strip()

        if text_input:
            engine = get_engine()
            if engine:
                try:
                    result = engine.translate(text_input)
                    context['result'] = result

                    # Kaynak bilgisini ve kullanıcıya gösterilecek mesajı ekle
                    source = "Bilinmiyor"
                    if isinstance(result, dict) and result.get('details'):
                        source = result['details'].get('source', 'Bilinmiyor')

                    context['source'] = source

                    # İstenen metinler:
                    # - Prolog: "Prolog çıktısı:"
                    # - AI: "Prolog kararsız, yapay zeka devreye giriyor."
                    source_norm = (source or "").lower()
                    if "prolog" in source_norm:
                        context["engine_message"] = "Prolog çıktısı:"
                    elif "ai" in source_norm or "model" in source_norm:
                        context["engine_message"] = "Prolog kararsız, yapay zeka devreye giriyor."
                    else:
                        context["engine_message"] = ""

                except Exception as e:
                    print(f"Çeviri hatası: {e}")
                    context['result'] = {
                        "translation": f"Çeviri hatası: {str(e)}",
                        "details": None,
                        "candidates": []
                    }
                    context["engine_message"] = ""
                    messages.error(request, "Çeviri sırasında bir hata oluştu.")
            else:
                context['result'] = {
                    "translation": "Sistem hatası: Çeviri motoru aktif değil.",
                    "details": None,
                    "candidates": []
                }
                context["engine_message"] = ""
                messages.error(request, "Çeviri motoru yüklenemedi. Lütfen sunucu loglarını kontrol edin.")

            context['text_input'] = text_input

    # Motor istatistiklerini ekle (debug için)
    engine = get_engine()
    if engine:
        try:
            context['engine_stats'] = engine.get_statistics()
        except:
            pass

    return render(request, "translation.html", context)


def data_management(request):
    """
    Veritabanı Yönetim Paneli.
    Ekleme, Silme, Arama ve JSON Yükleme işlemlerini yönetir.
    """
    context = {}

    # MongoDB bağlantısını kontrol et
    db = get_mongo_db()
    if db is None:
        messages.error(request, "MongoDB bağlantısı yok! Veritabanı işlemleri yapılamaz.")
        context['mongodb_error'] = True
        return render(request, "management.html", context)

    if request.method == "POST":
        action = request.POST.get('action')

        if action == 'add_single':
            target_col = request.POST.get('target_collection')
            data = {}

            # 1. Ana Sözlük (words)
            if target_col == 'words':
                tr_val = request.POST.get('tr', '').strip()
                tr_ascii_val = request.POST.get('tr_ascii', '').strip()
                en_val = request.POST.get('en', '').strip()
                pos_val = request.POST.get('pos', '').strip()
                freq = request.POST.get('frequency', '1')
                semantic_class = request.POST.get('semantic_class', '').strip()
                domain_str = request.POST.get('domain', '').strip()
                
                try:
                    freq = int(freq)
                except:
                    freq = 1
                
                # Domain'i virgülle ayırıp liste yap
                domain_list = [d.strip() for d in domain_str.split(',') if d.strip()]
                
                data = {
                    "tr": tr_val,
                    "tr_ascii": tr_ascii_val,
                    "meanings": [{
                        "en": en_val,
                        "pos": pos_val,
                        "frequency": freq,
                        "semantic_class": semantic_class,
                        "domain": domain_list
                    }]
                }

            # 2. Fiil Kökleri (verb_roots)
            elif target_col == 'verb_roots':
                data = {
                    "tr": request.POST.get('tr', '').strip(),
                    "en": request.POST.get('en', '').strip(),
                    "type": request.POST.get('type', 'regular'),
                    "category": request.POST.get('category', '').strip()
                }

            # 3. İsim Kökleri (noun_roots)
            elif target_col == 'noun_roots':
                en_val = request.POST.get('en', '').strip()
                en_plural = request.POST.get('en_plural', '').strip() or (en_val + 's')
                
                data = {
                    "tr": request.POST.get('tr', '').strip(),
                    "en": en_val,
                    "en_plural": en_plural,
                    "category": request.POST.get('category', 'noun'),
                    "vowel_type": request.POST.get('vowel_type', '')
                }

            # 4. Türkçe Düzensiz Kökler
            elif target_col == 'turkish_irregular_roots':
                data = {
                    "tr": request.POST.get('tr', '').strip(),
                    "en": request.POST.get('en', '').strip(),
                    "type": request.POST.get('type', '').strip()
                }

            # 5. Düzensiz Fiiller (irregular_verbs)
            elif target_col == 'irregular_verbs':
                data = {
                    "base": request.POST.get('base', '').strip(),
                    "past": request.POST.get('past', '').strip(),
                    "past_participle": request.POST.get('past_participle', '').strip()
                }
                present_part = request.POST.get('present_participle', '').strip()
                if present_part:
                    data["present_participle"] = present_part

            # 6. Yardımcı Fiiller (auxiliary_verbs)
            elif target_col == 'auxiliary_verbs':
                forms_str = request.POST.get('forms', '').strip()
                forms_list = [f.strip() for f in forms_str.split(',') if f.strip()]
                
                data = {
                    "base": request.POST.get('base', '').strip(),
                    "forms": forms_list
                }

            # 7. Article Kuralları
            elif target_col == 'article_rules':
                data = {
                    "id": request.POST.get('id', '').strip(),
                    "pattern": request.POST.get('pattern', '').strip(),
                    "description": request.POST.get('description', '').strip()
                }

            # 8. Dilbilgisi Kuralları
            elif target_col == 'grammar_rules':
                data = {
                    "id": request.POST.get('id', '').strip(),
                    "language": request.POST.get('language', '').strip(),
                    "description": request.POST.get('description', '').strip()
                }

            # 9. N-Grams
            elif target_col == 'ngrams':
                context_str = request.POST.get('context', '').strip()
                context_list = [c.strip() for c in context_str.split(',') if c.strip()]
                
                prob_val = request.POST.get('prob', '0.0')
                try:
                    prob_val = float(prob_val)
                except:
                    prob_val = 0.0
                
                n_val = request.POST.get('n', '2')
                try:
                    n_val = int(n_val)
                except:
                    n_val = 2
                
                data = {
                    "n": n_val,
                    "context": context_list,
                    "next_token": request.POST.get('next_token', '').strip(),
                    "prob": prob_val
                }

            # 10. Anlam Kuralları
            elif target_col == 'semantic_rules':
                data = {
                    "id": request.POST.get('id', '').strip(),
                    "pattern": request.POST.get('pattern', '').strip(),
                    "description": request.POST.get('description', '').strip()
                }

            # 11. Eşdizimler (collocations)
            elif target_col == 'collocations':
                freq_val = request.POST.get('frequency', '0')
                try:
                    freq_val = int(freq_val)
                except:
                    freq_val = 0
                
                strength_val = request.POST.get('strength', '0.0')
                try:
                    strength_val = float(strength_val)
                except:
                    strength_val = 0.0
                
                data = {
                    "word1": request.POST.get('word1', '').strip(),
                    "word2": request.POST.get('word2', '').strip(),
                    "pattern": request.POST.get('pattern', '').strip(),
                    "frequency": freq_val,
                    "strength": strength_val
                }
                
                example_tr = request.POST.get('example_tr', '').strip()
                example_en = request.POST.get('example_en', '').strip()
                if example_tr:
                    data["example_tr"] = example_tr
                if example_en:
                    data["example_en"] = example_en

            # 12. Zaman Ekleri
            elif target_col == 'tense_suffixes':
                data = {
                    "tense": request.POST.get('tense', '').strip(),
                    "suffix": request.POST.get('suffix', '').strip(),
                    "description": request.POST.get('description', '').strip()
                }

            # 13. Kişi Ekleri
            elif target_col == 'person_suffixes':
                suffixes_str = request.POST.get('suffixes', '').strip()
                suffixes_list = [s.strip() for s in suffixes_str.split(',') if s.strip()]
                
                data = {
                    "person": request.POST.get('person', '').strip(),
                    "suffixes": suffixes_list,
                    "english_pronoun": request.POST.get('english_pronoun', '').strip()
                }

            # 14. Hal Ekleri
            elif target_col == 'case_suffixes':
                suffixes_str = request.POST.get('suffixes', '').strip()
                suffixes_list = [s.strip() for s in suffixes_str.split(',') if s.strip()]
                
                data = {
                    "case": request.POST.get('case', '').strip(),
                    "suffixes": suffixes_list,
                    "english_prep": request.POST.get('english_prep', '').strip()
                }

            # 15. İyelik Ekleri
            elif target_col == 'possessive_suffixes':
                suffixes_str = request.POST.get('suffixes', '').strip()
                suffixes_list = [s.strip() for s in suffixes_str.split(',') if s.strip()]
                
                data = {
                    "person": request.POST.get('person', '').strip(),
                    "suffixes": suffixes_list,
                    "english": request.POST.get('english', '').strip()
                }

            # 16. Çoğul Ekleri
            elif target_col == 'plural_suffixes':
                suffixes_str = request.POST.get('suffixes', '').strip()
                suffixes_list = [s.strip() for s in suffixes_str.split(',') if s.strip()]
                
                data = {
                    "suffixes": suffixes_list,
                    "english_suffix": request.POST.get('english_suffix', '').strip()
                }

            # 17. Olumsuzluk Ekleri
            elif target_col == 'negation_suffixes':
                suffixes_str = request.POST.get('suffixes', '').strip()
                suffixes_list = [s.strip() for s in suffixes_str.split(',') if s.strip()]
                
                data = {
                    "tag": request.POST.get('tag', '').strip(),
                    "suffixes": suffixes_list,
                    "description": request.POST.get('description', '').strip()
                }

            # 18. Ek-Fiil
            elif target_col == 'copula_suffixes':
                suffixes_str = request.POST.get('suffixes', '').strip()
                suffixes_list = [s.strip() for s in suffixes_str.split(',') if s.strip()]
                
                data = {
                    "tense": request.POST.get('tense', '').strip(),
                    "suffixes": suffixes_list,
                    "description": request.POST.get('description', '').strip()
                }

            # 19. Geniş Zaman İstisnaları
            elif target_col == 'aorist_irregular_verbs':
                data = {
                    "tr": request.POST.get('tr', '').strip(),
                    "stem": request.POST.get('stem', '').strip(),
                    "aorist_suffix": request.POST.get('aorist_suffix', '').strip()
                }

            # 20. Ünlü Uyumu İstisnaları
            elif target_col == 'vowel_harmony_exceptions':
                data = {
                    "tr": request.POST.get('tr', '').strip(),
                    "note": request.POST.get('note', '').strip()
                }

            # 21. Ünsüz Değişimi İstisnaları
            elif target_col == 'consonant_mutation_exceptions':
                data = {
                    "tr": request.POST.get('tr', '').strip(),
                    "mutated": request.POST.get('mutated', '').strip(),
                    "note": request.POST.get('note', '').strip()
                }

            # 22. Ünlü Düşmesi Kelimeleri
            elif target_col == 'vowel_drop_words':
                data = {
                    "tr": request.POST.get('tr', '').strip(),
                    "stem": request.POST.get('stem', '').strip(),
                    "note": request.POST.get('note', '').strip()
                }

            # 23. Kaynaştırma İstisnaları
            elif target_col == 'buffer_consonant_exceptions':
                data = {
                    "tr": request.POST.get('tr', '').strip(),
                    "buffer": request.POST.get('buffer', '').strip(),
                    "note": request.POST.get('note', '').strip()
                }

            # 24. Soru Ekleri
            elif target_col == 'question_particles':
                variants_str = request.POST.get('variants', '').strip()
                variants_list = [v.strip() for v in variants_str.split(',') if v.strip()]
                
                data = {
                    "particle": request.POST.get('particle', '').strip(),
                    "variants": variants_list
                }

            # 25. Edatlar
            elif target_col == 'postpositions':
                data = {
                    "tr": request.POST.get('tr', '').strip(),
                    "english": request.POST.get('english', '').strip(),
                    "type": request.POST.get('type', 'postposition')
                }

            # 26. Bağlaçlar
            elif target_col == 'conjunctions':
                data = {
                    "tr": request.POST.get('tr', '').strip(),
                    "english": request.POST.get('english', '').strip(),
                    "type": request.POST.get('type', '').strip()
                }

            # 27. Fonoloji Kuralları
            elif target_col == 'phonology_rules':
                data = {
                    "id": request.POST.get('id', '').strip(),
                    "pattern": request.POST.get('pattern', '').strip(),
                    "description": request.POST.get('description', '').strip()
                }

            # Veritabanına kaydet
            if data:
                success, msg = insert_document(target_col, data)
                if success:
                    messages.success(request, f"✓ Kayıt başarıyla eklendi (ID: {msg})")

                    if reload_engine():
                        messages.info(request, "ℹ Çeviri motoru verileri güncelledi")
                else:
                    messages.error(request, f"❌ Veritabanı Hatası: {msg}")
            else:
                messages.warning(request, "⚠ Eksik veri veya geçersiz seçim")

            return redirect('manage')

        # --- B) JSON YÜKLEME ---
        elif action == 'upload_json':
            target_col = request.POST.get('target_collection')
            json_file = request.FILES.get('json_file')

            if target_col and json_file:
                try:
                    file_data = json.load(json_file)
                    success, msg = insert_many_documents(target_col, file_data)

                    if success:
                        messages.success(request, f"✓ '{target_col}' tablosuna yüklendi: {msg}")

                        if reload_engine():
                            messages.info(request, "ℹ Çeviri motoru verileri güncelledi")
                    else:
                        messages.error(request, f"❌ Yükleme Hatası: {msg}")

                except json.JSONDecodeError:
                    messages.error(request, "❌ Dosya geçerli bir JSON değil")
                except Exception as e:
                    messages.error(request, f"❌ Hata: {str(e)}")
            else:
                messages.error(request, "⚠ Lütfen bir tablo seçin ve dosya yükleyin")

            return redirect('manage')

        # --- C) SİLME ---
        elif action == 'delete':
            col_name = request.POST.get('collection')
            item_id = request.POST.get('item_id')

            if delete_document(col_name, item_id):
                messages.success(request, "✓ Kayıt silindi")

                reload_engine()
            else:
                messages.error(request, "❌ Silme işlemi başarısız")

            return redirect('manage')

        # --- D) ARAMA ---
        elif action == 'search':
            query = request.POST.get('search_query', '').strip()
            results = []

            if query:
                cols = ['words', 'verb_roots', 'noun_roots', 'irregular_verbs', 'collocations']

                for col in cols:
                    try:
                        cursor = db[col].find({
                            "$or": [
                                {"tr": {"$regex": query, "$options": "i"}},
                                {"en": {"$regex": query, "$options": "i"}},
                                {"en_singular": {"$regex": query, "$options": "i"}},
                                {"base": {"$regex": query, "$options": "i"}},
                                {"word1": {"$regex": query, "$options": "i"}}
                            ]
                        }).limit(5)

                        for doc in cursor:
                            summary = "Detay yok"

                            if 'tr' in doc and 'meanings' in doc:  # words
                                first = doc['meanings'][0] if doc['meanings'] else {}
                                summary = f"{doc['tr']} → {first.get('en', '?')}"
                            elif 'tr' in doc and 'en' in doc:  # verb_roots
                                summary = f"{doc['tr']} → {doc['en']}"
                            elif 'tr' in doc and 'en_singular' in doc:  # noun_roots
                                summary = f"{doc['tr']} → {doc['en_singular']}"
                            elif 'base' in doc:  # irregular_verbs
                                summary = f"{doc['base']} (Düzensiz Fiil)"
                            elif 'word1' in doc:  # collocations
                                summary = f"{doc['word1']} + {doc.get('word2', '')}"

                            results.append({
                                'collection': col,
                                'id': str(doc['_id']),
                                'summary': summary
                            })
                    except:
                        continue

            context['search_results'] = results

    return render(request, "management.html", context)

def export_db_to_excel(request):
    """
    MongoDB'deki tanımlı tüm koleksiyonları okur ve tek bir Excel dosyasında,
    her koleksiyon ayrı bir sayfa (sheet) olacak şekilde dışa aktarır.
    """
    # 1. Yetki ve Veritabanı Kontrolü (İsterseniz login_required ekleyebilirsiniz)
    db = get_mongo_db()
    if db is None:
        return HttpResponse("MongoDB bağlantısı bulunamadı.", status=500)

    # 2. Dışa aktarılacak koleksiyon listesi
    # (management.html'deki listeyle aynı sırayı takip ediyoruz)
    collections = [
        "words",
        "verb_roots",
        "noun_roots",
        "turkish_irregular_roots",
        "irregular_verbs",
        "auxiliary_verbs",
        "article_rules",
        "grammar_rules",
        "ngrams",
        "semantic_rules",
        "collocations",
        "tense_suffixes",
        "person_suffixes",
        "case_suffixes",
        "possessive_suffixes",
        "plural_suffixes",
        "negation_suffixes",
        "copula_suffixes",
        "aorist_irregular_verbs",
        "vowel_harmony_exceptions",
        "consonant_mutation_exceptions",
        "vowel_drop_words",
        "buffer_consonant_exceptions",
        "question_particles",
        "postpositions",
        "conjunctions",
        "phonology_rules"
    ]

    # 3. Excel dosyasını bellekte (RAM) oluştur
    output = io.BytesIO()
    
    # Pandas Excel Writer başlat (Motor: openpyxl)
    with pd.ExcelWriter(output, engine='openpyxl') as writer:
        data_found = False
        
        for col_name in collections:
            # Koleksiyondan veriyi çek (_id hariç, çünkü ObjectId excel'de çirkin durur)
            try:
                cursor = db[col_name].find({}, {"_id": 0})
                data = list(cursor)
                
                # Sheet ismi Excel'de max 31 karakterdir
                sheet_name = col_name[:31]

                if data:
                    # JSON listesini DataFrame'e çevir
                    df = pd.DataFrame(data)
                    
                    # Eğer veri içinde liste/dict varsa string'e çevir (Hücreye sığması için)
                    for column in df.columns:
                        df[column] = df[column].apply(lambda x: str(x) if isinstance(x, (list, dict)) else x)
                        
                    df.to_excel(writer, sheet_name=sheet_name, index=False)
                    data_found = True
                else:
                    # Boş koleksiyon için bilgi notu içeren sayfa oluştur
                    df = pd.DataFrame({'Durum': ['Bu koleksiyonda henüz veri yok.']})
                    df.to_excel(writer, sheet_name=sheet_name, index=False)
            except Exception as e:
                # Hata olursa logla ama işlemi durdurma, diğer sayfaya geç
                print(f"Hata ({col_name}): {e}")
                continue

    # 4. Dosyayı indirme formatına hazırla
    output.seek(0)
    
    timestamp = datetime.now().strftime('%Y-%m-%d_%H-%M')
    filename = f"translator_db_backup_{timestamp}.xlsx"
    
    response = HttpResponse(
        output,
        content_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    )
    response['Content-Disposition'] = f'attachment; filename="{filename}"'

    return response
