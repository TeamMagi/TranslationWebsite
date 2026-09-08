:- encoding(utf8).
:- module(tr_sentence, [analyze_sentence/2, best_analysis_seq/3]).

:- use_module('./tr_verbs.pl').
:- use_module('./tr_nouns.pl').
:- use_module('./tr_copula.pl').
:- use_module('./tr_clause.pl').
:- use_module('../kb/kb_dynamic.pl').
:- use_module(tr_analysis).
:- use_module('../kb/scoring.pl').
% FAZ 5d: get_present_participle/subject_pronoun/get_past_simple
% dogrudan burada (segment_words icinde) kullaniliyor - yan cumle
% urettigi ic-cumle metnini kurmak icin.
:- use_module('../english/en_rules.pl').
:- use_module(library(lists)).
:- use_module(library(apply)).

/* =============================================================================
   FAZ 3 (Prolog Katmani Derinlestirme Plani): CÜMLE-SEVİYESİ SEÇİM

   analyze_sentence/2 artik iki asamali calisir:

   1) SEGMENTASYON (segment_words/2): token listesi, "resolved" (soru-eki
      bigrami/sifat-tamlamasi gibi YAPISAL OLARAK KESIN 2-token kaliplar -
      bunlarda gercek belirsizlik yok, Faz 1 oncesi de deterministikti) ve
      "raw" (tek token, ADAY URETIMI gerekir) segmentlerine ayrilir.

   2) VITERBI/BEAM ARAMA (best_analysis_seq/3): her "raw" segment icin
      tr_verbs/tr_nouns'un _nd cekirdeklerinden TOP-K aday toplanir (Faz
      1'de sadece EN IYI aday aliniyordu - kategori-ICI belirsizlik
      cozuluyordu ama kategori-ARASI degil). Artik fiil VE isim okumalari
      AYNI yarista rekabet ediyor - "okula" gibi kelimelerin (hem "oku"+la
      fiil hem "okul"+a isim okunabilir) DOGRU kategoriyi SKORLA secmesi
      buradan geliyor. Komsu adaylar arasi baglam uyumu scoring.pl'deki
      transition_score/3 ile (collocation_fact/ngram_fact - Faz 0'dan beri
      yuklenen ama hic kullanilmayan tablolar) olculur.

   analyze_sentence/2 DIS ARAYUZU (que_translator.pl'in kullandigi) HİÇ
   DEGİŞMEDİ - hala Words listesi alip Feats-listesi-listesi dondurur. Bu,
   Desen A'nin (nondeterministik cekirdek + eski-isimli shim) cumle
   seviyesinde uygulanmis hali.
============================================================================= */

analyze_sentence([], []) :- !.
analyze_sentence(Words, Analyses) :-
    best_analysis_seq(Words, Analyses, _Score).

% =============================================================================
% SEGMENTASYON
% =============================================================================
% segment_words(+Words, -Segments)
% Segments: resolved(Feats) | raw(Word)
segment_words([], []).
segment_words([Word, Particle | Rest], [resolved(Analysis) | RestSeg]) :-
    is_question_particle(Particle),
    tr_analysis:best_reading(tr_verbs:analyze_verb_nd(Word), an(verb,_,Feats,Score,Steps)),
    !,
    Analysis = [cat:verb, question:true, score:Score, steps:Steps | Feats],
    segment_words(Rest, RestSeg).
segment_words([Adj, Noun | Rest], [resolved(Analysis) | RestSeg]) :-
    is_adjective(Adj, AdjEng),
    tr_analysis:best_reading(tr_nouns:analyze_noun_nd(Noun), an(noun,_,Feats,Score,Steps)),
    !,
    member(eng:NounEng, Feats),
    format(atom(NewEng), "~w ~w", [AdjEng, NounEng]),
    select(eng:_, Feats, Temp),
    Analysis = [cat:noun, score:Score, steps:Steps, eng:NewEng | Temp],
    segment_words(Rest, RestSeg).
% FAZ 4: "X değil" - kopula OLUMSUZLAMA parcaciği. "değil" ayri bir
% kelimedir (ek degil), bu yuzden BIGRAM olarak ele alinir. KAPSAM: sadece
% "cıplak yüklem + değil" (ör. "doktor değil", "güzel değil") - kisi
% varsayilan 3.tekildir (gercek ozne cumlede baska yerde bir zamirse, ör.
% "ben ... değil" yerine dogrusu "değilim" olurdu - o durum kapsam disi,
% bkz. tr_copula.pl basindaki NOT).
segment_words([Word, 'değil' | Rest], [resolved(Analysis) | RestSeg]) :-
    predicate_candidate(Word, Feats0, Score0),
    !,
    Steps = [step(lexicon, negation_particle, 'değil', 0)],
    Analysis = [cat:copula, score:Score0, steps:Steps, tense:present,
                person:3, plurality:singular, negation:true | Feats0],
    segment_words(Rest, RestSeg).

