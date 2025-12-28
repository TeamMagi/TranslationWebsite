# =========================
# Kurulum ve Çalıştırma
# =========================

# 1) Repoyu indir (klonla)
# git clone <repo-url>
# cd <repo-klasoru>

# 2) Virtualenv oluştur ve aktive et
# Windows:
#   python -m venv .venv
#   .venv\Scripts\activate
# macOS/Linux:
#   python3 -m venv .venv
#   source .venv/bin/activate

# 3) Bağımlılıkları kur
# pip install -r requirements.txt


# =========================
# Modeli İndir (Hugging Face)
# =========================
# Model repo:
# https://huggingface.co/g0rkm/final_marian_model
#
# Modeli şu klasöre koymalısın:
#   <proje_kökü>/ai_models/final_marian_model/  (ai_models klasörünü kendiniz oluşturacaksınız)
# Seçenek A (Önerilen): Git LFS ile indir
# 1) Git LFS kur:
#    - Windows: https://git-lfs.com/
#    - macOS:   brew install git-lfs
#    - Linux:   sudo apt-get install git-lfs
# 2) LFS'i başlat:
#    git lfs install
# 3) Modeli hedef klasöre klonla:
#    mkdir -p ai_models
#    git clone https://huggingface.co/g0rkm/final_marian_model ai_models/final_marian_model

# Seçenek B: Python ile indir (git-lfs istemiyorsan)
# pip install huggingface-hub
# python -c "from huggingface_hub import snapshot_download; snapshot_download(repo_id='g0rkm/final_marian_model', local_dir='ai_models/final_marian_model', local_dir_use_symlinks=False)"


# =========================
# Sistem Gereksinimleri (Prolog + Mongo)
# =========================

# 4) SWI-Prolog kur (PySWIP için şart)
# SWI-Prolog'u sisteme kur ve PATH'e eklendiğinden emin ol.

# 5) MongoDB’yi çalıştır
# MongoDB servisini başlat (lokal/Atlas fark etmez; proje bağlantı ayarların neyse ona göre).


# =========================
# Django'yu Başlat
# =========================

# 6) Migration (gerekirse)
# python manage.py migrate

# 7) Sunucuyu çalıştır
# python manage.py runserver

# 8) Tarayıcıdan aç
# http://127.0.0.1:8000/