# translator/services/prolog_data_loader.py

import logging
import re
from pyswip import Prolog

logger = logging.getLogger(__name__)


class PrologDataLoader:
    def __init__(self, prolog_instance: Prolog, mongo_api):
        self.prolog = prolog_instance
        self.mongo_api = mongo_api
        self.loaded = False

    # ---------------------------------------------------------------------
    # Helpers
    # ---------------------------------------------------------------------
    @staticmethod
    def _pl_quote_atom(value) -> str:
        if value is None:
            value = ""
        s = str(value).replace("'", "''")
        return f"'{s}'"

    @staticmethod
    def _pl_bool(value) -> str:
        # Mongo’dan true/false veya "true"/"false" gelebilir
        if isinstance(value, bool):
            return "true" if value else "false"
        s = str(value).strip().lower()
        return "true" if s in ("true", "1", "yes") else "false"

    @staticmethod
    def _to_int(value, default=0) -> int:
        try:
            if value is None or value == "":
                return int(default)
            return int(value)
        except Exception:
            return int(default)

    @staticmethod
    def _suffix_list(doc, *singular_keys) -> list:
        """
        Ek(ler) bir dokümanda çoğul `suffixes` listesi (bulk Excel importu)
        ya da tekil bir alan (ör. `suffix`, admin panel formu) olarak
        tutulmuş olabilir. İkisini de kabul edip düz, tekrarsız bir liste
        döndürür. `singular_keys`: sırayla denenecek tekil alan adları.
        """
        out = []
        raw_list = doc.get("suffixes")
        if isinstance(raw_list, list):
            out.extend(s.strip() for s in raw_list if isinstance(s, str) and s.strip())
        for k in singular_keys:
            v = doc.get(k)
            if isinstance(v, str) and v.strip():
                out.append(v.strip())
        seen = set()
        result = []
        for s in out:
            if s not in seen:
                seen.add(s)
                result.append(s)
        return result

    @staticmethod
    def _to_float(value, default=0.0) -> float:
        try:
            if value is None or value == "":
                return float(default)
            return float(value)
        except Exception:
            return float(default)

    def _q(self, query: str) -> bool:
        try:
            list(self.prolog.query(query))
            return True
        except Exception as e:
            logger.warning(f"Prolog query çalışmadı: {query} - Hata: {e}")
            return False

    @staticmethod
    def _tokenize(sentence: str) -> list[str]:
        s = (sentence or "").lower()
        return re.findall(r"[0-9a-zğüşöçı]+", s)

    @staticmethod
    def _root_candidates(tok: str) -> set[str]:
        cands = {tok}

        verb_suffixes = [
            "iyorum", "iyorsun", "iyor",
            "ıyorum", "ıyorsun", "ıyor",
            "uyorum", "uyorsun", "uyor",
            "üyorum", "üyorsun", "üyor",
            "iyordu", "ıyordu", "uyordu", "üyordu",
            "miyor", "mıyor", "muyor", "müyor",
            "miyorum", "mıyorum", "muyorum", "müyorum",
            "eceğim", "acağım", "ecek", "acak",
            "meyecek", "mayacak",
            "medi", "madı",
            "mez", "maz",
            "me", "ma",
            "dim", "din", "di",
            "im", "ım", "um", "üm",
            "sin", "sın", "sun", "sün",
            "iz", "ız", "uz", "üz",
            "ler", "lar",
        ]

        noun_suffixes = [
            "leri", "ları",
            "ler", "lar",
            "den", "dan", "ten", "tan",
            "de", "da", "te", "ta",
            "ye", "ya", "e", "a",
            "yi", "yı", "yu", "yü",
            "i", "ı", "u", "ü",
            "im", "ım", "um", "üm",
            "miz", "mız", "muz", "müz",
            "niz", "nız", "nuz", "nüz",
        ]

        def strip_once(word: str, suffixes: list[str]) -> set[str]:
            out = set()
            for suf in sorted(suffixes, key=len, reverse=True):
                if len(word) > len(suf) and word.endswith(suf):
                    out.add(word[:-len(suf)])
            return out

        step1 = strip_once(tok, verb_suffixes) | strip_once(tok, noun_suffixes)
        cands |= step1

        step2 = set()
        for st in list(cands):
            step2 |= strip_once(st, verb_suffixes)
            step2 |= strip_once(st, noun_suffixes)
        cands |= step2

        return {c for c in cands if c}

    # ---------------------------------------------------------------------
    # Main load (FULL)
    # ---------------------------------------------------------------------
    def load_all_data(self) -> bool:
        logger.info("=" * 70)
        logger.info("MongoDB -> Prolog (FULL) Veri Yükleme")
        logger.info("=" * 70)

        try:
            db = self.mongo_api.get_mongo_db()
            if db is None:
                logger.error("MongoDB bağlantısı yok! Prolog veri yüklenemedi.")
                return False

            # KB temizle
            self._q("kb_dynamic:clear_kb")

            success = True

            # --- RULE TABLES (küçük ama kritik) ---
            success &= self._load_copula_suffixes(db)
            success &= self._load_negation_suffixes(db)
            success &= self._load_tense_suffixes(db)
            success &= self._load_person_suffixes(db)
            success &= self._load_auxiliary_verbs(db)
            success &= self._load_irregular_verbs(db)
            success &= self._load_turkish_irregular_roots(db)
            success &= self._load_case_suffixes(db)
            success &= self._load_question_particles(db)

            # --- LEXICAL / STATS ---
            success &= self._load_words(db)
            success &= self._load_verb_roots(db)
            success &= self._load_noun_roots(db)
            success &= self._load_collocations(db)
            success &= self._load_ngrams(db)
            success &= self._load_word_frequencies(db)

            self.loaded = success

            if success:
                logger.info("✓ Tüm veriler başarıyla yüklendi!")
                self._print_statistics()
            else:
                logger.warning("⚠ Bazı veriler yüklenemedi.")

            return success

        except Exception as e:
            logger.error(f"Veri yükleme sırasında kritik hata: {e}")
            return False

    # ---------------------------------------------------------------------
    # Sentence-based load (MIN + RULE TABLES)
    # ---------------------------------------------------------------------
    def load_for_sentence(self, sentence: str) -> bool:
        logger.info("=" * 70)
        logger.info("MongoDB -> Prolog (CÜMLE BAZLI) Veri Yükleme")
        logger.info("=" * 70)

        db = self.mongo_api.get_mongo_db()
        if db is None:
            logger.error("MongoDB bağlantısı yok! Prolog veri yüklenemedi.")
            return False

        # KB temizle
        self._q("kb_dynamic:clear_kb")

        # RULE TABLES: her cümlede tam yükle (küçük ve gerekli)
        ok = True
        ok &= self._load_copula_suffixes(db)
        ok &= self._load_negation_suffixes(db)
        ok &= self._load_tense_suffixes(db)
        ok &= self._load_person_suffixes(db)
        ok &= self._load_auxiliary_verbs(db)
        ok &= self._load_irregular_verbs(db)
        ok &= self._load_turkish_irregular_roots(db)
        ok &= self._load_case_suffixes(db)
        ok &= self._load_question_particles(db)

        tokens = self._tokenize(sentence)
        if not tokens:
            self.loaded = True
            return ok

        candidates = set()
        for t in tokens:
            candidates |= self._root_candidates(t)

        # Kelime + kökleri cümle bazlı yükle
        ok &= self._load_words_in(db, candidates)
        ok &= self._load_verb_roots_in(db, candidates)
        ok &= self._load_noun_roots_in(db, candidates)

        self.loaded = ok
        return ok

    # =====================================================================
    # WORDS -> kb_dynamic:meaning_fact/5
    # =====================================================================
    def _load_words(self, db) -> bool:
        logger.info("\n[LEX] words -> meaning_fact (FULL)")
        try:
            col = db["words"]
            count = 0
            for doc in col.find():
                tr_word = (doc.get("tr") or "").strip()
                if not tr_word:
                    continue
                for m in (doc.get("meanings") or []):
                    en_word = (m.get("en") or "").strip()
                    if not en_word:
                        continue
                    pos = (m.get("pos") or "unknown")
                    freq = self._to_int(m.get("frequency", 10), default=10)
                    sem = (m.get("semantic_class") or "unknown")

                    q = (
                        "assertz(kb_dynamic:meaning_fact("
                        f"{self._pl_quote_atom(tr_word)}, "
                        f"{self._pl_quote_atom(en_word)}, "
                        f"{self._pl_quote_atom(pos)}, "
                        f"{freq}, "
                        f"{self._pl_quote_atom(sem)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} meaning_fact")
            return True
        except Exception as e:
            logger.error(f"  ✗ words yüklenemedi: {e}")
            return False

    def _load_words_in(self, db, candidates: set[str]) -> bool:
        logger.info("\n[LEX] words -> meaning_fact (IN candidates)")
        try:
            col = db["words"]
            count = 0
            for doc in col.find({"tr": {"$in": list(candidates)}}):
                tr_word = (doc.get("tr") or "").strip()
                for m in (doc.get("meanings") or []):
                    en_word = (m.get("en") or "").strip()
                    if not en_word:
                        continue
                    pos = (m.get("pos") or "unknown")
                    freq = self._to_int(m.get("frequency", 10), default=10)
                    sem = (m.get("semantic_class") or "unknown")
                    q = (
                        "assertz(kb_dynamic:meaning_fact("
                        f"{self._pl_quote_atom(tr_word)}, "
                        f"{self._pl_quote_atom(en_word)}, "
                        f"{self._pl_quote_atom(pos)}, "
                        f"{freq}, "
                        f"{self._pl_quote_atom(sem)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} meaning_fact (cümle)")
            return True
        except Exception as e:
            logger.error(f"  ✗ words-in yüklenemedi: {e}")
            return False

    # =====================================================================
    # VERB_ROOTS -> kb_dynamic:verb_root/3
    # =====================================================================
    def _load_verb_roots(self, db) -> bool:
        logger.info("\n[LEX] verb_roots -> verb_root (FULL)")
        try:
            col = db["verb_roots"]
            count = 0
            for doc in col.find():
                tr_root = (doc.get("tr") or "").strip()
                en_root = (doc.get("en") or "").strip()
                cat = (doc.get("category") or doc.get("type") or "unknown")
                if tr_root and en_root:
                    q = (
                        "assertz(kb_dynamic:verb_root("
                        f"{self._pl_quote_atom(tr_root)}, "
                        f"{self._pl_quote_atom(en_root)}, "
                        f"{self._pl_quote_atom(cat)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} verb_root")
            return True
        except Exception as e:
            logger.error(f"  ✗ verb_roots yüklenemedi: {e}")
            return False

    def _load_verb_roots_in(self, db, candidates: set[str]) -> bool:
        logger.info("\n[LEX] verb_roots -> verb_root (IN candidates)")
        try:
            col = db["verb_roots"]
            count = 0
            for doc in col.find({"tr": {"$in": list(candidates)}}):
                tr_root = (doc.get("tr") or "").strip()
                en_root = (doc.get("en") or "").strip()
                cat = (doc.get("category") or doc.get("type") or "unknown")
                if tr_root and en_root:
                    q = (
                        "assertz(kb_dynamic:verb_root("
                        f"{self._pl_quote_atom(tr_root)}, "
                        f"{self._pl_quote_atom(en_root)}, "
                        f"{self._pl_quote_atom(cat)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} verb_root (cümle)")
            return True
        except Exception as e:
            logger.error(f"  ✗ verb_roots-in yüklenemedi: {e}")
            return False

    # =====================================================================
    # NOUN_ROOTS -> kb_dynamic:noun_root/5
    # =====================================================================
    def _load_noun_roots(self, db) -> bool:
        logger.info("\n[LEX] noun_roots -> noun_root (FULL)")
        try:
            col = db["noun_roots"]
            count = 0
            for doc in col.find():
                tr_root = (doc.get("tr") or "").strip()
                en_sing = (doc.get("en_singular") or doc.get("en") or "").strip()
                en_plur = (doc.get("en_plural") or (en_sing + "s")).strip()
                cat = (doc.get("category") or "noun")
                sem = (doc.get("semantic") or doc.get("semantic_class") or "unknown")

                if tr_root and en_sing:
                    q = (
                        "assertz(kb_dynamic:noun_root("
                        f"{self._pl_quote_atom(tr_root)}, "
                        f"{self._pl_quote_atom(en_sing)}, "
                        f"{self._pl_quote_atom(en_plur)}, "
                        f"{self._pl_quote_atom(cat)}, "
                        f"{self._pl_quote_atom(sem)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} noun_root")
            return True
        except Exception as e:
            logger.error(f"  ✗ noun_roots yüklenemedi: {e}")
            return False

    def _load_noun_roots_in(self, db, candidates: set[str]) -> bool:
        logger.info("\n[LEX] noun_roots -> noun_root (IN candidates)")
        try:
            col = db["noun_roots"]
            count = 0
            for doc in col.find({"tr": {"$in": list(candidates)}}):
                tr_root = (doc.get("tr") or "").strip()
                en_sing = (doc.get("en_singular") or doc.get("en") or "").strip()
                en_plur = (doc.get("en_plural") or (en_sing + "s")).strip()
                cat = (doc.get("category") or "noun")
                sem = (doc.get("semantic") or doc.get("semantic_class") or "unknown")

                if tr_root and en_sing:
                    q = (
                        "assertz(kb_dynamic:noun_root("
                        f"{self._pl_quote_atom(tr_root)}, "
                        f"{self._pl_quote_atom(en_sing)}, "
                        f"{self._pl_quote_atom(en_plur)}, "
                        f"{self._pl_quote_atom(cat)}, "
                        f"{self._pl_quote_atom(sem)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} noun_root (cümle)")
            return True
        except Exception as e:
            logger.error(f"  ✗ noun_roots-in yüklenemedi: {e}")
            return False

    # =====================================================================
    # RULE TABLES
    # =====================================================================
    def _load_tense_suffixes(self, db) -> bool:
        logger.info("\n[RULE] tense_suffixes -> kb_dynamic:tense_suffix/3")
        try:
            col = db["tense_suffixes"]
            count = 0
            for doc in col.find():
                suf = (doc.get("suffix") or "").strip()
                tense = (doc.get("tense") or "unknown").strip()
                pr = self._to_int(doc.get("priority", 0), default=0)
                if suf:
                    q = (
                        "assertz(kb_dynamic:tense_suffix("
                        f"{self._pl_quote_atom(suf)}, {self._pl_quote_atom(tense)}, {pr}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} tense_suffix")
            return True
        except Exception as e:
            logger.error(f"  ✗ tense_suffixes yüklenemedi: {e}")
            return False

    def _load_person_suffixes(self, db) -> bool:
        logger.info("\n[RULE] person_suffixes -> kb_dynamic:person_suffix/4")
        try:
            col = db["person_suffixes"]
            count = 0
            for doc in col.find():
                person = self._to_int(doc.get("person", 3), default=3)
                plurality = (doc.get("plurality") or "singular").strip()
                tense = (doc.get("tense") or "unknown").strip()

                # `suffix: null` GEÇERLİ bir değer (ör. 3. tekil geçmiş zaman ek almaz,
                # "geldi" — "geldi+X" değil) — bu yüzden _suffix_list kullanılmıyor,
                # boş ek anlamı kaybolur. Tekil alan + (varsa) admin formunun
                # `suffixes` listesi birlikte işlenir.
                suf_field_present = "suffix" in doc
                suf = (doc.get("suffix") or "").strip()
                variants = []
                if suf_field_present:
                    variants.append(suf)
                raw_list = doc.get("suffixes")
                if isinstance(raw_list, list):
                    variants.extend(s.strip() for s in raw_list if isinstance(s, str) and s.strip())
                if not variants and not suf_field_present:
                    continue

                for suf_variant in dict.fromkeys(variants):  # sırayı koru, tekrarı at
                    q = (
                        "assertz(kb_dynamic:person_suffix("
                        f"{self._pl_quote_atom(suf_variant)}, {person}, {self._pl_quote_atom(plurality)}, {self._pl_quote_atom(tense)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} person_suffix")
            return True
        except Exception as e:
            logger.error(f"  ✗ person_suffixes yüklenemedi: {e}")
            return False

    def _load_auxiliary_verbs(self, db) -> bool:
        logger.info("\n[RULE] auxiliary_verbs -> kb_dynamic:auxiliary_verb/5")
        try:
            col = db["auxiliary_verbs"]
            count = 0
            for doc in col.find():
                tense = (doc.get("tense") or "unknown").strip()
                person = self._to_int(doc.get("person", 3), default=3)
                plurality = (doc.get("plurality") or "singular").strip()
                neg = self._pl_bool(doc.get("negation", False))
                aux = (doc.get("auxiliary") or "").strip()
                if aux:
                    q = (
                        "assertz(kb_dynamic:auxiliary_verb("
                        f"{self._pl_quote_atom(tense)}, {person}, {self._pl_quote_atom(plurality)}, {neg}, {self._pl_quote_atom(aux)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} auxiliary_verb")
            return True
        except Exception as e:
            logger.error(f"  ✗ auxiliary_verbs yüklenemedi: {e}")
            return False

    def _load_irregular_verbs(self, db) -> bool:
        logger.info("\n[RULE] irregular_verbs -> kb_dynamic:irregular_verb/4")
        try:
            col = db["irregular_verbs"]
            count = 0
            for doc in col.find():
                base = (doc.get("base") or "").strip()
                past = (doc.get("past") or "").strip()
                pp = (doc.get("past_participle") or "").strip()
                ing = (doc.get("present_participle") or "").strip()
                if base and (past or pp or ing):
                    q = (
                        "assertz(kb_dynamic:irregular_verb("
                        f"{self._pl_quote_atom(base)}, {self._pl_quote_atom(past)}, {self._pl_quote_atom(pp)}, {self._pl_quote_atom(ing)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} irregular_verb")
            return True
        except Exception as e:
            logger.error(f"  ✗ irregular_verbs yüklenemedi: {e}")
            return False

    def _load_turkish_irregular_roots(self, db) -> bool:
        logger.info("\n[RULE] turkish_irregular_roots -> kb_dynamic:turkish_irregular_root/2")
        try:
            col = db["turkish_irregular_roots"]
            count = 0
            for doc in col.find():
                # örnek alan isimleri değişebilir; sizde nasıl ise uyarlayın
                src = (doc.get("source") or doc.get("from") or doc.get("narrow") or doc.get("alternate") or "").strip()
                root = (doc.get("root") or doc.get("to") or doc.get("wide") or doc.get("canonical") or "").strip()
                if src and root:
                    q = (
                        "assertz(kb_dynamic:turkish_irregular_root("
                        f"{self._pl_quote_atom(src)}, {self._pl_quote_atom(root)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} turkish_irregular_root")
            return True
        except Exception as e:
            logger.error(f"  ✗ turkish_irregular_roots yüklenemedi: {e}")
            return False

    def _load_case_suffixes(self, db) -> bool:
        logger.info("\n[RULE] case_suffixes -> kb_dynamic:case_suffix/4")
        try:
            col = db["case_suffixes"]
            count = 0
            for doc in col.find():
                case = (doc.get("case") or "unknown").strip()
                prep = (doc.get("english_prep") or "").strip()
                harmony = (doc.get("harmony_type") or "unknown").strip()
                suffixes = doc.get("suffixes") or []
                if isinstance(suffixes, list):
                    for suf in suffixes:
                        suf = (suf or "").strip()
                        if suf:
                            q = (
                                "assertz(kb_dynamic:case_suffix("
                                f"{self._pl_quote_atom(case)}, {self._pl_quote_atom(suf)}, {self._pl_quote_atom(prep)}, {self._pl_quote_atom(harmony)}"
                                "))"
                            )
                            if self._q(q):
                                count += 1
            logger.info(f"  ✓ {count} case_suffix")
            return True
        except Exception as e:
            logger.error(f"  ✗ case_suffixes yüklenemedi: {e}")
            return False

    def _load_question_particles(self, db) -> bool:
        logger.info("\n[RULE] question_particles -> kb_dynamic:question_particle/1")
        try:
            col = db["question_particles"]
            count = 0
            for doc in col.find():
                # Gerçek veri (Excel importu) `suffixes` listesi kullanıyor (mı/mi/mu/mü
                # + kişiye özel bileşik formlar: mıyım/mısın/...); admin formu tekil
                # `particle` kaydediyor. İkisi de kabul edilir. ÖNEMLİ: bu koleksiyon
                # daha önce hiçbir alanı eşleşmediği için 0 fact üretiyordu — soru
                # tespitinin (tr_sentence.pl) çalışmamasının asıl nedeni buydu.
                for p in self._suffix_list(doc, "particle", "suffix", "value"):
                    q = f"assertz(kb_dynamic:question_particle({self._pl_quote_atom(p)}))"
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} question_particle")
            return True
        except Exception as e:
            logger.error(f"  ✗ question_particles yüklenemedi: {e}")
            return False

    # =====================================================================
    # COLLOCATIONS / NGRAMS / FREQ  (sende vardı, aynen taşıdım)
    # =====================================================================
    def _load_collocations(self, db) -> bool:
        logger.info("\n[STAT] collocations -> collocation_fact")
        try:
            col = db["collocations"]
            count = 0
            for doc in col.find():
                w1 = (doc.get("word1") or "").strip()
                w2 = (doc.get("word2") or "").strip()
                # Gerçek veri `strength`'i 0..1 arası float tutuyor (ör. 0.92); eski kod
                # _to_int ile bunu doğrudan 0'a yuvarlıyordu. 0..1 aralığındaysa 0..100
                # tamsayıya ölçeklenir (Score alanlarıyla tutarlı), değilse olduğu gibi yuvarlanır.
                raw_strength = doc.get("strength", doc.get("score", 0))
                strength_f = self._to_float(raw_strength, default=0.0)
                strength = round(strength_f * 100) if 0 <= strength_f <= 1 else int(round(strength_f))
                if w1 and w2:
                    q = (
                        "assertz(kb_dynamic:collocation_fact("
                        f"{self._pl_quote_atom(w1)}, {self._pl_quote_atom(w2)}, {strength}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} collocation_fact")
            return True
        except Exception as e:
            logger.error(f"  ✗ collocations yüklenemedi: {e}")
            return False

    def _load_ngrams(self, db) -> bool:
        logger.info("\n[STAT] ngrams -> ngram_fact")
        try:
            col = db["ngrams"]
            count = 0
            for doc in col.find():
                words = doc.get("words") or []
                # Gerçek veri `probability`/`score` değil, ham `frequency` sayacı tutuyor
                # (ör. 125000); eski kod bu alanı hiç okumadığı için prob hep 0.0 kalıyordu.
                prob = self._to_float(
                    doc.get("probability", doc.get("score", doc.get("frequency", 0.0))),
                    default=0.0,
                )
                if words and isinstance(words, list):
                    wl = "[" + ", ".join([self._pl_quote_atom(w) for w in words]) + "]"
                    q = f"assertz(kb_dynamic:ngram_fact({wl}, {prob}))"
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} ngram_fact")
            return True
        except Exception as e:
            logger.error(f"  ✗ ngrams yüklenemedi: {e}")
            return False

    def _load_word_frequencies(self, db) -> bool:
        logger.info("\n[STAT] word frequencies -> word_freq_fact")
        try:
            count = 0
            if "frequencies" in db.list_collection_names():
                col = db["frequencies"]
                for doc in col.find():
                    w = (doc.get("word") or "").strip()
                    f = self._to_int(doc.get("frequency", 10), default=10)
                    if w:
                        q = f"assertz(kb_dynamic:word_freq_fact({self._pl_quote_atom(w)}, {f}))"
                        if self._q(q):
                            count += 1

            words_col = db["words"]
            for doc in words_col.find():
                tr = (doc.get("tr") or "").strip()
                for m in (doc.get("meanings") or []):
                    fr = m.get("frequency")
                    if tr and fr is not None:
                        f = self._to_int(fr, default=10)
                        q = f"assertz(kb_dynamic:word_freq_fact({self._pl_quote_atom(tr)}, {f}))"
                        if self._q(q):
                            count += 1

            logger.info(f"  ✓ {count} word_freq_fact")
            return True
        except Exception as e:
            logger.error(f"  ✗ frequencies yüklenemedi: {e}")
            return False

    # =====================================================================
    # STATS
    # =====================================================================
    def _print_statistics(self) -> None:
        logger.info("\n" + "=" * 70)
        logger.info("YÜKLENEN VERİ İSTATİSTİKLERİ")
        logger.info("=" * 70)

        stats = [
            ("meaning_fact", "kb_dynamic:meaning_fact(_, _, _, _, _)"),
            ("verb_root", "kb_dynamic:verb_root(_, _, _)"),
            ("noun_root", "kb_dynamic:noun_root(_, _, _, _, _)"),
            ("tense_suffix", "kb_dynamic:tense_suffix(_, _, _)"),
            ("person_suffix", "kb_dynamic:person_suffix(_, _, _, _)"),
            ("auxiliary_verb", "kb_dynamic:auxiliary_verb(_, _, _, _, _)"),
            ("irregular_verb", "kb_dynamic:irregular_verb(_, _, _, _)"),
            ("case_suffix", "kb_dynamic:case_suffix(_, _, _, _)"),
            ("question_particle", "kb_dynamic:question_particle(_)"),
            ("collocation_fact", "kb_dynamic:collocation_fact(_, _, _)"),
            ("ngram_fact", "kb_dynamic:ngram_fact(_, _)"),
            ("word_freq_fact", "kb_dynamic:word_freq_fact(_, _)"),
        ]

        for name, patt in stats:
            try:
                q = f"findall(X, {patt}, L), length(L, Count)"
                r = list(self.prolog.query(q))
                c = r[0].get("Count", 0) if r else 0
                logger.info(f"  {name:20s}: {c:5d}")
            except Exception:
                logger.info(f"  {name:20s}: Kontrol edilemedi")

        logger.info("=" * 70)

    def _load_negation_suffixes(self, db) -> bool:
        logger.info("\n[RULE] negation_suffixes -> kb_dynamic:negation_suffix/2")
        try:
            col = db["negation_suffixes"]
            count = 0
            for doc in col.find():
                # Gerçek veri (Excel importu) `suffixes` listesi + `type` kullanıyor;
                # admin panel formu tekil `suffix`/`neg_suffix` kaydedebiliyor. İkisi de kabul edilir.
                typ = (doc.get("type") or doc.get("negation_type") or "standard").strip()
                for suf in self._suffix_list(doc, "suffix", "neg_suffix"):
                    q = (
                        "assertz(kb_dynamic:negation_suffix("
                        f"{self._pl_quote_atom(suf)}, {self._pl_quote_atom(typ)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} negation_suffix")
            return True
        except Exception as e:
            logger.error(f"  ✗ negation_suffixes yüklenemedi: {e}")
            return False

    def _load_copula_suffixes(self, db) -> bool:
        logger.info("\n[RULE] copula_suffixes -> kb_dynamic:copula_suffix/4")
        try:
            col = db["copula_suffixes"]
            count = 0
            for doc in col.find():
                # Gerçek veri (Excel importu) `suffixes` listesi kullanıyor; tekil `suffix`
                # da (admin panel formu) kabul edilir.
                tense = (doc.get("tense") or "present").strip()
                person = self._to_int(doc.get("person", 3), default=3)
                plurality = (doc.get("plurality") or "singular").strip()
                for suf in self._suffix_list(doc, "suffix"):
                    q = (
                        "assertz(kb_dynamic:copula_suffix("
                        f"{self._pl_quote_atom(suf)}, {self._pl_quote_atom(tense)}, {person}, {self._pl_quote_atom(plurality)}"
                        "))"
                    )
                    if self._q(q):
                        count += 1
            logger.info(f"  ✓ {count} copula_suffix")
            return True
        except Exception as e:
            logger.error(f"  ✗ copula_suffixes yüklenemedi: {e}")
            return False