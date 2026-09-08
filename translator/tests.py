"""
Golden-set regresyon testi (Faz 0.1 - Prolog Katmani Derinlestirme Plani).

Bu dosya translator/fixtures/gold_sentences.json'daki cumleleri gercek
Prolog katmanindan (PrologService -> que_translator:cevir/2) gecirip
kaydedilmis "taban cizgisi" (prolog_baseline) ile karsilastirir.

ONEMLI - bu testin amaci "dogru cevap uretmek" DEGIL:
  - Faz 1'de cut'lar kaldirilip skorlama eklenirken, mevcut davranisin
    (dogru olsun yanlis olsun) SESSIZCE degismedigini garanti eder.
  - Bilinen hatalar (baseline_correct: false) BILEREK koruma altina
    alinmistir - onlari duzeltmek ayri fazlarin (1-5) isi.
  - Bir kayit icin cevir/2 ciktisi degisirse: (a) kasitli bir
    iyilestirmeyse -> fixture'daki prolog_baseline elle guncellenir,
    (b) istenmeyen bir regresyonsa -> koda geri donulur.

MongoDB / SWI-Prolog bu ortamda yoksa testler otomatik atlanir (CI'da
calismasi sart degil, gelistirme makinesinde calismasi yeterli).
"""

import json
import unittest
from pathlib import Path

from django.test import TestCase

FIXTURE_PATH = Path(__file__).resolve().parent / "fixtures" / "gold_sentences.json"


def _load_gold_set():
    with open(FIXTURE_PATH, encoding="utf-8") as f:
        return json.load(f)


def _prolog_stack_available():
    """SWI-Prolog + MongoDB bu ortamda kullanilabilir mi kontrol eder."""
    try:
        import pyswip  # noqa: F401
    except ImportError:
        return False
    try:
        from translator import mongo_api
        db = mongo_api.get_mongo_db()
        return db is not None
    except Exception:
        return False


@unittest.skipUnless(
    _prolog_stack_available(),
    "SWI-Prolog / MongoDB bu ortamda kullanilamiyor - golden-set atlaniyor",
)
class GoldenSetRegressionTests(TestCase):
    """Faz 0 regresyon agi: bkz. modul docstring'i."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        from translator import mongo_api
        from translator.services.prolog_service import PrologService

        # Uretimdeki AYNI sinif, ayni kurulum - reimplementasyon degil.
        cls.prolog_service = PrologService(mongo_api=mongo_api)
        cls.gold_set = _load_gold_set()

    def test_golden_set_matches_baseline(self):
        """Her cumle icin cevir/2 ciktisi fixture'daki baseline ile birebir eslesmeli."""
        mismatches = []
        for entry in self.gold_set:
            result = self.prolog_service.translate(entry["tr"])
            # PrologService.translate() Faz 2'den itibaren basarisizlikta HER
            # ZAMAN None DEGIL - cevir/4 Output=none urettiginde confidence/
            # derivation korumak icin translation:None ICEREN BIR SOZLUK
            # doner (bkz. prolog_service.py). Fixture'in "Translation failed"
            # konvansiyonuyla tutarli kalmak icin ikisi de ayni sekilde
            # normallestiriliyor.
            if result and result.get("translation"):
                actual = result["translation"]
            else:
                actual = "Translation failed"
            expected = entry["prolog_baseline"]
            if actual != expected:
                mismatches.append((entry["id"], entry["tr"], expected, actual))

        if mismatches:
            lines = [
                f"  [{mid}] '{tr}':\n      beklenen (baseline) = {exp!r}\n      gercek (simdi)      = {act!r}"
                for mid, tr, exp, act in mismatches
            ]
            self.fail(
                f"{len(mismatches)} cumlede Prolog cikti taban cizgisinden sapti.\n"
                "Bu KASITLI bir iyilestirmeyse translator/fixtures/gold_sentences.json'daki\n"
                "prolog_baseline alanini guncelleyin; degilse regresyon var demektir:\n\n"
                + "\n".join(lines)
            )

    def test_report_coverage_and_accuracy(self):
        """
        Bilgilendirici rapor - basarisiz OLMAZ, sadece metrikleri stdout'a yazar.
        `python manage.py test translator -v 2` ile calistirin ki cikti gorunsun.
        """
        gold_set = self.gold_set
        total = len(gold_set)
        covered = sum(1 for e in gold_set if e["prolog_baseline"] != "Translation failed")
        correct = sum(1 for e in gold_set if e["baseline_correct"])
        silent_wrong = covered - correct

        by_category = {}
        for e in gold_set:
            cat = e["category"]
            stats = by_category.setdefault(cat, {"total": 0, "correct": 0})
            stats["total"] += 1
            if e["baseline_correct"]:
                stats["correct"] += 1

        print("\n" + "=" * 64)
        print("GOLDEN-SET TABAN CIZGISI RAPORU (Faz 0)")
        print("=" * 64)
        print(f"Toplam cumle    : {total}")
        print(f"Prolog kapsama  : {covered}/{total} (%{100 * covered / total:.0f})  <- 'Translation failed' DONMEYEN")
        print(f"Prolog isabet   : {correct}/{total} (%{100 * correct / total:.0f})  <- kapsanan VE dogru")
        print(f"Sessiz yanlis   : {silent_wrong}/{total} (%{100 * silent_wrong / total:.0f})  <- kapsanan ama YANLIS (en tehlikeli sinif)")
        print("-" * 64)
        for cat, stats in sorted(by_category.items()):
            print(f"  {cat:28s} {stats['correct']}/{stats['total']}")
        print("=" * 64)

        # Bilinçli olarak assert yok - bu test hicbir zaman FAIL etmemeli,
        # sadece rapor eder. Regresyon korumasi test_golden_set_matches_baseline'da.