% FAZ 5a: mastar tumleci ("gelmek istiyorum" -> "I want to come"). "Xmek/
% Xmak" bir sonraki kelimenin (ana fiil) TÜMLECİ olarak eklenir - ana
% fiilin KENDI tense/person/plurality'si (istiyorum'unki) korunur,
% complement: anahtari ile "to <infEnRoot>" son ekte eklenir.
segment_words([InfWord, MainWord | Rest], [resolved(Analysis) | RestSeg]) :-
    tr_clause:strip_infinitive_nd(InfWord, InfRoot, InfStep),
    kb_dynamic:verb_root(InfRoot, InfEnRoot, _),
    tr_analysis:best_reading(tr_verbs:analyze_verb_nd(MainWord), an(verb,_,MainFeats,Score,MainSteps)),
    !,
    Analysis = [cat:verb, score:Score, steps:[InfStep|MainSteps], complement:InfEnRoot | MainFeats],
    segment_words(Rest, RestSeg).

% FAZ 5b: zarf-fiil - hem MANNER (-erek/-arak, "came running") hem
% TEMPORAL (-ince ailesi, "upon coming") - AdvType degiskeni ile
% tr_clause:strip_adverbial_nd/4 ikisini de nondeterministik uretir,
% burada hangisi eslesirse o kullanilir. adverbial_type: anahtari
% que_translator.pl'e HANGI kalibin ("-ing" mi "upon -ing" mi)
% uretilecegini bildirir.
segment_words([AdvWord, MainWord | Rest], [resolved(Analysis) | RestSeg]) :-
    tr_clause:strip_adverbial_nd(AdvWord, AdvRoot, AdvType, AdvStep),
    kb_dynamic:verb_root(AdvRoot, AdvEnRoot, _),
    tr_analysis:best_reading(tr_verbs:analyze_verb_nd(MainWord), an(verb,_,MainFeats,Score,MainSteps)),
    !,
    Analysis = [cat:verb, score:Score, steps:[AdvStep|MainSteps],
                adverbial:AdvEnRoot, adverbial_type:AdvType | MainFeats],
    segment_words(Rest, RestSeg).

% FAZ 5c: sifat-fiil ("gelen adam" -> "the coming man" / "the man who
% came"). Mevcut sifat-tamlamasi kalibiyla AYNI cikti seklini (cat:noun +
% birlesik eng:) uretir - partition_roles/noun_phrase hicbir DEGISIKLIK
% GEREKTIRMEDEN bunu normal bir isim öbeği gibi isler.
segment_words([PartWord, Noun | Rest], [resolved(Analysis) | RestSeg]) :-
    tr_clause:strip_participle_nd(PartWord, PartRoot, PartStep),
    kb_dynamic:verb_root(PartRoot, PartEnRoot, _),
    tr_analysis:best_reading(tr_nouns:analyze_noun_nd(Noun), an(noun,_,NounFeats,Score,NounSteps)),
    !,
    member(eng:NounEng, NounFeats),
    en_rules:get_present_participle(PartEnRoot, PartGerund),
    format(atom(NewEng), "~w ~w", [PartGerund, NounEng]),
    select(eng:_, NounFeats, Temp),
    Analysis = [cat:noun, score:Score, steps:[PartStep|NounSteps], eng:NewEng | Temp],
    segment_words(Rest, RestSeg).

% FAZ 5d: isim-fiil - GÖMÜLÜ NESNE CÜMLESİ ("geldiğini gördüm" -> "I saw
% that he/she came"). KAPSAM: sadece 3.tekil+belirtme hali (bkz.
% tr_clause.pl basindaki NOT). object_clause: anahtari ana fiile
% eklenir; que_translator.pl bunu normal Object slotu olarak kullanir.
segment_words([NomWord, MainWord | Rest], [resolved(Analysis) | RestSeg]) :-
    tr_clause:strip_nominalized_nd(NomWord, NomRoot, NomPerson, accusative, NomStep),
    kb_dynamic:verb_root(NomRoot, NomEnRoot, _),
    tr_analysis:best_reading(tr_verbs:analyze_verb_nd(MainWord), an(verb,_,MainFeats,Score,MainSteps)),
    !,
    en_rules:subject_pronoun(NomPerson, singular, NomSubj),
    en_rules:get_past_simple(NomEnRoot, NomPerson, NomPast),
    format(atom(ObjClause), "that ~w ~w", [NomSubj, NomPast]),
    Analysis = [cat:verb, score:Score, steps:[NomStep|MainSteps], object_clause:ObjClause | MainFeats],
    segment_words(Rest, RestSeg).

