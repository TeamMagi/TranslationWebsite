"""Aynı Türkçe cümlelerle çeviri topla veya kayıtlı çıktıları çevrimdışı karşılaştır."""

import argparse
import hashlib
import http.client
import json
import math
import os
import statistics
import time
from itertools import zip_longest
from pathlib import Path
from urllib.parse import urlsplit

from sacrebleu.metrics import BLEU, CHRF


def text(value):
    if not isinstance(value, str) or not value.strip():
        raise ValueError("Boş veya geçersiz metin")
    return value


def index(rows):
    if not isinstance(rows, list) or not rows:
        raise ValueError("Boş olmayan bir kayıt listesi gerekli")
    records = {}
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError("Her kayıt bir JSON nesnesi olmalı")
        key = text(row.get("id"))
        text(row.get("tr"))
        if key in records:
            raise ValueError("Tekrarlanan cümle kimliği")
        records[key] = row
    return records


def references(rows):
    for row in index(rows).values():
        options = row.get("gold_en")
        if not isinstance(options, list) or not options:
            raise ValueError("Her cümle için en az bir İngilizce referans gerekli")
        for option in options:
            text(option)
    # SacreBLEU her sütunda tek bir referans dizisi bekler.
    return list(zip_longest(*(row["gold_en"] for row in rows)))


def score(rows, results):
    refs = references(rows)
    outputs = index(results)
    if outputs.keys() != {row["id"] for row in rows}:
        raise ValueError("Girdi ve çıktı kimlikleri eşleşmiyor")
    hypotheses, durations = [], []
    for row in rows:
        result = outputs[row["id"]]
        if result["tr"] != row["tr"]:
            raise ValueError("Aynı kimlik için farklı Türkçe metin")
        hypotheses.append(text(result.get("translation")))
        ms = result.get("ms")
        if ms is not None:
            if type(ms) not in (int, float) or not math.isfinite(ms) or ms < 0:
                raise ValueError("Geçersiz süre")
            durations.append(ms)
    bleu = BLEU(effective_order=True).corpus_score(hypotheses, refs).score
    chrf = CHRF().corpus_score(hypotheses, refs).score
    median = statistics.median(durations) if len(durations) == len(rows) else None
    return bleu, chrf, median


def collect(rows, path, translate):
    references(rows)  # Ücretli bir çağrıdan önce tüm veri kümesini doğrula.
    with open(path, "x", encoding="utf-8", opener=lambda name, flags: os.open(name, flags, 0o600)) as stream:
        for row in rows:
            start = time.perf_counter()
            translation = text(translate(row["tr"]))
            elapsed = (time.perf_counter() - start) * 1000
            result = dict(id=row["id"], tr=row["tr"], translation=translation, ms=elapsed)
            print(json.dumps(result, ensure_ascii=False), file=stream, flush=True)


def chat_translator(base_url, model):
    url = urlsplit(base_url)
    if (url.scheme != "https" or not url.hostname or url.username is not None or
            url.query or url.fragment or url.path.rstrip("/").endswith("/chat/completions")):
        raise ValueError("Sürüm yolunu içeren HTTPS kök adresini girin")
    model = text(model)
    key = os.getenv("TRANSLATION_API_KEY", "")
    if not key or not key.isascii() or not key.isprintable() or any(c.isspace() for c in key):
        raise ValueError("TRANSLATION_API_KEY eksik veya geçersiz")
    path = url.path.rstrip("/") + "/chat/completions"

    def translate(sentence):
        payload = json.dumps({
            "model": model,
            "messages": [
                {"role": "system", "content": "Translate Turkish into English. Return only the translation."},
                {"role": "user", "content": sentence},
            ],
            "stream": False,
        }, ensure_ascii=False).encode("utf-8")
        # Tek istek. Yönlendirmeyi izleme, belirsiz sonuçları otomatik tekrarlama.
        conn = http.client.HTTPSConnection(url.hostname, url.port, timeout=90)
        try:
            conn.request("POST", path, body=payload, headers={
                "Authorization": "Bearer " + key, "Content-Type": "application/json",
            })
            response = conn.getresponse()
            if response.status != 200:
                raise ValueError(f"Çeviri isteği başarısız (HTTP {response.status})")
            choice = json.load(response)["choices"][0]
            if (choice["finish_reason"] != "stop" or not isinstance(choice["message"], dict)
                    or choice["message"].get("refusal")):
                raise ValueError("Çeviri tamamlanmadı")
            return text(choice["message"]["content"])
        finally:
            conn.close()

    return translate


def local_translator():
    os.environ.setdefault("DJANGO_SETTINGS_MODULE", "ceviri_projesi.settings")
    from translator.services.ai_service import AIModelService

    service = AIModelService()
    return lambda sentence: service.translate(sentence)["translation"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    report = commands.add_parser("score", help="Var olan çıktıları karşılaştır")
    report.add_argument("data", type=Path)
    report.add_argument("outputs", nargs="+", type=Path)
    for name in ("nllb", "chat"):
        sub = commands.add_parser(name)
        sub.add_argument("data", type=Path)
        sub.add_argument("output", type=Path)
        if name == "chat":
            sub.add_argument("--base-url", required=True)
            sub.add_argument("--model", required=True)
            sub.add_argument("--max-requests", required=True, type=int)
    args = parser.parse_args()
    try:
        raw = args.data.read_bytes()
        rows = json.loads(raw)
        references(rows)
        if args.command == "score":
            table = []
            for path in args.outputs:
                with path.open(encoding="utf-8") as stream:
                    results = [json.loads(line) for line in stream]
                bleu, chrf, ms = score(rows, results)
                latency = "—" if ms is None else f"{ms:.1f}"
                table.append(f"{path}\t{len(rows)}\t{bleu:.2f}\t{chrf:.2f}\t{latency}")
            print("Veri SHA-256:", hashlib.sha256(raw).hexdigest())
            print("Dosya\tAdet\tBLEU\tchrF\tMedyan (ms)")
            print(*table, sep="\n")
        elif args.command == "chat":
            if args.max_requests < len(rows):
                raise ValueError(f"En az {len(rows)} istek gerekli. Hiçbir istek gönderilmedi.")
            collect(rows, args.output, chat_translator(args.base_url, args.model))
        else:
            collect(rows, args.output, local_translator())
    except (ValueError, OSError, http.client.HTTPException, KeyError, IndexError, TypeError) as error:
        parser.error(str(error) if type(error) is ValueError else type(error).__name__)


if __name__ == "__main__":
    main()
