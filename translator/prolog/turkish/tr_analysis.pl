:- encoding(utf8).
:- module(tr_analysis, [
    an_cat/2,
    an_span/2,
    an_feats/2,
    an_score/2,
    an_steps/2,
    steps_score/2,
    best_reading/2,
    ranked/3,
    beam/3
]).

/* =============================================================================
   ORTAK KAYIT TIPI: an(Cat, Span, Feats, Score, Steps)
   =============================================================================
   Faz 1 (Prolog Katmani Derinlestirme Plani) - bkz. ~/.claude/plans/dynamic-coalescing-turing.md

   - Cat    : verb | noun | pronoun | adj | copula | clause | unknown
   - Span   : w(Token) tek kelimelik birim icin (cok-kelimelik span'ler Faz 3/5'te)
   - Feats  : mevcut [root:R, tense:T, ...] anahtar-deger listesi - AYNEN korunur
              (geriye uyumluluk + genisleme bedava, bkz. plan "Merkezi Tasarim")
   - Score  : 0..100 tamsayi, sort/4 icin siralama anahtari
   - Steps  : step(Stage, Rule, Detail, Delta) listesi - turetme agaci + skor kaynagi

   Bu dosya, uretici (_nd) yuklemlerinin urettigi an/5 adaylarini SIRALAMAK ve
   EN IYISINI SECMEK icin kullanilan tek, paylasilan mekanizmayi tasir. Boylece
   "ilk eslesmede cut" yerine "hepsini uret, skorla, en iyisini/topK'sini al"
   deseni her cagiran icin ayni sekilde calisir.
============================================================================= */

an_cat(an(Cat,_,_,_,_), Cat).
an_span(an(_,Span,_,_,_), Span).
an_feats(an(_,_,Feats,_,_), Feats).
an_score(an(_,_,_,Score,_), Score).
an_steps(an(_,_,_,_,Steps), Steps).

% steps_score(+Steps, -Score)
% Taban 100'den baslar, her step(_,_,_,Delta) Delta'sini toplar, 0'in altina
% dusmez (negatif skorlarin siralamada anlami yok, sadece "cok zayif" demek).
steps_score(Steps, Score) :-
    steps_score_(Steps, 100, Raw),
    Score is max(0, Raw).

steps_score_([], Acc, Acc).
steps_score_([step(_,_,_,Delta)|T], Acc0, Score) :-
    Acc1 is Acc0 + Delta,
    steps_score_(T, Acc1, Score).

% beam(+Candidates, +K, -TopK)
% Skora gore AZALAN, KARARLI sekilde sirala (sort/4, @>=) ve en iyi K'sini al.
% @>= (@> DEGIL) kullanilir: esit skorlu adaylar SILINMEZ, uretim sirasi
% (yani bugunku cut sirasi) korunur - bu, Faz 0 taban cizgisiyle bire bir
% ayni ciktiyi garanti eden mekanizmadir (regresyon guvenligi).
beam(Candidates, K, TopK) :-
    sort(4, @>=, Candidates, Sorted),
    length(Sorted, N),
    ( N =< K
    -> TopK = Sorted
    ;  length(TopK, K), append(TopK, _, Sorted)
    ).

% ranked(:Pred, +K, -TopK)
% Pred(A) seklinde cagrilabilen bir uretec yuklemin TUM cozumlerini toplar,
% skorlar, en iyi K'sini dondurur. K=1 -> tek en iyi okuma.
:- meta_predicate ranked(1, +, -).
ranked(Pred, K, TopK) :-
    findall(A, call(Pred, A), All),
    beam(All, K, TopK).

% best_reading(:Pred, -Best)
% Sarmalayici deseni: once/1 DEGIL - findall+sort(4,@>=)+top-1.
% Hicbir aday uretilmezse (findall bos) fail eder - eski cut'lu davranisla
% (eslesme yoksa predicate fail) birebir ayni disaridan gorunen semantik.
:- meta_predicate best_reading(1, -).
best_reading(Pred, Best) :-
    ranked(Pred, 1, [Best|_]).
