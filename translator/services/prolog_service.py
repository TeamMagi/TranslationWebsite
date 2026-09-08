# translator/services/prolog_service.py

import json
import logging
from pathlib import Path
from pyswip import Prolog

logger = logging.getLogger(__name__)


def _details_from_derivation(derivation):
    """
    Faz 3: derivation JSON'daki kelimelerden ANA FİİLİ (ilk cat=="verb" olan)
    bulup root/tense/person'ı details'e ekler - translation.html'deki
    "Analiz Detayları" bloğu (önceden hiç dolmayan result.details.root/
    .tense/.person) bunu bekliyordu.
    """
    details = {"source": "Prolog KB"}
    if not derivation or not isinstance(derivation.get("words"), list):
        return details
    for w in derivation["words"]:
        if w.get("cat") == "verb":
            if w.get("root") is not None:
                details["root"] = w["root"]
            if w.get("tense") is not None:
                details["tense"] = w["tense"]
            if w.get("person") is not None:
                details["person"] = w["person"]
            break
    return details


def _pl_str(value):
    """
    PySWIP'ten gelen bir degeri (bytes ya da str olabilir) guvenli sekilde
    Python str'e cevirir. None ise None doner.
    """
    if value is None:
        return None
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return str(value)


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
        Prolog çevirisi yapar (Faz 2 - cevir/4: Output, Confidence, DerivationJson).

        DÜZELTME (Faz 2): Artik cevir/4 kullaniliyor. Eskiden "sonucun icinde
        'failed' geciyor mu" diye STRING KOKLANIYORDU (bu, icinde tesadufen
        'failed' kelimesi gecen mesru bir ceviriyi de bastirirdi) - bunun
        yerine Prolog tarafi ARTIK YAPISAL OLARAK Output=none doner (cevir/4,
        que_translator.pl). Confidence ve derivation (JSON) de doner; eşiğe
        göre karar orchestrator.py'de veriliyor (Faz 2).
        """
        if not self.loaded:
            logger.warning("⚠ Prolog KB yüklenmemiş, Prolog çevirisi atlanıyor.")
            return None

        sentence = (sentence or "").strip()
        if not sentence:
            return {"translation": "", "details": None, "candidates": None, "confidence": 0, "derivation": None}

        try:
            # String'i Prolog için escape et
            # Tek tırnak -> \'
            escaped = sentence.replace("\\", "\\\\").replace("'", "\\'")

            query = f"que_translator:cevir('{escaped}', Output, Confidence, DerivationJson)"

            logger.debug(f"Prolog query: {query}")

            results = list(self.prolog.query(query))

            if not results:
                logger.debug(f"ℹ Prolog çözüm bulamadı: '{sentence}'")
                return None

            row = results[0]
            output = _pl_str(row.get('Output'))
            confidence_raw = row.get('Confidence')
            derivation_json_raw = _pl_str(row.get('DerivationJson'))

            try:
                confidence = int(confidence_raw)
            except (TypeError, ValueError):
                confidence = 0

            derivation = None
            if derivation_json_raw:
                try:
                    derivation = json.loads(derivation_json_raw)
                except ValueError as e:
                    logger.warning(f"⚠ Derivation JSON parse edilemedi: {e}")

            # cevir/4 cikti uretemediginde Output atomu 'none' doner (bkz.
            # que_translator.pl) - "Translation failed" gibi bir string
            # ARTIK KULLANILMIYOR.
            if output is None or output == 'none':
                logger.debug(f"ℹ Prolog cikti uretemedi (confidence={confidence}): '{sentence}'")
                return {
                    "translation": None,
                    "details": _details_from_derivation(derivation),
                    "candidates": None,
                    "confidence": confidence,
                    "derivation": derivation,
                }

            result_str = output.strip()

            # Savunma amaçli guard: cevir/4 normalde bağlanmamış değişken
            # döndürmez, ama beklenmeyen bir Prolog hatasına karsi kalsin.
            if result_str.startswith('_') and len(result_str) > 1 and result_str[1:].isdigit():
                logger.warning(f"⚠ Prolog bağlanmamış değişken döndü: '{result_str}'")
                return None

            if len(result_str) < 1:
                logger.warning(f"⚠ Prolog boş sonuç döndü")
                return None

            logger.info(f"✓ Prolog çevirisi: '{sentence}' -> '{result_str}' (confidence={confidence})")

            return {
                "translation": result_str,
                "details": _details_from_derivation(derivation),
                "candidates": None,
                "confidence": confidence,
                "derivation": derivation,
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