segment_words([Word|Rest], [raw(Word) | RestSeg]) :-
    segment_words(Rest, RestSeg).

% predicate_candidate/3: "değil"den once gelen ciplak isim/sifat govdesi.
predicate_candidate(Word, [root:Root, eng:Eng, predtype:noun], Score) :-
    tr_analysis:best_reading(tr_nouns:analyze_noun_nd(Word), an(noun,_,Feats0,Score,_)),
    member(root:Root, Feats0), member(eng:Eng, Feats0), !.
predicate_candidate(Word, [root:Word, eng:Eng, predtype:adj], Score) :-
    kb_dynamic:meaning_fact(Word, Eng, adj, Freq, _),
    Score is min(100, 60 + Freq).

% =============================================================================
% ADAY ÜRETİMİ (segment basina TOP-K, kategori-ARASI havuzda)
% =============================================================================
segment_candidates(resolved(Analysis), [Analysis]) :- !.
segment_candidates(raw(Word), Candidates) :-
    findall(Score-Feats, raw_candidate(Word, Feats, Score), Pairs0),
    ( Pairs0 == []
    -> Candidates = [[cat:unknown, surface:Word, score:0, steps:[step(lexicon, unresolved, Word, 0)]]]
    ;  sort(1, @>=, Pairs0, Sorted),
       length(Sorted, L), K is min(L, 5),
       length(TopKPairs, K), append(TopKPairs, _, Sorted),
       findall(F, member(_-F, TopKPairs), Candidates)
    ).

% NOT: skor 130 (diger kaynaklardan kasitli olarak yuksek) - zamirler
% KAPALI bir sinif (sonlu, DB-disi, elle tanimli tablo); acik-sinif bir
% kok (ör. noun_root) ile TESADUFEN cakismasi (ör. "ben" ayni zamanda
% "dogum lekesi" anlaminda bir isim kokü) neredeyse HER ZAMAN yanlis
% okumadir - zamir okumasi baski kazanmali. Bu cakisma gercek veriyle
% dogrulandi ("ben öğrenciyim" -> önceden "am a student" oluyordu, "I"
% ozne noun-okumasi kazandigi icin kayboluyordu).
raw_candidate(Word, Feats, 130) :-
    pronoun_fact(Word, Feats0),
    Feats = [cat:pronoun, score:130, steps:[step(lexicon, pronoun_fact, Word, 0)] | Feats0].
raw_candidate(Word, Feats, Score) :-
    tr_verbs:analyze_verb_nd(Word, an(verb,_,Feats0,Score,Steps)),
    Feats = [cat:verb, score:Score, steps:Steps | Feats0].
raw_candidate(Word, Feats, Score) :-
    tr_nouns:analyze_noun_nd(Word, an(noun,_,Feats0,Score,Steps)),
    Feats = [cat:noun, score:Score, steps:Steps | Feats0].
% FAZ 4: kopula (ek-fiil ile bitisik yuklem, ör. "öğrenciyim") ve sifat
% (ör. "güzel" tek basina, kopula EKSIZ - Turkce'de 3.tekil kopula sik sik
% dusurulur) aday kaynaklari. Bagimsiz kaynaklar - tr_nouns'un olasi
% (basarisiz kalan) iyelik-okuma girisimiyle CAKISMAZ, bkz. tr_copula.pl.
raw_candidate(Word, Feats, Score) :-
    tr_copula:analyze_copula_nd(Word, an(copula,_,Feats0,Score,Steps)),
    Feats = [cat:copula, score:Score, steps:Steps | Feats0].
raw_candidate(Word, Feats, Score) :-
    kb_dynamic:meaning_fact(Word, Eng, adj, Freq, _Sem),
    Score is min(100, 60 + Freq),
    Feats = [cat:adj, score:Score, steps:[step(lexicon, adjective, Word, 0)], root:Word, eng:Eng].

% =============================================================================
% VITERBI / BEAM ARAMA
% =============================================================================
% best_analysis_seq(+Words, -BestSeq, -TotalScore)
best_analysis_seq([], [], 0) :- !.
best_analysis_seq(Words, BestSeq, TotalScore) :-
    segment_words(Words, Segments),
    maplist(segment_candidates, Segments, CandidateLists),
    viterbi(CandidateLists, BestSeq, TotalScore).

