:- encoding(utf8).
:- module(tr_copula, [
    analyze_copula_nd/2
]).

:- use_module('../kb/kb_dynamic').
:- use_module(tr_analysis).
:- use_module(tr_nouns).

/* =============================================================================
   FAZ 4 (Prolog Katmani Derinlestirme Plani): KOPULA (EK-FİİL) ANALİZİ

   Turkce'de yuklem (isim/sifat) + ek-fiil (-yim/-sin/-dir vb.) BIRLESIK TEK
   TOKEN olarak gelir: "öğrenciyim" = öğrenci + yim. Bu modul once ek-fiil
   ekini kb_dynamic:copula_suffix/4 uzerinden soyar (kaynastirma unsuzu -y-
   dahil DB'deki suffix listesinde zaten var, ör. "yim"), ardindan kalan
   govdeyi isim/sifat kokü olarak cozer.

   TASARIM NOTU: Bu, tr_nouns.pl'in KENDI iyelik-soyma pipeline'ina
   ENTEGRE EDILMEDI - ayri, bagimsiz bir aday kaynagi olarak tr_sentence.pl'in
   cok-kategorili havuzuna eklenir (bkz. tr_sentence.pl:raw_candidate/3).
   Boylece "öğrenciyim" icin tr_nouns'un olasi (ve basarisiz kalan) iyelik-
   okuma girisimi ile bu modulun kopula-okumasi CAKISMAZ - ikisi BAGIMSIZ
   adaylar olarak Faz 3'un skorlama/Viterbi mekanizmasinda rekabet eder.
============================================================================= */

safe_atom_string(Input, Str) :-
    ( var(Input) -> Str = ""
    ; atom(Input) -> atom_string(Input, Str)
    ; string(Input) -> Str = Input
    ; Str = ""
    ).
safe_string_atom(Input, Atom) :-
    ( var(Input) -> Atom = ''
    ; string(Input) -> atom_string(Atom, Input)
    ; atom(Input) -> Atom = Input
    ; Atom = ''
    ).

% analyze_copula_nd(+Word, -an(copula, w(Word), Feats, Score, Steps))
analyze_copula_nd(Word, an(copula, w(Word), Feats, Score, Steps)) :-
    safe_atom_string(Word, WordStr),
    string_lower(WordStr, LowerStr),
    safe_string_atom(LowerStr, LowerWord),
    strip_copula_suffix_nd(LowerWord, Stem, Tense, Person, Plurality, CopStep),
    predicate_stem_nd(Stem, Eng, PredType, PredStep),
    Feats = [root:Stem, eng:Eng, predtype:PredType, tense:Tense, person:Person, plurality:Plurality, negation:false],
    Steps = [CopStep, PredStep],
    tr_analysis:steps_score(Steps, Score).

% --- KOPULA EKI SOYMA ---
strip_copula_suffix_nd(Word, Stem, Tense, Person, Plurality, step(copula, matched, Suffix, 10)) :-
    kb_dynamic:copula_suffix(Suffix, Tense, Person, Plurality),
    safe_atom_string(Suffix, SufStr),
    string_length(SufStr, L), L > 0,
    safe_atom_string(Word, WordStr),
    string_concat(StemStr, SufStr, WordStr),
    StemStr \= "",
    safe_string_atom(StemStr, Stem).

% --- YÜKLEM GÖVDESİ (isim/sifat kokü) ---
predicate_stem_nd(Stem, Eng, noun, step(predicate, noun_stem, Eng, 5)) :-
    tr_analysis:best_reading(tr_nouns:analyze_noun_nd(Stem), an(noun,_,Feats0,_,_)),
    member(eng:Eng, Feats0).
predicate_stem_nd(Stem, Eng, adj, step(predicate, adj_stem, Eng, 5)) :-
    kb_dynamic:meaning_fact(Stem, Eng, adj, _, _).
% Dogrulanmamis fallback: govde hicbir tabloda yoksa oldugu gibi kullan -
% agir cezali (tr_verbs'teki unverified_identity ile ayni felsefe, bkz.
% Faz 1 - "fallback klozlari silinmez, cezalandirilir").
predicate_stem_nd(Stem, Stem, unknown, step(predicate, unverified, Stem, -40)).
