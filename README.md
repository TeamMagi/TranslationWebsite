# Hibrit TR → EN Çeviri (Prolog + MarianMT) — Django Web App

Türkçe cümleleri İngilizce’ye çeviren **hibrit** bir çeviri sistemi.

- **Katman 1 (Prolog / Rule-Based):** Kural tabanlı çeviri + MongoDB sözlük/morfoloji verisi
- **Katman 2 (AI / MarianMT):** Prolog sonuç üretemezse **MarianMT (Transformers)** modeli devreye girer
- Arayüzde sonuç kutusunda **çevirinin kaynağı** (Prolog mu, AI mı) gösterilebilir.

---

## İçindekiler
- [Özellikler](#özellikler)
- [Hızlı Başlangıç](#hızlı-başlangıç)
- [Kurulum](#kurulum)
  - [Gereksinimler](#gereksinimler)
  - [Projeyi İndirme](#projeyi-i̇ndirme)
  - [Python Ortamı](#python-ortamı)
  - [requirements.txt](#requirementstxt)
- [Veritabanı ve Model Kurulumu (setup.py)](#veritabanı-ve-model-kurulumu-setuppy)
- [Projeyi Başlatma](#projeyi-başlatma)
- [Kullanım](#kullanım)
- [Model Konumu](#model-konumu)
- [Dosya Yapısı](#dosya-yapısı)
- [Mimari](#mimari)
- [Troubleshooting](#troubleshooting)
- [Lisans](#lisans)

---

## Özellikler
- Hibrit orkestrasyon: **Prolog → başarısızsa AI**
- MongoDB ile dinamik sözlük/morfoloji verisi
- Django arayüz: TR giriş → EN sonuç
- AI tarafında alternatif çeviri listesi (beam çıktıları)
- Model klasörü proje içinde: `ai_models/final_marian_model/`

---

## Hızlı Başlangıç

Aşağıdaki akış “kurulum + veri + model + çalıştırma” için en kısa yoldur:

```bash
# 1) Repoyu klonla
git clone <repo-url>
cd <repo-klasoru>

# 2) venv oluştur ve aktif et
python -m venv .venv
.venv\Scripts\activate          # Windows
# source .venv/bin/activate     # macOS/Linux

# 3) Bağımlılıkları yükle
pip install -r requirements.txt

# 4) MongoDB çalıştır (local/Atlas)
# (MongoDB servisinin açık olduğundan emin olun)

# 5) DB + model kur (tek komut)
python setup.py --all

# 6) Django uygulamasını başlat
python manage.py migrate
python manage.py runserver

```

---

## Kurulum

### Gereksinimler

* **Python 3.10+**
* **MongoDB** (local veya Atlas)
* **SWI-Prolog** (PySWIP'in çalışması için sistemde kurulu ve PATH'e ekli olmalı)

### Projeyi İndirme

```bash
git clone <repo-url>
cd <repo-klasoru>

```

### Python Ortamı

**Windows:**

```bash
python -m venv .venv
.venv\Scripts\activate

```

**macOS / Linux:**

```bash
python3 -m venv .venv
source .venv/bin/activate

```
**Kurulum:**

```bash
pip install -r requirements.txt

```

> **Not:** Torch tarafında Windows + CUDA kullanıyorsan, CUDA uyumlu torch kurulumu gerekebilir.

---

## Veritabanı ve Model Kurulumu (setup.py)

Bu projede hem MongoDB verisini kurmak hem de AI modelini indirmek için `setup.py` scripti kullanılır.

### Script ne yapar?

* `--init`: MongoDB veritabanını oluşturur ve mock/seed verilerini koleksiyonlara yazar.
* `--model`: Hugging Face’ten MarianMT modelini indirir ve projeye kaydeder.
* `--all`: `--init` + `--model` işlemlerini birlikte yapar.
* `--check`: DB ve model kurulum durumunu kontrol eder.

### Kullanım (Örnekler)

```bash
python setup.py --init
python setup.py --model
python setup.py --all
python setup.py --check

```

### Opsiyonel Parametreler

```bash
python setup.py --uri mongodb://localhost:27017/ --db translator_db
python setup.py --model-id g0rkm/final_marian_model
python setup.py --model-path ai_models/final_marian_model

```

### Model Kaynağı (Hugging Face)

[https://huggingface.co/g0rkm/final_marian_model](https://huggingface.co/g0rkm/final_marian_model)

Script, modeli indirip `ai_models/final_marian_model/` altına tokenizer + ağırlıkları kaydeder.

---

## Projeyi Başlatma

Veritabanı ve model hazırlandıktan sonra:

```bash
python manage.py migrate
python manage.py runserver

```

Tarayıcıda şuraya gidin: `http://127.0.0.1:8000/`

---

## Kullanım

1. Ana sayfada Türkçe cümle girin.
2. **Çevir** butonuna basın.
3. Sistem sırasıyla:
* **Prolog katmanı** çeviriyi dener.
* Prolog başarısızsa **AI modele** geçer.


4. İngilizce sonuç kutusunda çıktı + (varsa) alternatifler görünür.
5. Sonuç kutusunda “Prolog çıktısı” veya “Prolog kararsız, yapay zeka devreye giriyor” mesajıyla kaynak gösterilir.

---

## Model Konumu

Modelin beklenen yeri:
`<proje-kökü>/ai_models/final_marian_model/`

Bu klasörde tipik olarak şu dosyalar bulunur:

* `config.json`
* `generation_config.json`
* `model.safetensors`
* `source.spm`
* `target.spm`
* `vocab.json`
* `tokenizer_config.json`
* `special_tokens_map.json`

---

## Dosya Yapısı

```text
<repo>/
├─ manage.py
├─ requirements.txt
├─ setup.py                <-- (Veri ve Model Kurulum Scripti)
├─ ai_models/
│  └─ final_marian_model/
│     ├─ config.json
│     ├─ model.safetensors
│     ├─ source.spm
│     ├─ target.spm
│     └─ ...
└─ translator/
   ├─ views.py
   ├─ templates/
   │  └─ translation.html
   └─ services/
      ├─ orchestrator.py
      ├─ prolog_service.py
      └─ ai_service.py

```

---

## Mimari

```text
Browser (UI)
   │
   ▼
Django View (POST /)
   │
   ▼
TranslatorEngine (Orchestrator)
   ├─ PrologService.translate()   → Başarılıysa sonucu döndür
   └─ AIModelService.translate()  → Prolog başarısızsa fallback

```

---

## Troubleshooting

**1) Tokenizer “source.spm not found” / Yükleme hatası**

* `ai_models/final_marian_model/` içinde `source.spm` ve `target.spm` olduğundan emin olun.
* Windows’ta bazı durumlarda model yolu Türkçe karakter içeriyorsa (ör. OneDrive/Masaüstü) SentencePiece dosyayı bulamayabilir.
* **Çözüm:** Projeyi/modeli ASCII karakter içeren bir yola taşıyın (ör. `C:\projects\...`) veya `--model-path` ile ASCII bir hedef verin.

**2) PySWIP/Prolog çalışmıyor**

* SWI-Prolog kurulu değilse PySWIP bağlanamaz.
* **Çözüm:** SWI-Prolog kurun → PATH’e ekleyin → terminali yeniden başlatın.

**3) MongoDB bağlantısı yok**

* Mongo servisinin çalıştığını ve URI’nın doğru olduğunu kontrol edin.
* `python setup.py --check` ile kurulum durumunu doğrulayın.