viterbi([FirstCands|RestCands], BestPath, BestScore) :-
    maplist(init_path, FirstCands, Beam0),
    foldl(viterbi_step, RestCands, Beam0, FinalBeam),
    beam_topk_paths(FinalBeam, 1, [BestScore-RevPath|_]),
    reverse(RevPath, BestPath).

init_path(Feats, Score-[Feats]) :- analysis_score_of(Feats, Score).

viterbi_step(Cands, BeamIn, BeamOut) :-
    findall(NewScore-[Cand|Path],
        ( member(PrevScore-Path, BeamIn),
          Path = [PrevFeats|_],
          member(Cand, Cands),
          analysis_score_of(Cand, CandScore),
          scoring:transition_score(PrevFeats, Cand, TDelta),
          NewScore is PrevScore + CandScore + TDelta
        ),
        AllExtensions),
    beam_topk_paths(AllExtensions, 5, BeamOut).

analysis_score_of(Feats, Score) :- ( member(score:S, Feats) -> Score = S ; Score = 100 ).

% beam_topk_paths(+Paths, +K, -TopK): Score-Path ciftlerini skora gore
% AZALAN, KARARLI (sort/4 @>=) sirala - bkz. tr_analysis:beam/3 ile ayni
% ilke (esit skorlu yollar SILINMEZ, uretim/aday sirasi korunur).
beam_topk_paths(Paths, K, TopK) :-
    sort(1, @>=, Paths, Sorted),
    length(Sorted, L), Kc is min(L, K),
    length(TopK, Kc), append(TopK, _, Sorted).

% =================================================================
% TÜRKÇE KİŞİ ZAMİRLERİ
% =================================================================
% nominative (özne)
pronoun_fact(ben,   [type:pronoun, eng:'I',       person:1, plurality:singular, case:nominative]).
pronoun_fact(sen,   [type:pronoun, eng:you,        person:2, plurality:singular, case:nominative]).
pronoun_fact(o,     [type:pronoun, eng:'he/she',   person:3, plurality:singular, case:nominative]).
pronoun_fact(biz,   [type:pronoun, eng:we,         person:1, plurality:plural,   case:nominative]).
pronoun_fact(siz,   [type:pronoun, eng:you,        person:2, plurality:plural,   case:nominative]).
pronoun_fact(onlar, [type:pronoun, eng:they,       person:3, plurality:plural,   case:nominative]).

% dative (yönelme hali: -e/-a)
pronoun_fact(bana,  [type:pronoun, eng:me,         person:1, plurality:singular, case:dative]).
pronoun_fact(sana,  [type:pronoun, eng:you,        person:2, plurality:singular, case:dative]).
pronoun_fact(ona,   [type:pronoun, eng:'him/her',  person:3, plurality:singular, case:dative]).
pronoun_fact(bize,  [type:pronoun, eng:us,         person:1, plurality:plural,   case:dative]).
pronoun_fact(size,  [type:pronoun, eng:you,        person:2, plurality:plural,   case:dative]).
pronoun_fact(onlara,[type:pronoun, eng:them,       person:3, plurality:plural,   case:dative]).

% accusative (belirtme hali: -i/-ı/-u/-ü)
pronoun_fact(beni,  [type:pronoun, eng:me,         person:1, plurality:singular, case:accusative]).
pronoun_fact(seni,  [type:pronoun, eng:you,        person:2, plurality:singular, case:accusative]).
pronoun_fact(onu,   [type:pronoun, eng:'him/her',  person:3, plurality:singular, case:accusative]).
pronoun_fact(bizi,  [type:pronoun, eng:us,         person:1, plurality:plural,   case:accusative]).
pronoun_fact(sizi,  [type:pronoun, eng:you,        person:2, plurality:plural,   case:accusative]).
pronoun_fact(onları,[type:pronoun, eng:them,       person:3, plurality:plural,   case:accusative]).

% ablative (ayrılma hali: -den/-dan)
pronoun_fact(benden,[type:pronoun, eng:'from me',  person:1, plurality:singular, case:ablative]).
pronoun_fact(senden,[type:pronoun, eng:'from you', person:2, plurality:singular, case:ablative]).
pronoun_fact(ondan, [type:pronoun, eng:'from him/her', person:3, plurality:singular, case:ablative]).
pronoun_fact(bizden,[type:pronoun, eng:'from us',  person:1, plurality:plural,   case:ablative]).
pronoun_fact(sizden,[type:pronoun, eng:'from you', person:2, plurality:plural,   case:ablative]).
pronoun_fact(onlardan,[type:pronoun, eng:'from them', person:3, plurality:plural, case:ablative]).

is_question_particle(P) :- kb_dynamic:question_particle(P).
is_adjective(Word, Eng) :- kb_dynamic:meaning_fact(Word, Eng, adj, _, _).
