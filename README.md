# Hibrit TR → EN Çeviri (Prolog + NLLB-200) — Django Web App

Türkçe cümleleri İngilizce'ye çeviren **hibrit** bir çeviri sistemi.

- **Katman 1 (Prolog / Kural Tabanlı):** Modüler SWI-Prolog motoru + MongoDB'den dinamik olarak yüklenen sözlük ve morfoloji verisi
- **Katman 2 (AI / NLLB-200):** Prolog başarısız olursa **Meta NLLB-200 (Transformers)** modeli devreye girer
- Arayüzde çevirinin **hangi katmandan geldiği** (Prolog / AI) gösterilir

---

## İçindekiler
- [Özellikler](#özellikler)
- [Hızlı Başlangıç](#hızlı-başlangıç)
- [Kurulum](#kurulum)
  - [Gereksinimler](#gereksinimler)
  - [Python Ortamı](#python-ortamı)
- [Veritabanı ve Model Kurulumu (setup.py)](#veritabanı-ve-model-kurulumu-setuppy)
- [Projeyi Başlatma](#projeyi-başlatma)
- [Kullanım](#kullanım)
- [MongoDB Koleksiyonları](#mongodb-koleksiyonları)
- [Dosya Yapısı](#dosya-yapısı)
- [Mimari](#mimari)
- [Troubleshooting](#troubleshooting)
- [Lisans](#lisans)

---

## Özellikler
- Hibrit orkestrasyon: **Prolog → başarısızsa AI (NLLB-200)**
- Singleton `TranslatorEngine`: motor uygulama ömrü boyunca yalnızca bir kez başlatılır
- MongoDB ile dinamik sözlük/morfoloji/sözdizimi verisi; veri değişikliği sonrası hot-reload desteği
- **Modüler Prolog KB:** fiil, isim, cümle, fonetik, morfoloji ve İngilizce kurallar ayrı dosyalarda
- `PrologDataLoader`: MongoDB koleksiyonlarını Prolog `assertz` fact'lerine dönüştürür
- Yönetim arayüzü (`management.html`): kelime/kök ekleme, silme ve veriyi yeniden yükleme
- AI tarafında **beam search** ile alternatif çeviri adayları
- Model klasörü: `ai_models/nllb_600M/`

---

## Hızlı Başlangıç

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

# 5) DB + AI modeli kur (tek komut)
#    !! db_backup.xlsx proje kök dizininde bulunmalıdır !!
python setup.py --all

# 6) Django uygulamasını başlat
python manage.py migrate
python manage.py runserver
```

---

## Kurulum

### Gereksinimler

| Gereksinim | Notlar |
|---|---|
| **Python 3.10+** | |
| **MongoDB** | Local veya Atlas |
| **SWI-Prolog** | Kurulu ve `PATH`'e ekli olmalı; PySWIP'in çalışması için gerekli |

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

**Bağımlılıkları yükle:**
```bash
pip install -r requirements.txt
```

> **Not:** Windows + CUDA kullanıyorsan, CUDA uyumlu `torch` kurulumu gerekebilir.

---

## Veritabanı ve Model Kurulumu (setup.py)

`setup.py`, MongoDB verilerini ve AI modelini kurmak için kullanılan tek komut noktasıdır.

### Nasıl Çalışır?

Veritabanı kurulumu artık `db_backup.xlsx` dosyasından yapılır. Bu Excel dosyası, projenin güncel translator_db MongoDB yedeğidir; her sheet, aynı isimde bir MongoDB koleksiyonuna aktarılır.

### Flag'ler

| Flag | Açıklama |
|---|---|
| `--init` | `db_backup.xlsx`'i MongoDB'ye aktarır |
| `--clear` | MongoDB'deki tüm koleksiyonları temizler |
| `--model` | Hugging Face'ten NLLB-200 modelini indirir ve `ai_models/nllb_600M/` altına kaydeder |
| `--all` | `--init` + `--model` işlemlerini birlikte yapar |
| `--check` | DB ve model kurulum durumunu kontrol eder |

### Kullanım (Örnekler)

```bash
# Temel kurulum
python setup.py --init
python setup.py --model
python setup.py --all
python setup.py --check

# Önce koleksiyonları temizleyerek import
python setup.py --init --clear-collections

# Farklı bir Excel dosyası kullan
python setup.py --init --excel diger_yedek.xlsx
```

### Opsiyonel Parametreler

```bash
# Bağlantı ayarları
python setup.py --uri mongodb://localhost:27017/ --db translator_db

# Excel import ayarları
python setup.py --init --excel db_backup.xlsx --batch-size 500 --clear-collections

# AI model ayarları
python setup.py --model --model-id facebook/nllb-200-distilled-600M
python setup.py --model --model-path ai_models/nllb_600M
```

### Model Kaynağı (Hugging Face)

[https://huggingface.co/facebook/nllb-200-distilled-600M](https://huggingface.co/facebook/nllb-200-distilled-600M)

Script, modeli indirip `ai_models/nllb_600M/` altına tokenizer + ağırlıkları kaydeder.

---

## Projeyi Başlatma

```bash
python manage.py migrate
python manage.py runserver
```

Tarayıcıda şuraya gidin: `http://127.0.0.1:8000/`

---

## Kullanım

### Çeviri Arayüzü (`/`)
1. Ana sayfada Türkçe cümle girin.
2. **Çevir** butonuna basın.
3. Sistem sırasıyla:
   - **Prolog katmanı** çeviriyi dener.
   - Prolog başarısızsa **AI modele (NLLB-200)** geçilir.
4. İngilizce sonuç + (varsa) AI alternatifleri gösterilir.
5. Sonuç kutusunda çevirinin kaynağı (`Prolog KB` veya `AI Model (NLLB-200)`) belirtilir.

### Yönetim Arayüzü (`/management/`)
- Kelime, fiil kökü, isim kökü ekleme/silme
- MongoDB koleksiyonlarını listeleme
- Veriyi yeniden yükleme (Prolog KB hot-reload)

---

## Çeviri modellerini karşılaştırma

`score` için Django, model, veritabanı veya API anahtarı gerekmez. [33 cümlelik test kümesini](https://github.com/TeamMagi/TranslationWebsite/blob/80e74d55dbecc63837bf037a693755a521f89fe1/translator/fixtures/gold_sentences.json) proje kökünde `gold.json` olarak kaydedin. Prolog'un kayıtlı çevirilerini çevrimdışı puanlamak için:

```bash
python -m pip install -r benchmarks/requirements.txt
python -m unittest benchmarks.test_compare
python - <<'PY'
import json
with open("gold.json", encoding="utf-8") as data, open("prolog.jsonl", "x", encoding="utf-8") as out:
    for row in json.load(data):
        result = dict(id=row["id"], tr=row["tr"], translation=row["prolog_baseline"])
        print(json.dumps(result, ensure_ascii=False), file=out)
PY
python -m benchmarks.compare score gold.json prolog.jsonl
```

Kendi veri kümeniz için her kayıtta benzersiz bir metin kimliği (`id`), Türkçe kaynak (`tr`) ve bir veya daha fazla İngilizce karşılık (`gold_en` listesi) olmalı. MarianMT gibi başka bir modelden sonuç aktarmak için yukarıdaki JSONL biçimini kullanın. Her satırda isteğe bağlı olarak süreyi de (`ms`) verebilirsiniz. Sıra serbesttir. Eksik, fazla, yinelenen kimlik veya değişmiş kaynak metin karşılaştırmayı durdurur.

**Yerel NLLB** için önce normal proje kurulumunu tamamlayın. Bu komut doğrudan `AIModelService` kullanır. Servisin mevcut 256 belirteç sınırını dikkate alın.

```bash
python -m benchmarks.compare nllb gold.json nllb.jsonl
python -m benchmarks.compare score gold.json prolog.jsonl nllb.jsonl
```

**İsteğe bağlı uzak model** için Chat Completions destekleyen güvenilir bir HTTPS hizmetinin sürüm yolunu (`BASE_URL`), model kimliğini (`MODEL`) ve o hizmete ait `TRANSLATION_API_KEY` ortam değişkenini ayarlayın. Her Türkçe cümle ayrı gönderilir ve ücret doğabilir. Referans çeviriler gönderilmez. İstek sınırı veri kümesinden küçükse işlem başlamaz. Bu sınır para tutarını sınırlamaz.

```bash
python -m benchmarks.compare chat gold.json model.jsonl --base-url "$BASE_URL" --model "$MODEL" --max-requests 33
python -m benchmarks.compare score gold.json prolog.jsonl model.jsonl
```

Her çalıştırma için yeni bir dosya adı seçin. Hata anında tamamlanan satırlar korunur, otomatik tekrar yapılmaz. Yeniden başlatmak aynı cümleler için tekrar ücret doğurabilir. Kaynak ve çevirileri içeren dosyaları depoya eklemeyin.

Tabloda tüm küme için SacreBLEU (13a, etkin n-gram sırası) ve chrF, tüm süreler varsa medyan milisaniye gösterilir. Süre ilk yüklemeyi veya ağ gecikmesini içerebilir. Karşılaştırmayı yinelemek için veri SHA-256 değerini, model sürümünü, çalışma ortamını ve kayıtlı çıktıları saklayın. Yeniden çeviride sonuçlar değişebilir.

---

## MongoDB Koleksiyonları

`PrologDataLoader` aşağıdaki koleksiyonları Prolog fact'lerine dönüştürür:

| Koleksiyon | Prolog Fact | Açıklama |
|---|---|---|
| `words` | `meaning_fact/5` | TR→EN kelime anlamları, POS, frekans |
| `verb_roots` | `verb_root/3` | Fiil kökleri (TR, EN, kategori) |
| `noun_roots` | `noun_root/5` | İsim kökleri (tekil, çoğul, semantik) |
| `tense_suffixes` | `tense_suffix/3` | Zaman ekleri |
| `person_suffixes` | `person_suffix/4` | Kişi ekleri |
| `copula_suffixes` | `copula_suffix/4` | Ek fiil ekleri |
| `negation_suffixes` | `negation_suffix/2` | Olumsuzluk ekleri |
| `case_suffixes` | `case_suffix/4` | Hal ekleri |
| `auxiliary_verbs` | `auxiliary_verb/5` | Yardımcı fiiller |
| `irregular_verbs` | `irregular_verb/4` | Düzensiz İngilizce fiiller |
| `turkish_irregular_roots` | `turkish_irregular_root/2` | Türkçe düzensiz kökler |
| `question_particles` | `question_particle/1` | Soru ekleri |
| `collocations` | `collocation_fact/3` | Sözcük birliktelikleri |
| `ngrams` | `ngram_fact/2` | N-gram olasılıkları |
| `frequencies` / `words` | `word_freq_fact/2` | Kelime frekansları |

---

## Model Konumu

```
<proje-kökü>/ai_models/nllb_600M/
├── config.json
├── generation_config.json
├── model.safetensors
├── sentencepiece.bpe.model
├── tokenizer.json
├── tokenizer_config.json
└── special_tokens_map.json
```

---

## Dosya Yapısı

```text
<repo>/
├── manage.py
├── requirements.txt
├── setup.py                   <-- DB + Model Kurulum Scripti
├── db_backup.xlsx             <-- Güncel MongoDB yedeği (Excel)
├── ai_models/
│   └── nllb_600M/
│       ├── config.json
│       ├── model.safetensors
│       ├── sentencepiece.bpe.model
│       └── ...
├── ceviri_projesi/            <-- Django proje ayarları
└── translator/
    ├── views.py               <-- Çeviri + Yönetim view'ları
    ├── urls.py
    ├── mongo_api.py           <-- MongoDB bağlantı yardımcısı
    ├── templates/
    │   ├── base.html
    │   ├── translation.html   <-- Çeviri arayüzü
    │   └── management.html    <-- Yönetim arayüzü
    ├── prolog/
    │   ├── kb/
    │   │   └── kb_dynamic.pl  <-- Dinamik KB (assertz/retract)
    │   ├── turkish/
    │   │   ├── tr_verbs.pl    <-- Fiil analizi
    │   │   ├── tr_nouns.pl    <-- İsim analizi
    │   │   ├── tr_sentence.pl <-- Cümle yapısı
    │   │   ├── tr_phonology.pl<-- Fonetik uyum
    │   │   └── morphology.pl  <-- Morfoloji kuralları
    │   ├── english/
    │   │   └── en_rules.pl    <-- İngilizce üretim kuralları
    │   └── main/
    │       └── que_translator.pl <-- Ana çeviri yüklemesi
    └── services/
        ├── orchestrator.py    <-- Hibrit motor (Singleton)
        ├── prolog_service.py  <-- Prolog KB yönetimi
        ├── prolog_data_loader.py <-- MongoDB → Prolog fact yükleyici
        └── ai_service.py      <-- NLLB-200 çeviri servisi
```

---

## Mimari

```text
Browser (UI)
   │
   ▼
Django View  (POST /)
   │
   ▼
TranslatorEngine — Singleton Orchestrator
   │
   ├─[1] PrologService.translate()
   │      │
   │      ├─ Prolog KB (modüler .pl dosyaları)
   │      └─ PrologDataLoader ← MongoDB koleksiyonları
   │          (başlangıçta + yönetim reload'unda yüklenir)
   │
   └─[2] AIModelService.translate()   ← Prolog başarısızsa fallback
          │
          └─ NLLB-200 (facebook/nllb-200-distilled-600M)
             ai_models/nllb_600M/
```

**Veri akışı — Prolog katmanı:**
1. Uygulama başlarken `PrologService` altı Prolog modülünü (`consult`) yükler.
2. `PrologDataLoader`, MongoDB koleksiyonlarını okur ve `assertz` ile KB'ye yazar.
3. Her çeviri isteğinde `que_translator:cevir/2` yüklemi çağrılır.
4. Sonuç geçerliyse orchestrator bunu döndürür; değilse AI'ya geçer.

---

## Troubleshooting

**1) Tokenizer / Model yükleme hatası**
- `ai_models/nllb_600M/` içinde `sentencepiece.bpe.model` ve `config.json` olduğundan emin olun.
- Windows'ta model yolu Türkçe karakter içeriyorsa (ör. OneDrive/Masaüstü) SentencePiece dosyayı bulamayabilir.
- **Çözüm:** Projeyi ASCII karakter içeren yola taşıyın (ör. `C:\projects\...`) veya `--model-path` ile ASCII bir hedef verin.

**2) PySWIP / SWI-Prolog çalışmıyor**
- SWI-Prolog kurulu değilse PySWIP bağlanamaz.
- **Çözüm:** SWI-Prolog kurun → PATH'e ekleyin → terminali yeniden başlatın.
- Prolog modüllerinden biri `bulunamadı` uyarısı veriyorsa `translator/prolog/` dizinindeki dosya yapısını kontrol edin.

**3) MongoDB bağlantısı yok**
- Mongo servisinin çalıştığını ve URI'nin doğru olduğunu kontrol edin.
- `python setup.py --check` ile kurulum durumunu doğrulayın.
- `prolog_service.py`'de `mongo_api` aktarılmadan başlatılırsa KB'ye veri yazılmaz; uygulama yalnızca statik Prolog kurallarıyla çalışır.

**4) `db_backup.xlsx` bulunamıyor**
- `db_backup.xlsx` dosyasının proje kök dizininde olduğundan emin olun.
- Farklı bir konumdaysa `--excel` parametresiyle belirtin:
  ```bash
  python setup.py --init --excel C:\yedekler\translator_db.xlsx
  ```

**5) Yeni eklenen kelime çeviride tanınmıyor**
- Yönetim arayüzünden kelimeyi ekledikten sonra **"Veriyi Yeniden Yükle"** butonuna basın.
- Bu işlem `TranslatorEngine.reload_data()` → `PrologService` yeniden başlatma → `PrologDataLoader.load_all_data()` zincirini tetikler.