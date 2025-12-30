# Dosya Yolu: translator/services/orchestrator.py

import logging
import re
import sys

# --- BEKÇİ MODÜLÜNÜ ÇAĞIRIYORUZ ---
try:
    from translator.services.mongo_duzeltici import MongoDenetleyici
except ImportError:
    MongoDenetleyici = None

logger = logging.getLogger(__name__)

class TranslatorEngine:
    """
    Hibrit Çeviri Motoru:
      1. ADIM: Yazım Denetimi (Bekçi) -> Hatalı kelimeleri düzeltir.
      2. ADIM: Prolog (Kural Tabanlı) -> Gramer analizi yapar.
      3. ADIM: AI Model (MarianMT) -> Kalanları halleder.
    """
    _instance = None

    def __init__(self, mongo_api=None):
        logger.info("=" * 60)
        logger.info("⚙️  HİBRİT MOTOR BAŞLATILIYOR")
        logger.info("=" * 60)
        
        # 1. BEKÇİYİ (Düzelticiyi) Başlat
        self.corrector = None
        if MongoDenetleyici:
            try:
                self.corrector = MongoDenetleyici() # Veritabanını RAM'e yükler
                logger.info("✓ Bekçi (Spell Checker) devrede.")
            except Exception as e:
                logger.warning(f"⚠ Bekçi başlatılamadı: {e}")
        
        # 2. Diğer Servisleri Yükle
        try:
            from .prolog_service import PrologService
            from .ai_service import AIModelService
        except ImportError:
            from translator.services.prolog_service import PrologService
            from translator.services.ai_service import AIModelService

        logger.info("✓ Prolog servisi yükleniyor...")
        self.prolog = PrologService(mongo_api=mongo_api)
        
        logger.info("✓ AI servisi yükleniyor...")
        self.ai = AIModelService()
        
        logger.info("✅ SİSTEM HAZIR!\n")

    @classmethod
    def get_instance(cls, mongo_api=None):
        if cls._instance is None:
            cls._instance = cls(mongo_api=mongo_api)
        return cls._instance

    def _apply_spell_check(self, text: str) -> str:
        """
        Cümleyi kelimelere böler, hatalı olanları %85+ benzerlik varsa düzeltir.
        Noktalama işaretlerini korur.
        """
        if not self.corrector: return text
        
        # Regex ile kelimeleri ve noktalama işaretlerini ayır
        # Örn: "ben, gelyorum." -> ['ben', ',', ' ', 'gelyorum', '.']
        tokens = re.findall(r"\w+|[^\w\s]", text, re.UNICODE)
        
        corrected_tokens = []
        changed = False
        log_msg = []

        for token in tokens:
            # Sadece harf ise denetle, noktalama ise geç
            if token.isalnum() and not token.isdigit():
                durum, sonuc, oran = self.corrector.denetle(token)
                
                # OTOMATİK DÜZELTME EŞİĞİ: %85
                if durum == "ONERI" and oran >= 85:
                    corrected_tokens.append(sonuc)
                    if token != sonuc:
                        changed = True
                        log_msg.append(f"'{token}'->'{sonuc}'")
                else:
                    # Bilinmiyorsa veya doğruysa elleme
                    corrected_tokens.append(token)
            else:
                corrected_tokens.append(token)
        
        # Cümleyi tekrar birleştir
        new_text = " ".join(corrected_tokens)
        # Noktalama işaretlerinin önündeki gereksiz boşlukları sil (örn: "geliyorum .")
        new_text = re.sub(r'\s+([.,!?;:])', r'\1', new_text)

        if changed:
            logger.info(f"✨ [BEKÇİ DÜZELTTİ]: {', '.join(log_msg)}")
            return new_text
        
        return text

    def translate(self, text: str):
        text = (text or "").strip()
        if not text: return {"translation": ""}
        
        logger.info(f"\n📥 GİRİŞ: {text}")
        
        # --- ADIM 0: Önce Bekçi Kontrol Etisin ---
        clean_text = self._apply_spell_check(text)
        
        if clean_text != text:
            logger.info(f"🔄 TEMİZLENMİŞ HALİ: {clean_text}")

        # --- ADIM 1: Prolog ---
        prolog_res = self.prolog.translate(clean_text)
        # Eğer prolog başarılıysa (içinde 'başarısız' yazmıyorsa) döndür
        if prolog_res and "başarısız" not in str(prolog_res.get("translation", "")).lower():
            logger.info(f"🏆 PROLOG ÇÖZDÜ: {prolog_res['translation']}")
            # Detaylara düzeltilmiş metni ekleyelim
            if not prolog_res.get("details"): prolog_res["details"] = {}
            prolog_res["details"]["corrected_input"] = clean_text
            return prolog_res

        # --- ADIM 2: AI ---
        ai_res = self.ai.translate(clean_text)
        if ai_res:
            logger.info(f"🤖 AI ÇÖZDÜ: {ai_res['translation']}")
            if not ai_res.get("details"): ai_res["details"] = {}
            ai_res["details"]["corrected_input"] = clean_text
            return ai_res

        return {"translation": "Çeviri yapılamadı."}
    
    # İstatistik ve Reload fonksiyonları
    def get_statistics(self):
        stats = {
            "prolog_loaded": self.prolog.loaded,
            "ai_loaded": (self.ai.model is not None),
            "spell_checker_active": (self.corrector is not None)
        }
        if self.prolog.loaded:
            stats["prolog_facts"] = self.prolog.get_statistics()
        return stats

    def reload_data(self, mongo_api):
        logger.info("Veriler tazeleniyor...")
        try:
            from .prolog_service import PrologService
        except ImportError:
            from translator.services.prolog_service import PrologService
        self.prolog = PrologService(mongo_api=mongo_api)
        if self.corrector: self.corrector.verileri_yukle()
        logger.info("✓ Sistem tazelendi.")