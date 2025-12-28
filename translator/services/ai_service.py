# translator/services/ai_service.py

import logging
from pathlib import Path

import torch
from django.conf import settings
from transformers import AutoModelForSeq2SeqLM, AutoTokenizer

logger = logging.getLogger(__name__)


class AIModelService:
    """
    Marian MT tabanlı çeviri servisi.
    Model sadece ilk ihtiyaç duyulduğunda (lazy) yüklenir.
    """

    def __init__(self) -> None:
        # BASE_DIR genelde projenin kökü (manage.py ile aynı klasör)
        base_dir = Path(getattr(settings, "BASE_DIR", Path(__file__).resolve().parents[2]))
        # Senin kullandığın klasör ismini aynen kullanıyorum:
        self.model_dir = base_dir / "ai_models" / "final_marian_model"

        self.tokenizer = None
        self.model = None
        self.device = torch.device("cuda" if torch.cuda.is_available() else "cpu")

        logger.info("[AI] Model klasörü: %s", self.model_dir)

    # ------------------------------------------------------------------ #
    # Model yükleme
    # ------------------------------------------------------------------ #
    def _ensure_loaded(self) -> None:
        """
        test_model.py ile yaptığın yüklemeyle birebir aynı mantık:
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
            
            # Gerekli dosyaların varlığını kontrol et
            required_files = ['vocab.json', 'tokenizer_config.json', 'source.spm', 'target.spm', 'config.json']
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
            # Burada relative/absolute farkını ortadan kaldırmak için string veriyoruz
            model_path_str = str(self.model_dir.resolve())  # resolve() ile absolute path al

            logger.info("[AI] Tokenizer yükleniyor...")
            logger.info("[AI] Model yolu: %s", model_path_str)
            
            # source.spm ve target.spm dosyalarının tam yolunu kontrol et
            source_spm = self.model_dir / "source.spm"
            target_spm = self.model_dir / "target.spm"
            
            if not source_spm.exists():
                logger.error("[AI] source.spm dosyası bulunamadı: %s", source_spm.resolve())
                raise FileNotFoundError(f"source.spm not found at {source_spm.resolve()}")
            if not target_spm.exists():
                logger.error("[AI] target.spm dosyası bulunamadı: %s", target_spm.resolve())
                raise FileNotFoundError(f"target.spm not found at {target_spm.resolve()}")
            
            logger.info("[AI] source.spm yolu: %s", source_spm.resolve())
            logger.info("[AI] target.spm yolu: %s", target_spm.resolve())
            
            # Dosyaların gerçekten okunabilir olduğunu kontrol et
            try:
                with open(source_spm, 'rb') as f:
                    source_size = len(f.read())
                with open(target_spm, 'rb') as f:
                    target_size = len(f.read())
                logger.info("[AI] source.spm boyutu: %d bytes, target.spm boyutu: %d bytes", source_size, target_size)
            except Exception as file_check_error:
                logger.error("[AI] Dosya okuma hatası: %r", file_check_error)
                raise FileNotFoundError(f"Cannot read .spm files: {file_check_error}")
            
            # Tokenizer'ı yükle - Marian tokenizer için özel parametreler
            try:
                # Önce local_files_only=True ile dene (daha hızlı)
                # Windows'ta path'leri forward slash ile kullanmak daha güvenli olabilir
                model_path_normalized = model_path_str.replace('\\', '/')
                logger.info("[AI] Normalize edilmiş model yolu: %s", model_path_normalized)
                
                self.tokenizer = AutoTokenizer.from_pretrained(
                    model_path_str,  # Orijinal path'i kullan (transformers otomatik normalize eder)
                    local_files_only=True,
                    use_fast=False  # SentencePiece için bazen gerekli
                )
            except Exception as tokenizer_error:
                logger.warning("[AI] Tokenizer yükleme hatası (local_files_only=True): %r", tokenizer_error)
                # Alternatif: local_files_only=False ile dene
                try:
                    self.tokenizer = AutoTokenizer.from_pretrained(
                        model_path_str,
                        local_files_only=False,
                        use_fast=False
                    )
                except Exception as tokenizer_error2:
                    logger.error("[AI] Tokenizer yükleme hatası (ikinci deneme): %r", tokenizer_error2)
                    import traceback
                    logger.error("[AI] Tokenizer hata detayı: %s", traceback.format_exc())
                    raise tokenizer_error2

            logger.info("[AI] Model yükleniyor...")
            self.model = AutoModelForSeq2SeqLM.from_pretrained(
                model_path_str,
                local_files_only=True
            )

            self.model.to(self.device)
            self.model.eval()

            logger.info("[AI] Model başarıyla yüklendi.")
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
        Basit bir Marian çevirisi döndürür.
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

            with torch.no_grad():
                gen = self.model.generate(
                    **inputs,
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
                "details": {"source": "AI Model"},
                "candidates": candidates,
            }

        except Exception as e:
            logger.error("[AI] Çeviri sırasında hata: %r", e)
            return {"translation": None, "details": None, "candidates": None}
