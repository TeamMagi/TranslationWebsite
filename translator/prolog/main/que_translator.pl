:- encoding(utf8).
:- module(que_translator, [cevir/2, cevir/4]).

:- discontiguous tokenize_sentence/2.

:- use_module('../turkish/tr_sentence').
:- use_module('../english/en_rules').
:- use_module('../kb/kb_dynamic', []).
:- use_module(library(http/json)).
:- use_module(library(lists)).
:- use_module(library(apply)).

/* =============================================================================
   FAZ 2 NOTU (Prolog Katmani Derinlestirme Plani):

   cevir/2 -> cevir/4'e genisletildi: Confidence (0..100 tamsayi) ve
   DerivationJson (tek bir JSON string) eklendi. cevir/2 GERIYE UYUMLULUK
   ICIN korunuyor (eski 'Translation failed' sentinel'i dahil) ama artik
   cevir/4 uzerine kurulu bir shim.

   ONEMLI: cevir/4'un 'Translation failed' KARSILIGI UYDURULMADI - fail
   durumunda Output=none, Confidence=0 doner ve Derivation YINE DE
   uretilir (kelime-seviyesi analiz artik tr_sentence.pl'nin Faz 2
   duzeltmesi sayesinde neredeyse hic fail etmiyor - bkz. tr_sentence.pl).
============================================================================= */

% =============================================================================
% ANA ÇEVİRİ YÜKLEMİ (cevir/4)
% =============================================================================
cevir(Sentence, Output, Confidence, DerivationJson) :-
    tokenize_sentence(Sentence, Words),
    tr_sentence:analyze_sentence(Words, Analyses),
    !,
    ( build_english_sentence(Analyses, OutAtom)
    -> Output = OutAtom,
       compute_confidence(Analyses, Confidence)
    ;  Output = none,
       Confidence = 0
    ),
    build_derivation_json(Words, Analyses, Confidence, Output, DerivationJson).

% analyze_sentence bile fail ederse (ör. bos/gecersiz girdi) - bos derivation.
cevir(_, none, 0, DerivationJson) :-
    build_derivation_json([], [], 0, none, DerivationJson).

% --- ESKI ISIMLI SHIM (geriye uyumluluk) ---
% Python kodu "Translation failed" metnini görünce AI'ya geçecek (eski davranis).
cevir(Sentence, Output) :-
    cevir(Sentence, Output0, _Confidence, _DerivationJson),
    Output0 \= none,
    !,
    Output = Output0.
cevir(_, 'Translation failed').

% --- TOKENIZER ---
tokenize_sentence(Sentence, Words) :-
    nonvar(Sentence),
    ( atom(Sentence) -> AtomSent = Sentence ; atom_string(AtomSent, Sentence) ),
    atom_string(AtomSent, StrSent),
    split_string(StrSent, " ", " ", StringWords),
    maplist(string_to_lower_atom, StringWords, Words).

string_to_lower_atom(Str, LowerAtom) :-
    string_lower(Str, LowerStr),
    atom_string(LowerAtom, LowerStr).
tokenize_sentence(Sentence, []) :- var(Sentence).
tokenize_sentence('', []).

% --- CÜMLE İNŞASI ---
% Explicit özne var mı kontrol et → varsa fiil içindeki pronoun'u atla

build_english_sentence(Analyses, Out) :-
    partition_unknowns(Analyses, KnownAnalyses, UnknownSurfaces),
    extract_verb(KnownAnalyses, VerbAnalysis, EnRoot, OtherAnalyses),
    partition_roles(OtherAnalyses, Subject, Object, Indirects),

    % Eğer cümlede açık özne varsa fiil Subject üretmeden oluşturulsun
    ( Subject \= ''
    ->  verb_chunk_no_subject(VerbAnalysis, EnRoot, VerbChunk)
    ;   verb_chunk_with_subject(VerbAnalysis, EnRoot, VerbChunk)
    ),

    ( Subject \= '' -> Parts1 = [Subject, VerbChunk] ; Parts1 = [VerbChunk] ),
    ( Object  \= '' -> append(Parts1, [Object],    Parts2) ; Parts2 = Parts1 ),
    ( Indirects \= [] -> append(Parts2, Indirects, Parts3) ; Parts3 = Parts2 ),
    % FAZ 2: cozulemeyen kelimeler (unknown) cumleden dusurulmez - yuzey
    % formlariyla sona eklenir. Bu, dogru dizilis GARANTI ETMEZ (o Faz 3/5'in
    % kapsamli sozdizimi isi) ama en azindan bilgi KAYBOLMAZ.
    ( UnknownSurfaces \= [] -> append(Parts3, UnknownSurfaces, FinalParts) ; FinalParts = Parts3 ),

    atomic_list_concat(FinalParts, ' ', Out).

