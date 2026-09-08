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
    ( build_english_sentence(Analyses, OutAtom, PredKind)
    -> Output = OutAtom,
       compute_confidence(Analyses, Confidence0),
       % FAZ 4: baglamsiz TEK KELIMELIK "cumleler" (ör. "gül" -> "is rose")
       % implicit_copula fallback'inin EN ZAYIF varsayimidir - hicbir acik
       % dilbilgisel isaret (kopula eki, "değil", vb.) YOK, sadece "elde ne
       % varsa kopula yuklemi say" varsayimi. Kelimenin KENDI morfolojik
       % skoru (110-130 gibi) yuksek olsa bile bu, cok kelimeli bir isim
       % cumlesindeki (ör. "hava güzel", "bu kitap kırmızı" - GERCEK ozne+
       % yuklem yapisi VAR) implicit_copula ile AYNI guvenilirlikte DEGIL.
       % Sadece TEK kelimelik durumda ceza uygulanir - coklu kelimeli
       % (yapisal olarak daha guvenilir) implicit-kopula cumleleri
       % etkilenmez.
       ( PredKind == implicit_copula, length(Analyses, 1)
       -> Confidence is max(0, Confidence0 - 40)
       ;  Confidence = Confidence0
       )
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

build_english_sentence(Analyses, Out, PredKind) :-
    partition_unknowns(Analyses, KnownAnalyses, UnknownSurfaces),
    extract_predicate(KnownAnalyses, PredAnalysis, PredKind, EnRoot, OtherAnalyses),
    partition_roles(OtherAnalyses, Subject, Object0, Indirects),
    % FAZ 5d: PredAnalysis'in object_clause: tasidigi bir gomulu nesne
    % cumlesi varsa (ör. "geldiğini gördüm" -> "that he/she came"),
    % partition_roles'un normal (bu durumda bos olan) Object'inin YERINE
    % kullanilir.
    ( member(object_clause:ObjClause, PredAnalysis) -> Object = ObjClause ; Object = Object0 ),

    ( PredKind == verb
    -> ( Subject \= ''
       ->  verb_chunk_no_subject(PredAnalysis, EnRoot, VerbChunk)
       ;   verb_chunk_with_subject(PredAnalysis, EnRoot, VerbChunk)
       )
    ;  % copula | implicit_copula (FAZ 4 - isim cümleleri)
       copula_chunk(Subject, PredAnalysis, EnRoot, VerbChunk)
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

% --- YÜKLEM (FİİL / KOPULA) TESPİTİ ---
% extract_predicate/5: PredAnalysis + PredKind (verb|copula|implicit_copula)
% + EnRoot + Others döndürür.
%
% FAZ 4: eskiden sadece FİİL aranırdı (extract_verb/4) - fiilsiz cümleler
% ("hava güzel") KOMPLE fail ediyordu. Artik once fiil, sonra ACIK kopula
% (ör. "öğrenciyim", "doktor değil") denenir; hicbiri yoksa SON CARE olarak
% cumledeki ilk isim/sifat okumasi ÖRTÜK 3.tekil simdiki-zaman kopula
% yuklemi sayilir ("hava güzel" -> "the weather IS nice") - Turkce'de
% kopula dusurme cok yaygindir. Bu bir VARSAYIMDIR (kesin dilbilgisel
% isaret degil), ama fail etmekten iyidir.
extract_predicate(Analyses, PredAnalysis, verb, EnRoot, Others) :-
    select(A, Analyses, Others),
    member(cat:verb, A),
    member(root:TrRoot, A),
    kb_dynamic:verb_root(TrRoot, EnRoot, _),
    PredAnalysis = A, !.

extract_predicate(Analyses, PredAnalysis, copula, EnRoot, Others) :-
    select(A, Analyses, Others),
    member(cat:copula, A),
    member(eng:EnRoot, A),
    PredAnalysis = A, !.

% NOT: implicit_copula, LISTENIN SONUNDAN basa dogru arar (reverse +
% select) - Turkce yuklem-SONDA bir dil (SOV); "hava güzel" icin yuklem
% "güzel" (SON kelime), "hava" (İLK kelime) OZNE olmali. Duz select/3
% listenin BASINDAN eslesirdi ("hava"yi yanlislikla yuklem yapardi).
extract_predicate(Analyses, PredAnalysis, implicit_copula, EnRoot, Others) :-
    reverse(Analyses, RevAnalyses),
    select(A, RevAnalyses, RevOthers),
    member(cat:CatA, A), member(CatA, [noun, adj]),
    member(eng:EnRoot, A),
    PredAnalysis = A,
    reverse(RevOthers, Others), !.

% --- KOPULA İŞLEME (FAZ 4) ---
% copula_chunk(+Subject, +PredAnalysis, +EnRoot, -VP)
% Subject cumlede acikca varsa (ör. "o doktor değil" -> Subject='he/she')
% ONUN kisi/cogullugunu KULLANMAK gerekir, ama partition_roles zaten
% Subject'i STRING olarak urettigi icin (İngilizce kelime, ör. 'he/she')
% buradan Person/Plurality geri cikaramayiz - bu yuzden PredAnalysis'in
% KENDI (varsayilan 3.tekil) person/plurality'si kullanilir. Ozne acikca
% 1./2. sahis bir zamirse (ör. "ben ... değil") kopula formu YANLIS
% olabilir (says "is" olmasi gerekirken) - bilinen sinirlama, kapsam disi
% (bkz. tr_copula.pl basindaki NOT).
copula_chunk(_Subject, A, EnRoot, VP) :-
    ( member(person:Person, A) -> true ; Person = 3 ),
    ( member(plurality:Plurality, A) -> true ; Plurality = singular ),
    ( member(negation:Neg, A) -> true ; Neg = false ),
    en_rules:conjugate_copula(Person, Plurality, Neg, Aux),
    predicate_np(A, EnRoot, NP),
    format(atom(VP), "~w ~w", [Aux, NP]).

% predicate_np/3: isim yuklemi icin a/an artikeli ekler (ör. "student" ->
% "a student"), sifat yuklemi icin EKLEMEZ (ör. "nice" -> "nice").
% Tam artikel dogrulugu (the/a/an ayrimi) hedeflenmiyor - bkz. plan Faz 4.
predicate_np(A, EnRoot, NP) :-
    member(predtype:noun, A), !,
    en_rules:add_article(EnRoot, NP).
predicate_np(_, EnRoot, EnRoot).

% Özne ile birlikte tam fiil cümlesi (I came, she goes...)
verb_chunk_with_subject(A, EnRoot, VP) :-
    member(tense:Tense, A),
    member(person:Person, A),
    member(plurality:Plurality, A),
    ( member(negation:Neg, A) -> true ; Neg = false ),
    ( member(question:true, A)
    -> en_rules:build_question(EnRoot, Tense, Person, Plurality, VP0)
    ;  en_rules:conjugate_english(EnRoot, Tense, Person, Plurality, Neg, VP0)
    ),
    append_clause_suffix(A, VP0, VP).

% Sadece fiil çekimi — özne yok (explicit özne cümlede var)
verb_chunk_no_subject(A, EnRoot, VP) :-
    member(tense:Tense, A),
    member(person:Person, A),
    member(plurality:Plurality, A),
    ( member(negation:Neg, A) -> true ; Neg = false ),
    en_rules:conjugate_verb_only(EnRoot, Tense, Person, Plurality, Neg, VP0),
    append_clause_suffix(A, VP0, VP).

% --- FAZ 5a/5b: MASTAR TÜMLECİ / ZARF-FİİL EKİ ---
% append_clause_suffix/3: tr_sentence.pl'in segment_words/2'sinde
% eklenen complement:/adverbial: anahtarlarini cekilmis fiile ekler.
% complement (mastar tümleci): "want" + "to come" -> "want to come"
% adverbial (zarf-fiil):
%   manner   (-erek/-arak): "came" + "running" -> "came running"
%   temporal (-ince ailesi): "left" + "upon coming" -> "left upon coming"
append_clause_suffix(A, VP0, VP) :-
    member(complement:CompEn, A), !,
    format(atom(VP), "~w to ~w", [VP0, CompEn]).
append_clause_suffix(A, VP0, VP) :-
    member(adverbial:AdvEnRoot, A),
    member(adverbial_type:temporal, A), !,
    en_rules:get_present_participle(AdvEnRoot, AdvGerund),
    format(atom(VP), "~w upon ~w", [VP0, AdvGerund]).
append_clause_suffix(A, VP0, VP) :-
    member(adverbial:AdvEnRoot, A), !,
    en_rules:get_present_participle(AdvEnRoot, AdvGerund),
    format(atom(VP), "~w ~w", [VP0, AdvGerund]).
append_clause_suffix(_, VP, VP).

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

% DUZELTME (Faz 4): case:none (tr_nouns'un hal eki bulunamadiginda urettigi
% ACIK deger) eskiden bu guard'a UYMUYORDU - ne case:nominative ne de
% "case: anahtari hic yok" (case:none, anahtar VAR ama degeri 'none')
% oldugu icin bu kloz atlanip catch-all klozda (asagida) SESSIZCE
% DUSUYORDU. Gercek veriyle bulundu: "ben" (case:nominative bekleniyordu)
% Faz 3'un kategori-arasi rekabetinde bazen bir NOUN okumasi (case:none)
% olarak kazanabiliyor - bu durumda ozne TAMAMEN KAYBOLUYORDU.
partition_roles([A|Rest], Subj, Obj, Indirects) :-
    ( member(case:nominative, A) ; member(case:none, A) ; \+ member(case:_, A) ),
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
