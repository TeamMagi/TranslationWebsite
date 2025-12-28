# translator/services/prolog_service.py

import logging
from pathlib import Path
from pyswip import Prolog

logger = logging.getLogger(__name__)


class PrologService:
    """
    Prolog tarafını yöneten servis.
    MongoDB'den veri yükleyerek Prolog KB'yi dinamik olarak doldurur.
    """

    def __init__(self, mongo_api=None) -> None:
        self.prolog = Prolog()
        self.loaded = False
        self.mongo_api = mongo_api
        self._load_kb()

    def _load_kb(self) -> None:
        """
        1. Prolog dosyalarını yükler (YENİ MODÜL YAPISI)
        2. MongoDB'den veri çeker ve Prolog'a fact olarak ekler
        """
        try:
            base_dir = Path(__file__).resolve().parent.parent
            prolog_dir = base_dir / "prolog"

            # YENİ MODÜL YAPISI
            pl_files = [
                "kb/kb_dynamic.pl",
                "turkish/tr_verbs.pl",
                "turkish/tr_nouns.pl",
                "turkish/tr_sentence.pl",
                "english/en_rules.pl",
                "main/que_translator.pl",
            ]

            logger.info("=" * 70)
            logger.info("🧠 ÇEVİRİ MOTORU: PROLOG KATMANI")
            logger.info("=" * 70)
            
            logger.info("\n[Adım 1] Prolog modülleri yükleniyor...")
            for name in pl_files:
                # Windows ve Linux için path ayırıcı
                path = prolog_dir / name.replace("/", Path().resolve().anchor.strip(Path().resolve().anchor))
                
                # Alternatif: manuel join
                parts = name.split("/")
                path = prolog_dir
                for part in parts:
                    path = path / part
                
                if path.exists():
                    # Windows için path'i forward slash'e çevir
                    path_str = str(path).replace("\\", "/")
                    self.prolog.consult(path_str)
                    logger.info(f"  ✓ {name}")
                else:
                    logger.warning(f"  ⚠ {name} bulunamadı: {path}")

            if self.mongo_api:
                logger.info("\n[Adım 2] MongoDB'den veri yükleniyor...")
                self._load_data_from_mongodb()
            else:
                logger.warning("\n[Adım 2] MongoDB bağlantısı yok - Veri yüklenemedi")

            self.loaded = True
            logger.info("\n✓ Prolog katmanı hazır\n")

        except Exception as e:
            logger.error(f"❌ Prolog yükleme hatası: {e}")
            import traceback
            logger.error(traceback.format_exc())
            self.loaded = False

    def _load_data_from_mongodb(self):
        """
        MongoDB'deki verileri Prolog KB'ye dinamik olarak yükler.
        """
        try:
            # Önce KB'yi temizle (varsa)
            try:
                list(self.prolog.query("kb_dynamic:clear_kb"))
                logger.info("  ✓ KB temizlendi")
            except Exception as e:
                logger.warning(f"  ⚠ KB temizlenemedi (belki boş): {e}")
            
            from translator.services.prolog_data_loader import PrologDataLoader
            
            loader = PrologDataLoader(self.prolog, self.mongo_api)
            success = loader.load_all_data()
            
            if not success:
                logger.warning("⚠ MongoDB verisi tam yüklenemedi")
            
        except ImportError as e:
            logger.error(f"❌ PrologDataLoader import edilemedi: {e}")
        except Exception as e:
            logger.error(f"❌ Veri yükleme hatası: {e}")

    def translate(self, sentence: str):
        """
        Prolog çevirisi yapar.
        DÜZELTME: Escape + basit string query kullanır.
        """
        if not self.loaded:
            logger.warning("⚠ Prolog KB yüklenmemiş, Prolog çevirisi atlanıyor.")
            return None

        sentence = (sentence or "").strip()
        if not sentence:
            return {"translation": "", "details": None, "candidates": None}

        try:
            # String'i Prolog için escape et
            # Tek tırnak -> \'
            escaped = sentence.replace("\\", "\\\\").replace("'", "\\'")
            
            # Basit string query (parametre yok!)
            query = f"que_translator:cevir('{escaped}', Output)"
            
            logger.debug(f"Prolog query: {query}")
            
            results = list(self.prolog.query(query))
            
            if not results:
                logger.debug(f"ℹ Prolog çözüm bulamadı: '{sentence}'")
                return None
            
            output = results[0].get('Output')
            
            if output is None:
                logger.debug(f"ℹ Prolog None döndü: '{sentence}'")
                return None
            
            # String'e çevir
            result_str = str(output).strip()
            
            # Geçerlilik kontrolleri
            if result_str.startswith('_') and len(result_str) > 1 and result_str[1:].isdigit():
                logger.warning(f"⚠ Prolog bağlanmamış değişken döndü: '{result_str}'")
                return None
            
            if len(result_str) < 1:
                logger.warning(f"⚠ Prolog boş sonuç döndü")
                return None
            
            # "Translation failed" mesajlarını yakala
            if "Translation failed" in result_str or "failed" in result_str.lower():
                logger.warning(f"⚠ Prolog başarısız mesajı: '{result_str}'")
                return None
            
            logger.info(f"✓ Prolog çevirisi: '{sentence}' -> '{result_str}'")
            
            return {
                "translation": result_str,
                "details": {"source": "Prolog KB"},
                "candidates": None,
            }
            
        except Exception as e:
            logger.error(f"❌ Prolog çeviri hatası: {e}")
            import traceback
            logger.error(traceback.format_exc())
            return None

    def add_fact(self, fact_str: str) -> bool:
        """
        Prolog KB'ye manuel olarak fact ekler.
        """
        try:
            query = f"assertz({fact_str})"
            list(self.prolog.query(query))
            logger.info(f"✓ Fact eklendi: {fact_str}")
            return True
        except Exception as e:
            logger.error(f"❌ Fact eklenemedi: {fact_str} - Hata: {e}")
            return False

    def get_statistics(self) -> dict:
        """
        Prolog KB'deki fact sayılarını döndürür.
        """
        if not self.loaded:
            return {"error": "KB yüklü değil"}

        stats = {}
        queries = {
            "verb_root": "kb_dynamic:verb_root(_, _, _)",
            "noun_root": "kb_dynamic:noun_root(_, _, _, _, _)",
            "tense_suffix": "kb_dynamic:tense_suffix(_, _, _)",
        }

        for name, pattern in queries.items():
            try:
                query = f"findall(X, {pattern}, L), length(L, Count)"
                result = list(self.prolog.query(query))
                if result:
                    stats[name] = result[0].get('Count', 0)
            except:
                stats[name] = "ERROR"

        return stats

    def test_translate_word(self, word: str):
        """
        Tek bir kelimeyi test eder.
        """
        try:
            escaped = word.replace("\\", "\\\\").replace("'", "\\'")
            query_str = f"tr_verbs:analyze_turkish('{escaped}', Analysis)"
            results = list(self.prolog.query(query_str))
            
            if results:
                logger.info(f"✓ Kelime çevirisi: '{word}'")
                for r in results[:3]:
                    logger.info(f"  -> {r}")
                return results
            else:
                logger.warning(f"⚠ Kelime bulunamadı: '{word}'")
                return []
        except Exception as e:
            logger.error(f"❌ Test hatası: {e}")
            return []