"""
MongoDB Veritabanı ve AI Model Kurulum Scripti
===============================================

Bu script, hibrit çeviri motorunun (Prolog + NLLB-200) ihtiyaç duyduğu
MongoDB verilerini db_backup.xlsx dosyasından yükler ve AI modelini
Hugging Face'den indirir.

db_backup.xlsx dosyası, translator_db MongoDB veritabanının güncel yedeğidir.
Her sheet, aynı isimde bir MongoDB koleksiyonuna karşılık gelir:

  Sözlük / Lexical:
    - words                       - TR→EN kelime anlamları (POS, frekans, semantik sınıf)
    - verb_roots                  - Fiil kökleri (TR, EN, kategori)
    - noun_roots                  - İsim kökleri (tekil, çoğul, semantik)
    - collocations                - Sözcük birliktelikleri
    - ngrams                      - İngilizce n-gram frekansları

  Kural Tabloları / Rule Tables:
    - tense_suffixes              - Türkçe zaman ekleri
    - person_suffixes             - Türkçe şahıs ekleri
    - copula_suffixes             - Ek-fiil ekleri
    - negation_suffixes           - Olumsuzluk ekleri
    - case_suffixes               - İsim çekim ekleri (Dative, Locative, Ablative...)
    - auxiliary_verbs             - İngilizce yardımcı fiiller (is/was/will...)
    - irregular_verbs             - İngilizce düzensiz fiiller (go→went)
    - turkish_irregular_roots     - Türkçe düzensiz kök değişimleri (git→gid)
    - question_particles          - Soru ekleri (mı/mi/mu/mü)

  İstatistik / Stats:
    - frequencies (opsiyonel)     - Kelime frekansları

  Ek koleksiyonlar (referans / yedek):
    - semantic_rules, grammar_rules, phonology_rules
    - aorist_irregular_verbs, vowel_harmony_exceptions
    - consonant_mutation_exceptions, vowel_drop_words
    - possessive_suffixes, postpositions, conjunctions
    - article_rules, buffer_consonant_exceptions, plural_suffixes

AI Model:
  - facebook/nllb-200-distilled-600M (Hugging Face)
  - Türkçe → İngilizce çeviride Prolog başarısız olursa devreye girer
  - Kaydedildiği yer: ai_models/nllb_600M/

Kullanım:
    python setup.py --init                      # db_backup.xlsx'i MongoDB'ye aktar
    python setup.py --init --clear-collections  # Önce temizle, sonra aktar
    python setup.py --init --excel diger.xlsx   # Farklı bir Excel dosyası kullan
    python setup.py --clear                     # Tüm verileri sil
    python setup.py --model                     # AI modelini indir (Hugging Face'den)
    python setup.py --all                       # Hem veritabanı hem model kurulumu
    python setup.py --check                     # Kurulum durumunu kontrol et
"""

import sys
import os

