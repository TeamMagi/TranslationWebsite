import difflib
import pymongo
import string
import logging
import re

# Projenin kendi ayarlarını çekiyoruz (Hata olursa varsayılanı kullanır)
try:
    from translator.mongo_api import MONGO_URI, DB_NAME
except ImportError:
    MONGO_URI = "mongodb://localhost:27017/"
    DB_NAME = "translator_db"

logger = logging.getLogger(__name__)

class MongoDenetleyici:
    def __init__(self):
        """
        Başlarken MongoDB'ye bağlanır ve kelime havuzunu RAM'e yükler.
        """
        self.sozluk = set() # Hızlı arama için Set yapısı
        
        logger.info("🔌 [Bekçi] Veritabanı bağlantısı kuruluyor...")
        try:
            self.client = pymongo.MongoClient(MONGO_URI, serverSelectionTimeoutMS=3000)
            self.db = self.client[DB_NAME]
            
            # Yeni öğrenilen kelimeler buraya kaydedilecek
            self.custom_collection = self.db["spelling_custom"]
            
            # Verileri yükle
            self.verileri_yukle()
            
        except Exception as e:
            logger.error(f"❌ [HATA] Bekçi veritabanına erişemedi: {e}")
            # Hata olsa bile boş set ile devam et, sistemi çökertme
            self.sozluk = set()

    def verileri_yukle(self):
        """
        Mevcut 'words', 'verb_roots' ve 'noun_roots' tablolarını okur.
        """
        # 1. Ana Kelimeler (words)
        if "words" in self.db.list_collection_names():
            # setup.py ile yüklenen kelimeleri çekiyoruz
            for doc in self.db["words"].find({}, {"tr": 1}):
                if doc.get("tr"): self.sozluk.add(self.temizle(doc["tr"]))

        # 2. Kökler (verb_roots, noun_roots) - Eğer varsa
        for col_name in ["verb_roots", "noun_roots"]:
            if col_name in self.db.list_collection_names():
                for doc in self.db[col_name].find({}, {"tr": 1}):
                    if doc.get("tr"): self.sozluk.add(self.temizle(doc["tr"]))

        # 3. Kendi öğrendikleri (spelling_custom)
        if "spelling_custom" in self.db.list_collection_names():
            for doc in self.custom_collection.find({}, {"kelime": 1}):
                if doc.get("kelime"): self.sozluk.add(doc["kelime"])

        # 4. Kritik Başlangıç Kelimeleri (DB boşsa sigorta)
        baslangic = ["koşuyorum", "geliyorum", "gidiyorum", "yapıyorum", "nasılsın", "merhaba", "çeviri"]
        for k in baslangic:
            self.sozluk.add(self.temizle(k))
            
        logger.info(f"✅ [Bekçi] Hazır! Hafızada {len(self.sozluk)} kelime var.")

    def temizle(self, kelime):
        """Noktalama işaretlerini atar, küçük harfe çevirir."""
        if not kelime: return ""
        return kelime.translate(str.maketrans('', '', string.punctuation)).lower().strip()

    def yeni_kelime_ogren(self, kelime):
        """Yeni bir kelimeyi veritabanına ekler."""
        temiz = self.temizle(kelime)
        if temiz and temiz not in self.sozluk:
            self.custom_collection.insert_one({"kelime": temiz})
            self.sozluk.add(temiz)
            logger.info(f"💾 [Bekçi] Yeni kelime öğrendi: {temiz}")

    def denetle(self, girilen_kelime):
        """
        Analiz yapar:
        Dönüş: ("DOGRU"|"ONERI"|"BILINMIYOR", "kelime", oran)
        """
        kelime = self.temizle(girilen_kelime)
        if not kelime: return "BOS", girilen_kelime, 0

        # A) Tam Eşleşme
        if kelime in self.sozluk:
            return "DOGRU", kelime, 100

        # B) Benzerlik (Fuzzy Logic)
        # %70 ve üzeri benzerleri getir
        matches = difflib.get_close_matches(kelime, self.sozluk, n=1, cutoff=0.70)
        
        if matches:
            tahmin = matches[0]
            oran = difflib.SequenceMatcher(None, kelime, tahmin).ratio() * 100
            
            # %85 ve üzeri benzerse ÖNERİ olarak döndür (Otomatik düzeltme için güvenli sınır)
            if oran >= 85: 
                return "ONERI", tahmin, int(oran)

        return "BILINMIYOR", kelime, 0