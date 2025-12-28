from django.shortcuts import render, redirect
from django.contrib import messages
import json
import os
import sys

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
                print("✓ MongoDB bağlantısı başarılı")
                collections = db.list_collection_names()
                print(f"  Mevcut koleksiyonlar: {', '.join(collections)}")
            else:
                print("⚠ MongoDB bağlantısı yok - Sadece AI kullanılabilir")
            
            # Motoru mongo_api modülü ile başlat
            engine_instance = TranslatorEngine(mongo_api=mongo_api_module)
            
            print("="*70 + "\n")
            
        except Exception as e:
            print(f"\n❌ KRİTİK HATA: Motor başlatılamadı: {e}")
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
        except:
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
                # Motor çalışıyorsa çeviriyi yap
                try:
                    result = engine.translate(text_input)
                    context['result'] = result
                    
                    # Kaynak bilgisini ekle (Prolog mu AI mi?)
                    if result.get('details'):
                        source = result['details'].get('source', 'Bilinmiyor')
                        context['source'] = source
                        
                except Exception as e:
                    print(f"Çeviri hatası: {e}")
                    context['result'] = {
                        "translation": f"Çeviri hatası: {str(e)}",
                        "details": None,
                        "candidates": []
                    }
                    messages.error(request, "Çeviri sırasında bir hata oluştu.")
            else:
                # Motor çalışmıyorsa hata dön
                context['result'] = {
                    "translation": "Sistem hatası: Çeviri motoru aktif değil.",
                    "details": None,
                    "candidates": []
                }
                messages.error(request, "Çeviri motoru yüklenemedi. Lütfen sunucu loglarını kontrol edin.")
            
            # Kullanıcının yazdığı metin kaybolmasın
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

        # --- A) TEKLİ VERİ EKLEME ---
        if action == 'add_single':
            target_col = request.POST.get('target_collection')
            data = {}

            # 1. Kelimeler ve Kökler
            if target_col in ['words', 'verb_roots', 'noun_roots']:
                tr_val = request.POST.get('tr')
                en_val = request.POST.get('en')
                type_val = request.POST.get('type')
                cat_val = request.POST.get('category')

                if target_col == 'words':
                    # words koleksiyonu yapısı
                    freq = request.POST.get('frequency', 10)
                    try:
                        freq = int(freq)
                    except:
                        freq = 10
                    
                    data = {
                        "tr": tr_val,
                        "meanings": [{
                            "en": en_val,
                            "pos": type_val,
                            "frequency": freq,
                            "semantic_class": cat_val
                        }]
                    }
                
                elif target_col == 'verb_roots':
                    # verb_roots koleksiyonu yapısı
                    data = {
                        "tr": tr_val,
                        "en": en_val,
                        "category": cat_val
                    }
                
                elif target_col == 'noun_roots':
                    # noun_roots koleksiyonu yapısı
                    en_plural = request.POST.get('en_plural', en_val + 's')
                    data = {
                        "tr": tr_val,
                        "en_singular": en_val,
                        "en_plural": en_plural,
                        "category": "noun",
                        "semantic": cat_val
                    }

            # 2. Düzensiz Fiiller
            elif target_col == 'irregular_verbs':
                data = {
                    "base": request.POST.get('base'),
                    "past": request.POST.get('past'),
                    "past_participle": request.POST.get('past_participle')
                }

            # 3. Eşdizimler
            elif target_col == 'collocations':
                strength = request.POST.get('strength', 50)
                try:
                    strength = int(strength)
                except:
                    strength = 50
                
                data = {
                    "word1": request.POST.get('word1'),
                    "word2": request.POST.get('word2'),
                    "strength": strength
                }

            # 4. Ekler
            elif target_col in ['tense_suffixes', 'case_suffixes', 'possessive_suffixes', 'plural_suffixes']:
                name_val = request.POST.get('suffix_name')
                suffixes_str = request.POST.get('suffixes_list')
                english_val = request.POST.get('english_equiv')
                
                suffixes_list = [s.strip() for s in suffixes_str.split(',') if s.strip()]

                if target_col == 'case_suffixes':
                    data = {"case": name_val, "suffixes": suffixes_list, "english_prep": english_val}
                elif target_col == 'tense_suffixes':
                    data = {"tense": name_val, "suffix": suffixes_list[0] if suffixes_list else "", "description": english_val}
                elif target_col == 'plural_suffixes':
                    data = {"suffixes": suffixes_list, "english_suffix": english_val}
                elif target_col == 'possessive_suffixes':
                    data = {"person": name_val, "suffixes": suffixes_list, "english": english_val}

            # Veritabanına kaydet
            if data:
                success, msg = insert_document(target_col, data)
                if success:
                    messages.success(request, f"✓ Kayıt başarıyla eklendi (ID: {msg})")
                    
                    # Veri eklendikten sonra motoru yeniden yükle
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
                        
                        # Veri eklendikten sonra motoru yeniden yükle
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
                
                # Veri silindikten sonra motoru yeniden yükle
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