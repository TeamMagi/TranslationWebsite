# translator/views.py

from django.shortcuts import render, redirect
from django.contrib import messages
import json
import os
import sys

# --- 1. MONGO API IMPORT ---
try:
    from translator.mongo_api import (
        insert_document,
        delete_document,
        get_mongo_db,
        insert_many_documents
    )
except ImportError:
    # Yedek importlar
    from .mongo_api import (
        insert_document,
        delete_document,
        get_mongo_db,
        insert_many_documents
    )

# --- 2. MOTORU VE BEKÇİYİ IMPORT ET ---
try:
    from translator.services.orchestrator import TranslatorEngine
except ImportError:
    from .services.orchestrator import TranslatorEngine

# --- 3. ANA SAYFA (Çeviri) ---
def translation_page(request):
    translation_result = None
    
    if request.method == "POST":
        text_input = request.POST.get("text_input", "").strip()
        if text_input:
            # Singleton Motoru Çağır
            engine = TranslatorEngine.get_instance()
            
            # Çeviri yap (İçinde zaten Bekçi otomatik çalışıyor)
            translation_result = engine.translate(text_input)

    return render(request, "translation.html", {"result": translation_result})

# --- 4. YÖNETİM SAYFASI (Akıllı Kontrol Eklendi) ---
def data_management(request):
    context = {}
    
    # Motorun örneğini al (Bekçiyi kullanmak için)
    engine = TranslatorEngine.get_instance()
    bekci = engine.corrector  # Bizim meşhur MongoDenetleyici

    if request.method == "POST":
        action = request.POST.get("action")

        # --- A) YENİ VERİ EKLEME (AKILLI KONTROL BURADA) ---
        if action == "add":
            collection = request.POST.get("collection")
            key = request.POST.get("key")      # Örn: 'tr'
            value = request.POST.get("value")  # Örn: 'koşuyorun' (Hatalı)
            
            # Diğer alanları topla (en, type vb.)
            extra_data = {}
            for k, v in request.POST.items():
                if k not in ["csrfmiddlewaretoken", "action", "collection", "key", "value"]:
                    if v.strip():
                        extra_data[k] = v.strip()

            if collection and key and value:
                document = {key: value.strip()}
                document.update(extra_data)

                # --- KRİTİK NOKTA: BEKÇİ KONTROLÜ ---
                # Sadece Türkçe kelime ekliyorsak (words, roots vb.) denetim yapalım
                if key == "tr" and bekci:
                    durum, sonuc, oran = bekci.denetle(value)
                    
                    if durum == "DOGRU":
                        # Kelime zaten var!
                        messages.warning(request, f"⚠ EKLEME REDDEDİLDİ: '{value}' veritabanında zaten kayıtlı!")
                    
                    elif durum == "ONERI":
                        # Kelime çok benziyor (Muhtemelen typo)
                        messages.error(request, f"⛔ HATA: '{value}' kelimesini ekleyemedim. Çünkü veritabanında buna çok benzeyen '{sonuc}' (%{oran}) var. Yanlış yazmış olabilir misin?")
                    
                    else:
                        # Kelime yeni, sorun yok. EKLE.
                        res = insert_document(collection, document)
                        if res:
                            messages.success(request, f"✅ Başarıyla eklendi: {value}")
                            # Bekçiye de yeni kelimeyi öğret ki RAM'e alsın (Reset atana kadar)
                            bekci.yeni_kelime_ogren(value)
                        else:
                            messages.error(request, "Veritabanı hatası.")
                else:
                    # Türkçe kelime değilse (örn: kural) direkt ekle
                    res = insert_document(collection, document)
                    if res:
                        messages.success(request, "Veri eklendi.")
                    else:
                        messages.error(request, "Ekleme başarısız.")

        # --- B) VERİ SİLME ---
        elif action == "delete":
            collection = request.POST.get("collection")
            doc_id = request.POST.get("doc_id")
            if delete_document(collection, doc_id):
                messages.success(request, "Kayıt silindi.")
            else:
                messages.error(request, "Silme başarısız.")
        
        # --- C) JSON YÜKLEME ---
        elif action == "upload_json":
            collection = request.POST.get("collection")
            json_file = request.FILES.get("json_file")
            json_text = request.POST.get("json_text")
            
            data_list = []
            try:
                if json_file:
                    data_list = json.load(json_file)
                elif json_text:
                    data_list = json.loads(json_text)
                
                if not isinstance(data_list, list):
                    data_list = [data_list]
                
                count = insert_many_documents(collection, data_list)
                messages.success(request, f"{count} kayıt başarıyla yüklendi.")
                
                # Toplu yüklemede sistemi tazelemek iyi olur
                engine.reload_data(None)
                
            except Exception as e:
                messages.error(request, f"JSON Hatası: {e}")

    # --- D) ARAMA / LİSTELEME ---
    # Bu kısım mevcut verileri ekranda göstermek için
    search_query = request.GET.get("q", "")
    selected_col = request.GET.get("collection", "words")
    
    results = []
    if search_query:
        db = get_mongo_db()
        if db is not None:
            # Seçili koleksiyonda ara
            cols_to_search = [selected_col] if selected_col else ["words", "verb_roots", "noun_roots"]
            
            for col_name in cols_to_search:
                if col_name in db.list_collection_names():
                    try:
                        # Basit regex araması
                        cursor = db[col_name].find({
                            "$or": [
                                {"tr": {"$regex": search_query, "$options": "i"}},
                                {"en": {"$regex": search_query, "$options": "i"}},
                                {"word1": {"$regex": search_query, "$options": "i"}}
                            ]
                        }).limit(10)
                        
                        for doc in cursor:
                            # Özet bilgi oluştur
                            summary = str(doc)
                            if 'tr' in doc: summary = f"{doc['tr']} -> {doc.get('en','?')}"
                            elif 'word1' in doc: summary = f"{doc['word1']} + {doc.get('word2','')}"
                            
                            results.append({
                                'collection': col_name,
                                'id': str(doc['_id']),
                                'summary': summary
                            })
                    except:
                        pass

    context = {
        'search_results': results,
        'selected_collection': selected_col,
        'last_query': search_query
    }

    return render(request, "management.html", context)