# Windows PowerShell'de Türkçe karakterlerin neden olduğu
# UnicodeEncodeError'ı önlemek için stdout/stderr'i UTF-8'e zorla.
if sys.stdout.encoding and sys.stdout.encoding.lower() not in ("utf-8", "utf8"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
if sys.stderr.encoding and sys.stderr.encoding.lower() not in ("utf-8", "utf8"):
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
import ast
import math
import json
from pathlib import Path
from typing import Any, Dict, Iterable, List
from datetime import datetime, date

try:
    from pymongo import MongoClient
    from pymongo.errors import ConnectionFailure
    PYMONGO_AVAILABLE = True
except ImportError:
    PYMONGO_AVAILABLE = False
    print("[HATA] pymongo yüklü değil. Yüklemek için: pip install pymongo")

try:
    from openpyxl import load_workbook
    OPENPYXL_AVAILABLE = True
except ImportError:
    OPENPYXL_AVAILABLE = False
    print("[UYARI] openpyxl yüklü değil. Excel import için gerekli: pip install openpyxl")

# =============================================================================
# MONGODB BAĞLANTI AYARLARI
# =============================================================================

MONGO_URI = "mongodb://localhost:27017/"
DB_NAME = "translator_db"
DEFAULT_EXCEL_FILE = "db_backup.xlsx"
DEFAULT_BATCH_SIZE = 1000


# =============================================================================
# EXCEL → MONGODB YARDIMCI FONKSİYONLARI
# =============================================================================

def _is_effectively_empty(value: Any) -> bool:
    """Boş veya NaN değerleri tespit eder."""
    if value is None:
        return True
    if isinstance(value, float) and math.isnan(value):
        return True
    if isinstance(value, str) and value.strip() == "":
        return True
    return False


def _maybe_parse_literal(value: str) -> Any:
    """
    Excel dumpında bulunan Python literal string'lerini
    (örn. "[{'en': 'face'}]") native object'e çevirir.
    """
    stripped = value.strip()
    if not stripped:
        return None
    if stripped[0] in "[{(":
        try:
            return ast.literal_eval(stripped)
        except (SyntaxError, ValueError):
            return value
    return value


def _normalize_value(value: Any) -> Any:
    """Hücre değerini MongoDB'ye uygun formata dönüştürür."""
    if _is_effectively_empty(value):
        return None
    if isinstance(value, datetime):
        return value
    if isinstance(value, date):
        return datetime.combine(value, datetime.min.time())
    if isinstance(value, str):
        return _maybe_parse_literal(value)
    return value


def _iter_sheet_documents(sheet) -> Iterable[Dict[str, Any]]:
    """Excel sheet'ini satır satır okuyarak dict listesi üretir."""
    rows = sheet.iter_rows(values_only=True)
    try:
        header_row = next(rows)
    except StopIteration:
        return

    headers = [str(cell).strip() if cell is not None else None for cell in header_row]
    if not any(headers):
        return

    for row in rows:
        if row is None or all(_is_effectively_empty(cell) for cell in row):
            continue

        doc: Dict[str, Any] = {}
        for header, cell in zip(headers, row):
            if header is None or header == "":
                continue
            doc[header] = _normalize_value(cell)

        if doc:
            yield doc


def _chunked(items: Iterable[Dict[str, Any]], size: int) -> Iterable[List[Dict[str, Any]]]:
    """İteratörü belirtilen boyutta gruplara böler."""
    batch: List[Dict[str, Any]] = []
    for item in items:
        batch.append(item)
        if len(batch) >= size:
            yield batch
            batch = []
    if batch:
        yield batch


# =============================================================================
# MONGODB KURULUM SINIFI
# =============================================================================

class MongoDBSetup:
    def __init__(self, uri: str = MONGO_URI, db_name: str = DB_NAME):
        self.uri = uri
        self.db_name = db_name
        self.client = None
        self.db = None

    def connect(self) -> bool:
        """MongoDB'ye bağlan."""
        if not PYMONGO_AVAILABLE:
            print("[HATA] pymongo yüklü değil!")
            return False

        try:
            self.client = MongoClient(self.uri, serverSelectionTimeoutMS=5000)
            self.client.admin.command('ping')
            self.db = self.client[self.db_name]
            print(f"[OK] MongoDB'ye bağlandı: {self.uri}")
            print(f"[OK] Veritabanı: {self.db_name}")
            return True
        except ConnectionFailure as e:
            print(f"[HATA] MongoDB bağlantı hatası: {e}")
            print("[İPUCU] MongoDB servisinin çalıştığından emin olun:")
            print("        Windows: net start MongoDB")
            print("        Linux: sudo systemctl start mongod")
            return False

    def clear_all(self) -> None:
        """Veritabanındaki tüm koleksiyonları temizler."""
        if self.db is None:
            print("[HATA] Önce bağlantı kurun!")
            return

        collection_names = self.db.list_collection_names()
        if not collection_names:
            print("[INFO] Temizlenecek koleksiyon bulunamadı.")
            return

        for name in collection_names:
            result = self.db[name].delete_many({})
            print(f"[TEMİZLİK] {name}: {result.deleted_count} kayıt silindi")

    def import_from_excel(
        self,
        excel_file: Path,
        batch_size: int = DEFAULT_BATCH_SIZE,
        clear_collections: bool = False,
    ) -> bool:
        """
        Excel dosyasındaki her sheet'i aynı isimde bir MongoDB
        koleksiyonuna aktarır.

        Args:
            excel_file: Aktarılacak Excel dosyasının yolu.
            batch_size: Her seferinde kaç belge ekleneceği.
            clear_collections: True ise import öncesi koleksiyonları temizler.

        Returns:
            bool: Başarılı ise True.
        """
        if not OPENPYXL_AVAILABLE:
            print("[HATA] openpyxl yüklü değil. Yüklemek için: pip install openpyxl")
            return False

        excel_path = Path(excel_file).expanduser().resolve()
        if not excel_path.exists():
            print(f"[HATA] Excel dosyası bulunamadı: {excel_path}")
            print(f"[İPUCU] Projenin kök dizininde '{DEFAULT_EXCEL_FILE}' dosyasının var olduğundan emin olun.")
            return False

        print("\n" + "=" * 60)
        print("MongoDB Veritabanı Kurulumu Başlıyor...")
        print("=" * 60)
        print(f"\nExcel dosyası  : {excel_path}")
        print(f"Mongo URI      : {self.uri}")
        print(f"Veritabanı     : {self.db_name}")
        print(f"Temizle önce   : {'Evet' if clear_collections else 'Hayır'}")

        try:
            workbook = load_workbook(excel_path, read_only=True, data_only=True)
        except Exception as e:
            print(f"[HATA] Excel dosyası açılamadı: {e}")
            return False

        print(f"Sheet sayısı   : {len(workbook.sheetnames)}")
        print("-" * 60)

        total_docs = 0

        for sheet_name in workbook.sheetnames:
            sheet = workbook[sheet_name]
            collection = self.db[sheet_name]

            if clear_collections:
                delete_result = collection.delete_many({})
                print(f"[{sheet_name}] {delete_result.deleted_count} mevcut kayıt silindi")

            inserted_for_sheet = 0
            for batch in _chunked(_iter_sheet_documents(sheet), batch_size):
                if not batch:
                    continue
                result = collection.insert_many(batch, ordered=False)
                inserted_for_sheet += len(result.inserted_ids)

            total_docs += inserted_for_sheet
            print(f"[{sheet_name}] {inserted_for_sheet} kayıt eklendi")

        print("-" * 60)
        print(f"\n✓ Import tamamlandı! Toplam eklenen: {total_docs} kayıt")
        print("=" * 60)

        # Koleksiyon istatistikleri
        print("\n--- Koleksiyon İstatistikleri ---")
        for col_name in self.db.list_collection_names():
            count = self.db[col_name].count_documents({})
            print(f"  {col_name}: {count} kayıt")

        return True


# =============================================================================
# AI MODEL KURULUMU (HUGGING FACE)
# =============================================================================

HF_MODEL_ID = "facebook/nllb-200-distilled-600M"


def _find_project_root(start_dir: Path) -> Path:
    """Script'in bulunduğu klasörden başlayarak proje kökünü bulmaya çalışır."""
    for p in [start_dir] + list(start_dir.parents):
        if (p / "manage.py").exists() or (p / "translator").is_dir():
            return p
    return start_dir


PROJECT_ROOT = _find_project_root(Path(__file__).resolve().parent)

# Varsayılan hedef: proje kökü / ai_models / nllb_600M
LOCAL_MODEL_PATH = str(PROJECT_ROOT / "ai_models" / "nllb_600M")


def setup_ai_model(model_id: str = HF_MODEL_ID, local_path: str = LOCAL_MODEL_PATH) -> bool:
    """
    Hugging Face'den NLLB-200 modelini indirir ve yerel klasöre kaydeder.

    Bu model Türkçe → İngilizce çeviri için kullanılan çok dilli bir
    NLLB-200 (No Language Left Behind) modelidir.

    Args:
        model_id: Hugging Face model ID (örn: "facebook/nllb-200-distilled-600M")
        local_path: Modelin kaydedileceği yerel klasör

    Returns:
        bool: Başarılı ise True, değilse False
    """
    try:
        if not os.path.isabs(local_path):
            local_path = str((PROJECT_ROOT / local_path).resolve())
        else:
            local_path = str(Path(local_path).resolve())
    except Exception:
        pass

    print("=" * 60)
    print("AI MODEL KURULUMU")
    print("=" * 60)
    print(f"Model ID: {model_id}")
    print(f"Hedef klasör: {local_path}")
    print()

    try:
        from transformers import AutoTokenizer, AutoModelForSeq2SeqLM
        import torch
        print("[OK] transformers ve torch kütüphaneleri yüklü")
    except ImportError as e:
        print(f"[HATA] Gerekli kütüphaneler eksik: {e}")
        print("\nYüklemek için:")
        print("  pip install transformers torch sentencepiece sacremoses huggingface-hub")
        return False

    if os.path.exists(local_path):
        config_file = os.path.join(local_path, "config.json")
        if os.path.exists(config_file):
            print(f"[UYARI] Model zaten mevcut: {local_path}")
            response = input("Yeniden indirmek ister misiniz? (e/h): ").strip().lower()
            if response != 'e':
                print("[INFO] Mevcut model korunuyor.")
                return True
            print("[INFO] Model yeniden indirilecek...")

    print(f"\n[DOWNLOAD] Model indiriliyor: {model_id}")
    print("Bu işlem birkaç dakika sürebilir...")
    print()

    try:
        print("[1/3] Tokenizer indiriliyor...")
        tokenizer = AutoTokenizer.from_pretrained(model_id)
        print("      ✓ Tokenizer başarıyla indirildi")

        print("[2/3] Model ağırlıkları indiriliyor (bu biraz zaman alabilir)...")
        try:
            model = AutoModelForSeq2SeqLM.from_pretrained(model_id, trust_remote_code=False)
        except Exception as e:
            print(f"      [UYARI] Safetensors ile indirme başarısız, PyTorch formatı deneniyor: {e}")
            model = AutoModelForSeq2SeqLM.from_pretrained(
                model_id, trust_remote_code=False, use_safetensors=False
            )
        print("      ✓ Model başarıyla indirildi")

        print(f"[3/3] Model yerel klasöre kaydediliyor: {local_path}")
        os.makedirs(local_path, exist_ok=True)
        tokenizer.save_pretrained(local_path)
        model.save_pretrained(local_path, safe_serialization=True)
        print("      ✓ Model başarıyla kaydedildi")

        print("\n" + "=" * 60)
        print("MODEL BİLGİLERİ")
        print("=" * 60)
        print(f"Model tipi: NLLB-200 (M2M100 Seq2Seq)")
        print(f"Kaynak dil: Türkçe (tr)")
        print(f"Hedef dil: İngilizce (en)")
        print(f"Parametre sayısı: ~{sum(p.numel() for p in model.parameters()) / 1e6:.1f}M")
        print(f"Dosya konumu: {os.path.abspath(local_path)}")

        total_size = 0
        for root, dirs, files in os.walk(local_path):
            for file in files:
                file_path = os.path.join(root, file)
                size = os.path.getsize(file_path)
                total_size += size
                print(f"  - {file}: {size / 1024 / 1024:.2f} MB")
        print(f"Toplam boyut: {total_size / 1024 / 1024:.2f} MB")

        print("\n" + "=" * 60)
        print("MODEL TESTİ")
        print("=" * 60)

        test_sentences = [
            "merhaba dünya",
            "ben okula gidiyorum",
            "bugün hava çok güzel",
        ]

        device = "cuda" if torch.cuda.is_available() else "cpu"
        print(f"Cihaz: {device}")
        model = model.to(device)

        print("\nTest çevirileri:")
        tokenizer.src_lang = "tur_Latn"
        tgt_lang_id = tokenizer.convert_tokens_to_ids("eng_Latn")
        for sentence in test_sentences:
            inputs = tokenizer(sentence, return_tensors="pt").to(device)
            outputs = model.generate(**inputs, forced_bos_token_id=tgt_lang_id, max_length=128)
            translation = tokenizer.decode(outputs[0], skip_special_tokens=True)
            print(f"  TR: {sentence}")
            print(f"  EN: {translation}")
            print()

        print("=" * 60)
        print("✓ AI MODEL KURULUMU TAMAMLANDI!")
        print("=" * 60)
        print(f"\nModel şu konumda kullanıma hazır: {os.path.abspath(local_path)}")
        print("Django uygulaması bu modeli otomatik olarak yükleyecektir (python manage.py runserver).")

        return True

    except Exception as e:
        print(f"\n[HATA] Model indirme başarısız: {e}")
        print("\nOlası çözümler:")
        print("1. İnternet bağlantınızı kontrol edin")
        print("2. Hugging Face erişilebilir mi kontrol edin: https://huggingface.co/")
        print(f"3. Model ID'nin doğru olduğundan emin olun: {model_id}")
        print("4. Yeterli disk alanı olduğundan emin olun (~500MB)")
        return False


def check_ai_model(local_path: str = LOCAL_MODEL_PATH) -> bool:
    """AI modelinin mevcut olup olmadığını kontrol eder.

    NLLB-200 tokenizer'ı için sentencepiece.bpe.model dosyası kritiktir.
    """
    try:
        if not os.path.isabs(local_path):
            local_path = str((PROJECT_ROOT / local_path).resolve())
        else:
            local_path = str(Path(local_path).resolve())
    except Exception:
        pass

    if not os.path.isdir(local_path):
        return False

    required_any_weight = ["model.safetensors", "pytorch_model.bin"]
    required = [
        "config.json",
        "tokenizer_config.json",
        "sentencepiece.bpe.model",
    ]

    for f in required:
        if not os.path.exists(os.path.join(local_path, f)):
            return False

    if not any(os.path.exists(os.path.join(local_path, w)) for w in required_any_weight):
        return False

    return True


# =============================================================================
# ANA FONKSİYON
# =============================================================================

def main():
    import argparse

    parser = argparse.ArgumentParser(
        description="MongoDB Translator Veritabanı ve AI Model Kurulumu",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
Örnekler:
  python setup.py --init                        # db_backup.xlsx'i MongoDB'ye aktar
  python setup.py --init --clear-collections    # Önce temizle, sonra aktar
  python setup.py --init --excel baska.xlsx     # Farklı Excel dosyası kullan
  python setup.py --clear                       # Tüm verileri sil
  python setup.py --model                       # AI modelini indir (Hugging Face)
  python setup.py --all                         # Her ikisini de kur
  python setup.py --check                       # Kurulum durumunu kontrol et
        """
    )
    parser.add_argument("--init", action="store_true",
                        help="Excel dosyasından MongoDB'ye veri aktar")
    parser.add_argument("--clear", action="store_true",
                        help="Tüm veritabanı verilerini sil")
    parser.add_argument("--model", action="store_true",
                        help="AI modelini Hugging Face'den indir")
    parser.add_argument("--all", action="store_true",
                        help="Hem veritabanı hem AI model kurulumu")
    parser.add_argument("--check", action="store_true",
                        help="Kurulum durumunu kontrol et")

    # Bağlantı ayarları
    parser.add_argument("--uri", default=MONGO_URI,
                        help=f"MongoDB URI (varsayılan: {MONGO_URI})")
    parser.add_argument("--db", default=DB_NAME,
                        help=f"Veritabanı adı (varsayılan: {DB_NAME})")

    # Excel import ayarları
    parser.add_argument("--excel", default=DEFAULT_EXCEL_FILE,
                        help=f"Excel dosyası yolu (varsayılan: {DEFAULT_EXCEL_FILE})")
    parser.add_argument("--batch-size", type=int, default=DEFAULT_BATCH_SIZE,
                        help=f"MongoDB'ye eklenecek belge başına toplu boyut (varsayılan: {DEFAULT_BATCH_SIZE})")
    parser.add_argument("--clear-collections", action="store_true",
                        help="Import öncesi her koleksiyonun mevcut belgelerini sil")

    # AI model ayarları
    parser.add_argument("--model-id", default=HF_MODEL_ID,
                        help="Hugging Face model ID")
    parser.add_argument("--model-path", default=LOCAL_MODEL_PATH,
                        help="Model kayıt klasörü")

    args = parser.parse_args()

    # Hiçbir argüman verilmediyse yardım göster
    if not any([args.init, args.clear, args.model, args.all, args.check]):
        parser.print_help()
        print("\n" + "=" * 60)
        print("HIZLI BAŞLANGIÇ")
        print("=" * 60)
        print("\n[İPUCU] Tam kurulum için: python setup.py --all")
        print("[İPUCU] Sadece DB import için: python setup.py --init")
        print("[İPUCU] Sadece AI model için: python setup.py --model")
        return

    # Kurulum durumu kontrolü
    if args.check:
        print("=" * 60)
        print("KURULUM DURUMU KONTROLÜ")
        print("=" * 60)

        print("\n--- MongoDB ---")
        setup = MongoDBSetup(args.uri, args.db)
        if setup.connect():
            print(f"[OK] MongoDB bağlantısı başarılı: {args.uri}")
            total_docs = 0
            col_names = setup.db.list_collection_names()
            for col_name in col_names:
                count = setup.db[col_name].count_documents({})
                total_docs += count
            print(f"[OK] Koleksiyon sayısı: {len(col_names)}")
            print(f"[OK] Toplam kayıt sayısı: {total_docs}")
        else:
            print("[HATA] MongoDB bağlantısı başarısız")

        print("\n--- AI Model ---")
        if check_ai_model(args.model_path):
            print(f"[OK] AI model mevcut: {os.path.abspath(args.model_path)}")
            total_size = 0
            for root, dirs, files in os.walk(args.model_path):
                for file in files:
                    total_size += os.path.getsize(os.path.join(root, file))
            print(f"[OK] Model boyutu: {total_size / 1024 / 1024:.2f} MB")
        else:
            print(f"[UYARI] AI model bulunamadı: {args.model_path}")
            print("[İPUCU] İndirmek için: python setup.py --model")

        print("\n" + "=" * 60)
        return

    # Veritabanı silme
    if args.clear:
        setup = MongoDBSetup(args.uri, args.db)
        if setup.connect():
            setup.clear_all()
        return

    # Tam kurulum (--all)
    if args.all:
        print("=" * 60)
        print("TAM KURULUM BAŞLATILIYOR")
        print("=" * 60)
        print()

        # 1. MongoDB import
        print("[ADIM 1/2] MongoDB Veritabanı Kurulumu")
        print("-" * 40)
        setup = MongoDBSetup(args.uri, args.db)
        db_success = False
        if setup.connect():
            db_success = setup.import_from_excel(
                excel_file=args.excel,
                batch_size=args.batch_size,
                clear_collections=args.clear_collections,
            )

        print()

        # 2. AI Model kurulumu
        print("[ADIM 2/2] AI Model Kurulumu")
        print("-" * 40)
        model_success = setup_ai_model(args.model_id, args.model_path)

        print("\n" + "=" * 60)
        print("KURULUM ÖZETI")
        print("=" * 60)
        print(f"MongoDB: {'✓ Başarılı' if db_success else '✗ Başarısız'}")
        print(f"AI Model: {'✓ Başarılı' if model_success else '✗ Başarısız'}")

        if db_success and model_success:
            print("\n🎉 Tüm kurulum tamamlandı!")
            print("Uygulamayı başlatmak için: python manage.py runserver")
        return

    # Sadece veritabanı kurulumu (--init)
    if args.init:
        setup = MongoDBSetup(args.uri, args.db)
        if setup.connect():
            setup.import_from_excel(
                excel_file=args.excel,
                batch_size=args.batch_size,
                clear_collections=args.clear_collections,
            )
        return

    # Sadece AI model kurulumu (--model)
    if args.model:
        setup_ai_model(args.model_id, args.model_path)
        return


if __name__ == "__main__":
    main()
