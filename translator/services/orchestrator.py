# translator/services/orchestrator.py

import logging

from django.conf import settings

logger = logging.getLogger(__name__)


class TranslatorEngine:
    """
    Hibrit orchestrator:
      1) Önce Prolog (kural tabanlı) çeviri denenir.
      2) Prolog tatmin edici bir sonuç veremezse AI modele düşülür.
      
    MongoDB entegrasyonu:
      - PrologService'e mongo_api modülü geçirilir
      - Başlangıçta MongoDB'den veri çekilir ve Prolog KB'ye yüklenir
    """

    _instance = None

    def __init__(self, mongo_api=None) -> None:
        """
        Args:
            mongo_api: mongo_api modülü (MongoDB bağlantısı için)
        """
        logger.info("=" * 70)
        logger.info("⚙️  HİBRİT ÇEVİRİ MOTORU BAŞLATILIYOR")
        logger.info("=" * 70)
        
        # Servisleri import et
        try:
            from .prolog_service import PrologService
            from .ai_service import AIModelService
        except ImportError:
            # Relative import başarısızsa absolute dene
            from translator.services.prolog_service import PrologService
            from translator.services.ai_service import AIModelService
        
        # MongoDB bağlantısını Prolog'a geç
        logger.info("\n[1/2] Prolog katmanı başlatılıyor...")
        self.prolog = PrologService(mongo_api=mongo_api)
        
        logger.info("\n[2/2] AI katmanı başlatılıyor...")
        self.ai = AIModelService()
        
        logger.info("\n✓ Hibrit motor hazır!")
        logger.info("=" * 70 + "\n")

    @classmethod
    def get_instance(cls, mongo_api=None) -> "TranslatorEngine":
        """
        Singleton pattern - Motor sadece bir kez başlatılır.
        """
        if cls._instance is None:
            cls._instance = cls(mongo_api=mongo_api)
        return cls._instance

    # -------------------------------------------------------------- #
    # Dışarıdan çağrılan asıl fonksiyon
    # -------------------------------------------------------------- #
    def translate(self, text: str):
        """
        Hibrit çeviri yapar:
        1. Önce Prolog dener
        2. Başarısızsa AI'ya düşer
        
        Returns:
            dict: {
                "translation": str,
                "details": dict | None,
                "candidates": list | None
            }
        """
        text = (text or "").strip()
        if not text:
            return {"translation": "", "details": None, "candidates": None}

        logger.info(f"\n{'='*70}")
        logger.info(f"Çeviri İsteği: '{text}'")
        logger.info(f"{'='*70}")

        # 1) Prolog katmanı
        # DÜZELTME (Faz 2): Eskiden "çeviri metninde 'başarısız'/'yapılamadı'
        # geçiyor mu" diye STRING KOKLANIYORDU - bu, içinde tesadüfen bu
        # kelimeler geçen meşru bir çeviriyi de bastırabilirdi. Artık
        # PrologService.translate() Prolog'un kendi güven skorunu (cevir/4,
        # Faz 1'in an/5 skorlarından hesaplanır) döndürüyor; karar buna göre
        # veriliyor.
        logger.info("[Katman 1] Prolog deniyor...")
        prolog_result = self.prolog.translate(text)

        prolog_high = getattr(settings, "PROLOG_CONFIDENCE_HIGH", 75)

        if prolog_result and prolog_result.get("translation"):
            confidence = prolog_result.get("confidence", 0)
            tr = str(prolog_result["translation"])
            if confidence >= prolog_high:
                logger.info(f"✓ Prolog sonucu kullanıldı (confidence={confidence}): '{tr}'")
                return prolog_result
            else:
                logger.info(f"⚠ Prolog güveni yetersiz (confidence={confidence} < {prolog_high}), AI'ya düşülüyor: '{tr}'")
        else:
            logger.info("⚠ Prolog çözüm bulamadı")

        # 2) AI katmanı
        logger.info("[Katman 2] AI modele düşülüyor...")
        ai_result = self.ai.translate(text)
        
        if ai_result and ai_result.get("translation"):
            logger.info(f"✓ AI sonucu kullanıldı: '{ai_result['translation']}'")
            return ai_result
        else:
            logger.warning("⚠ AI de sonuç üretemedi")

        # 3) Her iki katman da başarısız
        logger.warning("❌ Hiçbir katmandan geçerli sonuç alınamadı.")
        return {
            "translation": "Çeviri yapılamadı. Lütfen daha basit bir cümle deneyin.",
            "details": {"error": "Tüm katmanlar başarısız"},
            "candidates": None,
        }

    # -------------------------------------------------------------- #
    # Debug/İstatistik Fonksiyonları
    # -------------------------------------------------------------- #
    def get_statistics(self):
        """
        Motor istatistiklerini döndürür (debug için).
        """
        stats = {
            "prolog_loaded": self.prolog.loaded,
            "ai_loaded": (self.ai.model is not None),
        }
        
        if self.prolog.loaded:
            stats["prolog_facts"] = self.prolog.get_statistics()
        
        return stats

    def reload_data(self, mongo_api):
        """
        MongoDB verilerini yeniden yükler (veri güncellendiğinde).
        """
        logger.info("=" * 70)
        logger.info("🔄 VERİLER YENİDEN YÜKLENİYOR")
        logger.info("=" * 70)
        try:
            from .prolog_service import PrologService
        except ImportError:
            from translator.services.prolog_service import PrologService
        
        # Yeni Prolog servisi oluştur ve mevcut instance'ı güncelle
        self.prolog = PrologService(mongo_api=mongo_api)
        
        if self.prolog.loaded:
            logger.info("✓ Veriler başarıyla yeniden yüklendi")
            logger.info("=" * 70)
        else:
            logger.error("❌ Veriler yüklenirken hata oluştu")
            logger.info("=" * 70)
            raise Exception("Prolog verileri yüklenemedi")