% partition_unknowns/3: cat:unknown analizlerini surface formlariyla ayiklar.
partition_unknowns([], [], []).
partition_unknowns([A|Rest], Known, [Surface|Unk]) :-
    member(cat:unknown, A),
    member(surface:Surface, A),
    !,
    partition_unknowns(Rest, Known, Unk).
partition_unknowns([A|Rest], [A|Known], Unk) :-
    partition_unknowns(Rest, Known, Unk).

% --- FİİL İŞLEME ---
% extract_verb/4: VerbAnalysis + EnRoot + Others döndürür
extract_verb(Analyses, VerbAnalysis, EnRoot, Others) :-
    select(A, Analyses, Others),
    member(root:TrRoot, A),
    kb_dynamic:verb_root(TrRoot, EnRoot, _),
    VerbAnalysis = A, !.

% Özne ile birlikte tam fiil cümlesi (I came, she goes...)
verb_chunk_with_subject(A, EnRoot, VP) :-
    member(tense:Tense, A),
    member(person:Person, A),
    member(plurality:Plurality, A),
    ( member(negation:Neg, A) -> true ; Neg = false ),
    ( member(question:true, A)
    -> en_rules:build_question(EnRoot, Tense, Person, Plurality, VP)
    ;  en_rules:conjugate_english(EnRoot, Tense, Person, Plurality, Neg, VP)
    ).

% Sadece fiil çekimi — özne yok (explicit özne cümlede var)
verb_chunk_no_subject(A, EnRoot, VP) :-
    member(tense:Tense, A),
    member(person:Person, A),
    member(plurality:Plurality, A),
    ( member(negation:Neg, A) -> true ; Neg = false ),
    en_rules:conjugate_verb_only(EnRoot, Tense, Person, Plurality, Neg, VP).

% --- ÖGE AYIRISTIRMA (PARTITIONING) ---
partition_roles([], '', '', []).

partition_roles([A|Rest], Subj, Obj, [Ind|RestInd]) :-
    member(case:Case, A),
    member(Case, [dative, locative, ablative]),
    noun_phrase(A, Ind),
    partition_roles(Rest, Subj, Obj, RestInd), !.

partition_roles([A|Rest], Subj, Obj, Indirects) :-
    member(case:accusative, A),
    noun_phrase(A, Obj),
    partition_roles(Rest, Subj, '', Indirects), !.

partition_roles([A|Rest], Subj, Obj, Indirects) :-
    (member(case:nominative, A) ; \+ member(case:_, A)),
    noun_phrase(A, Subj),
    partition_roles(Rest, '', Obj, Indirects), !.

partition_roles([_|Rest], Subj, Obj, Ind) :-
    partition_roles(Rest, Subj, Obj, Ind).

% --- NOUN PHRASE ---
% İsim ifadesi
noun_phrase(A, Phrase) :-
    member(eng:Eng, A),
    \+ member(type:pronoun, A),
    ( member(possessive:Poss, A), Poss \= "yok"
    -> possessive_pronoun(Poss, MyYour),
       format(atom(BasePhrase), "~w ~w", [MyYour, Eng])
    ;  BasePhrase = Eng
    ),
    ( member(case:Case, A)
    -> case_preposition(Case, Prep),
       ( Prep == '' -> Phrase = BasePhrase
       ; format(atom(Phrase), "~w ~w", [Prep, BasePhrase])
       )
    ; Phrase = BasePhrase
    ).

% Zamir ifadesi
noun_phrase(A, Phrase) :-
    member(type:pronoun, A),
    member(eng:Eng, A),
    ( member(case:Case, A)
    -> case_preposition(Case, Prep),
       ( Prep == '' -> Phrase = Eng
       ; format(atom(Phrase), "~w ~w", [Prep, Eng])
       )
    ; Phrase = Eng
    ).

