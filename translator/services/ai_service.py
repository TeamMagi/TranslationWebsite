# translator/services/ai_service.py

import logging
from pathlib import Path

import torch
from django.conf import settings
from transformers import AutoModelForSeq2SeqLM, AutoTokenizer

logger = logging.getLogger(__name__)


class AIModelService:
    """
    NLLB-200 tabanlı çeviri servisi.
    Model sadece ilk ihtiyaç duyulduğunda (lazy) yüklenir.
    Türkçe → İngilizce çeviri yapar.
    """

    # NLLB dil kodları
    SRC_LANG = "tur_Latn"  # Türkçe
    TGT_LANG = "eng_Latn"  # İngilizce

    def __init__(self) -> None:
        # BASE_DIR genelde projenin kökü (manage.py ile aynı klasör)
        base_dir = Path(getattr(settings, "BASE_DIR", Path(__file__).resolve().parents[2]))
        self.model_dir = base_dir / "ai_models" / "nllb_600M"

        self.tokenizer = None
        self.model = None
        self.device = torch.device("cuda" if torch.cuda.is_available() else "cpu")

        logger.info("[AI] Model klasörü: %s", self.model_dir)

    # ------------------------------------------------------------------ #
    # Model yükleme
    # ------------------------------------------------------------------ #
    def _ensure_loaded(self) -> None:
        """
        NLLB-200 modelini yükler:
        AutoTokenizer + AutoModelForSeq2SeqLM.from_pretrained(model_dir)
        """
        if self.model is not None and self.tokenizer is not None:
            return

        try:
            # Model klasörünün varlığını kontrol et
            if not self.model_dir.exists():
                logger.error("[AI] Model klasörü bulunamadı: %s", self.model_dir)
                self.tokenizer = None
                self.model = None
                return
            
            files = list(self.model_dir.iterdir())
            logger.info("[AI] Model klasörü içeriği: %s", [f.name for f in files])
            
            # NLLB modeli için gerekli dosyaların varlığını kontrol et
            required_files = ['config.json', 'tokenizer_config.json', 'sentencepiece.bpe.model']
            missing_files = []
            for req_file in required_files:
                file_path = self.model_dir / req_file
                exists = file_path.exists()
                if not exists:
                    missing_files.append(req_file)
                    logger.warning("[AI] Dosya bulunamadı: %s (tam yol: %s)", req_file, file_path.resolve())
                else:
                    logger.debug("[AI] Dosya mevcut: %s", req_file)
            
            if missing_files:
                logger.error("[AI] Eksik dosyalar: %s", missing_files)
                logger.error("[AI] Model klasörü tam yolu: %s", self.model_dir.resolve())
                self.tokenizer = None
                self.model = None
                return
            else:
                logger.info("[AI] Tüm gerekli dosyalar mevcut")
        except Exception as e:
            logger.error("[AI] Model klasörünü listeleme hatası: %r", e)
            import traceback
            logger.error("[AI] Hata detayı: %s", traceback.format_exc())
            self.tokenizer = None
            self.model = None
            return

        
        try:
            model_path_str = str(self.model_dir.resolve())

            logger.info("[AI] Tokenizer yükleniyor...")
            logger.info("[AI] Model yolu: %s", model_path_str)
            
            # NLLB tokenizer'ı yükle — src_lang kaynak dili belirtir
            try:
                self.tokenizer = AutoTokenizer.from_pretrained(
                    model_path_str,
                    local_files_only=True,
                    use_fast=False,
                    src_lang=self.SRC_LANG,
                )
            except Exception as tokenizer_error:
                logger.warning("[AI] Tokenizer yükleme hatası (local_files_only=True): %r", tokenizer_error)
                try:
                    self.tokenizer = AutoTokenizer.from_pretrained(
                        model_path_str,
                        local_files_only=False,
                        use_fast=False,
                        src_lang=self.SRC_LANG,
                    )
                except Exception as tokenizer_error2:
                    logger.error("[AI] Tokenizer yükleme hatası (ikinci deneme): %r", tokenizer_error2)
                    import traceback
                    logger.error("[AI] Tokenizer hata detayı: %s", traceback.format_exc())
                    raise tokenizer_error2

            logger.info("[AI] Model yükleniyor...")
            self.model = AutoModelForSeq2SeqLM.from_pretrained(
                model_path_str,
                local_files_only=True,
                trust_remote_code=False
            )

            self.model.to(self.device)
            self.model.eval()

            logger.info("[AI] NLLB-200 model başarıyla yüklendi.")
        except Exception as e:
            # Hata FAKAT raise etmiyoruz; orchestrator yine Prolog'u deneyebilir.
            logger.error("[AI] KRİTİK HATA: Model yüklenemedi: %r", e)
            import traceback
            logger.error("[AI] Hata detayı: %s", traceback.format_exc())
            self.tokenizer = None
            self.model = None

    # ------------------------------------------------------------------ #
    # Çeviri
    # ------------------------------------------------------------------ #
    def translate(self, text: str):
        """
        NLLB-200 ile Türkçe → İngilizce çevirisi döndürür.
        Dönüş yapısı orchestrator tarafının beklediği shape ile uyumlu:
        {
            "translation": "...",
            "details": {...} veya None,
            "candidates": [ {text, score}, ... ] veya None
        }
        """
        text = (text or "").strip()
        if not text:
            return {"translation": "", "details": None, "candidates": None}

        self._ensure_loaded()

        if self.model is None or self.tokenizer is None:
            # Model hiç yüklenemediyse orchestrator bunu "AI devre dışı" gibi görecek
            logger.warning("[AI] Model yüklü değil, AI çeviri yapılamadı.")
            return {"translation": None, "details": None, "candidates": None}

        try:
            inputs = self.tokenizer(
                text,
                return_tensors="pt",
                truncation=True,
                max_length=256,
            )
            inputs = {k: v.to(self.device) for k, v in inputs.items()}

            # Hedef dil token ID'sini al — NLLB generate'de forced_bos_token_id olarak gerekir
            tgt_lang_id = self.tokenizer.convert_tokens_to_ids(self.TGT_LANG)

            with torch.no_grad():
                gen = self.model.generate(
                    **inputs,
                    forced_bos_token_id=tgt_lang_id,
                    max_length=256,
                    num_beams=4,
                    num_return_sequences=2,
                    early_stopping=True,
                    return_dict_in_generate=True,
                    output_scores=True,
                )

            sequences = gen.sequences                      # (k, seq_len)
            scores = gen.sequences_scores                  # (k,)  log-score (beam score)

            # Skorları yüzdeye çevir (aynı batch içindeki adaylar arasında göreli)
            probs = torch.softmax(scores, dim=0) * 100.0

            candidates = []
            for seq, p in zip(sequences, probs):
                t = self.tokenizer.decode(seq, skip_special_tokens=True).strip()
                candidates.append({"text": t, "score": float(p)})

            # (İsteğe bağlı) yüksek skorlu en üstte garanti olsun
            candidates.sort(key=lambda x: x["score"], reverse=True)

            main_translation = candidates[0]["text"] if candidates else ""

            return {
                "translation": main_translation,
                "details": {"source": "AI Model (NLLB-200)"},
                "candidates": candidates,
            }

        except Exception as e:
            logger.error("[AI] Çeviri sırasında hata: %r", e)
            return {"translation": None, "details": None, "candidates": None}
