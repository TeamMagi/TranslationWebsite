import sys
from pymongo import MongoClient
from pymongo.errors import ConnectionFailure, ServerSelectionTimeoutError
from bson.objectid import ObjectId

# =============================================================================
# AYARLAR (setup_mongodb.py ile uyumlu)
# =============================================================================
MONGO_URI = "mongodb://localhost:27017/"
DB_NAME = "translator_db" 

# =============================================================================
# BAĞLANTI YÖNETİMİ
# =============================================================================

def get_mongo_client():
    """MongoDB istemcisi oluşturur ve bağlantıyı test eder."""
    try:
        client = MongoClient(MONGO_URI, serverSelectionTimeoutMS=3000)
        # Bağlantıyı test et (Ping)
        client.admin.command('ping')
        return client
    except (ConnectionFailure, ServerSelectionTimeoutError) as e:
        print(f"[CRITICAL] MongoDB'ye bağlanılamadı: {e}")
        return None

def get_mongo_db():
    """Veritabanı objesini döndürür."""
    client = get_mongo_client()
    if client:
        return client[DB_NAME]
    return None

def get_mongo_collection(collection_name):
    """Belirli bir koleksiyonu güvenli bir şekilde döndürür."""
    db = get_mongo_db()
    if db is not None:
        return db[collection_name]
    return None

# =============================================================================
# CRUD İŞLEMLERİ (Web Arayüzü / Views.py İçin)
# =============================================================================

def insert_document(collection_name, data):
    """
    Tek bir kayıt ekler. (Management paneli 'Yeni Ekle' sekmesi için)
    Dönüş: (success: bool, message: str)
    """
    try:
        col = get_mongo_collection(collection_name)
        if col is None:
            return False, "Veritabanı bağlantısı yok. MongoDB çalışıyor mu?"
            
        result = col.insert_one(data)
        return True, str(result.inserted_id)
    except Exception as e:
        return False, str(e)

def insert_many_documents(collection_name, data_list):
    """
    Toplu kayıt ekler. (Management paneli 'JSON Yükle' sekmesi için)
    Dönüş: (success: bool, message: str)
    """
    try:
        col = get_mongo_collection(collection_name)
        if col is None:
            return False, "Veritabanı bağlantısı yok."
        
        if not isinstance(data_list, list):
            return False, "Veri formatı hatalı: JSON içeriği bir liste [...] olmalı."
            
        if not data_list:
            return False, "Eklenecek veri listesi boş."

        result = col.insert_many(data_list)
        return True, f"{len(result.inserted_ids)} kayıt başarıyla eklendi."
    except Exception as e:
        return False, f"Toplu ekleme hatası: {str(e)}"

def delete_document(collection_name, doc_id):
    """
    ID'ye göre kayıt siler.
    """
    try:
        col = get_mongo_collection(collection_name)
        if col is None:
            return False
            
        # MongoDB _id'si ObjectId formatındadır, string'i çevirmemiz gerek
        result = col.delete_one({'_id': ObjectId(doc_id)})
        return result.deleted_count > 0
    except Exception as e:
        print(f"[DELETE ERROR] Silme hatası: {e}")
        return False

# =============================================================================
# ÇEVİRİ MOTORU İÇİN YARDIMCI FONKSİYONLAR (Engine.py İçin)
# =============================================================================

def find_word(word, collection_name="words"):
    """
    Kelime arama fonksiyonu. 
    Hem Türkçe karakterli (tr) hem de ASCII (tr_ascii) alanlarında arama yapar.
    """
    try:
        col = get_mongo_collection(collection_name)
        if col is None:
            return None
            
        # Case-insensitive (büyük/küçük harf duyarsız) tam eşleşme
        query = {
            "$or": [
                {"tr": {"$regex": f"^{word}$", "$options": "i"}},
                {"tr_ascii": {"$regex": f"^{word}$", "$options": "i"}},
                {"en": {"$regex": f"^{word}$", "$options": "i"}}, # İngilizce arama desteği de ekledim
                {"base": {"$regex": f"^{word}$", "$options": "i"}} # Düzensiz fiiller için
            ]
        }
        return col.find_one(query)
    except Exception as e:
        print(f"[FIND ERROR] Kelime arama hatası: {e}")
        return None

def find_collocations(word):
    """
    Bir kelimeyle ilişkili eşdizimleri (collocations) getirir.
    """
    try:
        col = get_mongo_collection("collocations")
        if col is None:
            return []
            
        # word1 veya word2 alanında bu kelime geçiyor mu?
        query = {
            "$or": [
                {"word1": {"$regex": f"^{word}$", "$options": "i"}},
                {"word2": {"$regex": f"^{word}$", "$options": "i"}}
            ]
        }
        return list(col.find(query))
    except Exception as e:
        print(f"[COLLOCATION ERROR] Eşdizim hatası: {e}")
        return []