def _engine_stack_available():
    """TranslatorEngine (Prolog + AI katmani) bu ortamda kurulabilir mi kontrol eder."""
    if not _prolog_stack_available():
        return False
    try:
        import torch  # noqa: F401
        import transformers  # noqa: F401
    except ImportError:
        return False
    return True


@unittest.skipUnless(
    _engine_stack_available(),
    "Prolog/AI yigini bu ortamda kurulamiyor - orchestrator esik testi atlaniyor",
)
class OrchestratorConfidenceThresholdTests(TestCase):
    """
    Faz 2: orchestrator.py'nin PROLOG_CONFIDENCE_HIGH esigine gore dogru
    katmani sectigini dogrular. AI modeli agirliklari bu ortamda yuklu
    olmayabilir (ai_models/ .gitignore'lu) - bu durumda AIModelService
    gracefully None doner (bkz. ai_service.py), TranslatorEngine son
    fallback mesajina duser. Test her iki durumda da (model var/yok)
    gecerli kalacak sekilde yazildi: asil kontrol Prolog SONUCUNUN dogru
    ESIKLE degerlendirilip degerlendirilmedigi.
    """

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        from translator import mongo_api
        from translator.services.orchestrator import TranslatorEngine
        cls.engine = TranslatorEngine(mongo_api=mongo_api)

    def test_high_confidence_prolog_result_is_used(self):
        """'geliyorum' gibi yuksek guvenli bir cumle Prolog sonucunu kullanmali."""
        result = self.engine.translate("geliyorum")
        self.assertEqual(result["translation"], "I am coming")
        self.assertEqual(result["details"].get("source"), "Prolog KB")

    def test_low_confidence_prolog_result_is_not_used_directly(self):
        """
        'blablabla gidiyorum' (confidence=63, HIGH esigi 75'in altinda) Prolog
        sonucunu DOGRUDAN kullanmamali - AI katmanina dusmeli (AI de basarisiz
        olursa son fallback mesajina duser, ama Prolog'un dusuk-guvenli
        cikisi ASLA translation olarak DONMEMELI).
        """
        result = self.engine.translate("blablabla gidiyorum")
        self.assertNotEqual(
            result.get("details", {}).get("source") if result.get("details") else None,
            "Prolog KB",
            "Dusuk guvenli Prolog sonucu esik kontrolunu atlayip dogrudan donmus olabilir",
        )