possessive_pronoun("1s", my).
possessive_pronoun("2s", your).
possessive_pronoun("3s", "his/her").
possessive_pronoun("1p", our).
possessive_pronoun("2p", your).
possessive_pronoun("3p", their).
possessive_pronoun(_, '').

case_preposition(dative, to) :- !.
case_preposition(ablative, from) :- !.
case_preposition(locative, in) :- !.
case_preposition(genitive, of) :- !.
case_preposition(accusative, '') :- !.
case_preposition(none, '') :- !.
case_preposition(_, '').

/* =============================================================================
   FAZ 2: GÜVEN SKORU + JSON TÜRETME
============================================================================= */

% compute_confidence(+Analyses, -Confidence)
% Her analizin score: anahtari (yoksa 100 - yapisal olarak taninan ama
% Faz 1 skorlamasindan gecmeyen soru/sifat-tamlamasi gibi kaliplar icin
% notr varsayim) ortalamasi alinir. Unknown analizler score:0 tasidigi
% icin ortalamayi dogal olarak asagi ceker - ayrica bir "unknown cezasi"
% formulune gerek yok.
compute_confidence([], 0) :- !.
compute_confidence(Analyses, Confidence) :-
    maplist(analysis_score, Analyses, Scores),
    sum_list(Scores, Sum),
    length(Scores, N),
    Avg is round(Sum / N),
    Confidence is max(0, min(100, Avg)).

analysis_score(A, Score) :-
    ( member(score:S, A) -> Score = S ; Score = 100 ).

% build_derivation_json(+Words, +Analyses, +Confidence, +Output, -Json)
% Tum turetme surecini tek bir JSON string'e serilestirir - PySWIP'in
% yuvalanmis terimleri kirilgan sekilde deserialize etmesi yerine, sinirdan
% TEK bir string gecer (bkz. plan "Serilestirme: JSON koprusu").
build_derivation_json(Words, Analyses, Confidence, Output, Json) :-
    ( Output == none -> OutStr = "" ; format(atom(OutStr), "~w", [Output]) ),
    pad_words(Words, Analyses, PaddedWords),
    maplist(analysis_to_dict, PaddedWords, Analyses, WordDicts),
    Root = _{output: OutStr, confidence: Confidence, words: WordDicts},
    with_output_to(string(Json), json_write_dict(current_output, Root)).

% Words ve Analyses ayni uzunlukta olmali (analyze_sentence/2 tokenlarla
% bire-bir orantili degil - sifat+isim/soru-eki gibi bigram kurallar 2
% kelimeyi TEK bir analize indirger). Boyle durumlarda hangi kelimenin
% hangi analize karsilik geldigini tam kurtaramayiz; guvenli fallback:
% uzunluklar farkliysa kelimeleri ayri, "surface" bilgisiz dondur.
pad_words(Words, Analyses, Words) :-
    length(Words, N), length(Analyses, N), !.
pad_words(_, Analyses, Placeholder) :-
    length(Analyses, N),
    length(Placeholder, N),
    maplist(=('(bigram)'), Placeholder).

analysis_to_dict(WordFallback, A, Dict) :-
    ( member(surface:Surf, A) -> true
    ; member(root:Surf, A) -> true
    ; Surf = WordFallback
    ),
    ( member(cat:Cat, A) -> true ; Cat = other ),
    ( member(score:Score, A) -> true ; Score = 100 ),
    ( member(steps:Steps, A) -> maplist(step_to_dict, Steps, StepDicts) ; StepDicts = [] ),
    % FAZ 3: root/tense/person/eng ayrica ACIK ALANLAR olarak eklendi - bu,
    % translation.html'deki (onceden hicbir zaman dolmayan) "Analiz
    % Detaylari" bloğunu bedavaya canlandirir (bkz. views.py).
    ( member(root:Root, A) -> true ; Root = null ),
    ( member(tense:Tense, A) -> true ; Tense = null ),
    ( member(person:Person, A) -> true ; Person = null ),
    ( member(eng:Eng, A) -> true ; Eng = null ),
    format(atom(SurfStr), "~w", [Surf]),
    Dict = _{surface: SurfStr, cat: Cat, score: Score, steps: StepDicts,
              root: Root, tense: Tense, person: Person, eng: Eng}.

step_to_dict(step(Stage, Rule, Detail, Delta), _{stage: Stage, rule: Rule, detail: DetailStr, delta: Delta}) :-
    format(atom(DetailStr), "~p", [Detail]).
