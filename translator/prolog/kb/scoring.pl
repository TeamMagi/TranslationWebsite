:- encoding(utf8).
:- module(scoring, [
    transition_score/3,
    ascii_fold/2
]).

:- use_module(mongo_con).
:- use_module(kb_dynamic).

/* =============================================================================
   FAZ 3 (Prolog Katmani Derinlestirme Plani): GEÇİŞ SKORU

   Iki komsu an/5-turevi analiz (Feats listesi) arasindaki BAGLAMSAL uyumu
   skorlar. mongo_con.pl'deki (Faz 0'dan beri MongoDB'den yuklenen ama hic
   bir kuralin dokunmadigi) collocation_fact/ngram_fact tablolarina baglanir
   - "olu veri" boylece ilk kez okunuyor.

   ONEMLI (gercek veri incelemesiyle dogrulandi): collocation_fact ASCII
   normalize edilmis anahtarlar kullaniyor (ör. "yüz" degil "yuz" - bkz.
   words koleksiyonundaki tr_ascii alani ile ayni konvansiyon). Lookup'tan
   once ascii_fold/2 ile normalize edilir, yoksa gercek veri hicbir zaman
   eslesmez.
============================================================================= */

% transition_score(+PrevFeats, +CurFeats, -Delta)
% Delta kucuk bir duzeltme terimidir (Faz 1/2'nin kendi-skoruna EK olarak
% viterbi/3'te toplanir) - asla fail ETMEZ (ikinci kloz notr 0 garantiler),
% cunku her komsu cift icin cagrilir; fail etmesi tum yolu elerdi.
transition_score(PrevFeats, CurFeats, Delta) :-
    an_key_word(PrevFeats, W1),
    an_key_word(CurFeats, W2),
    W1 \= '', W2 \= '',
    ascii_fold(W1, A1),
    ascii_fold(W2, A2),
    mongo_con:get_collocation_score(A1, A2, CollocRaw),
    mongo_con:get_ngram_score([W1, W2], NgramRaw),
    % collocation_fact strength'i 0..100 olcekli (prolog_data_loader.py'de
    % 0..1 -> 0..100 donusumu var, bkz. Faz 0) - kucuk bir bonus/ceza olarak
    % kullanmak icin 5'e bolunerek 0..20 araligina sikistirilir.
    CollocDelta is round(CollocRaw / 5),
    % ngram_fact frequency tasiyor (olcek genis - 45000 gibi), MUTLAK
    % degeri degil VARLIGINI kucuk bir sinyal olarak kullan.
    ( NgramRaw > 0 -> NgramDelta = 5 ; NgramDelta = 0 ),
    Delta is CollocDelta + NgramDelta,
    !.
transition_score(_, _, 0).

% Feats listesinden baglam-eslestirme icin "anahtar kelime" cikar: kok
% varsa kok (ör. verb/noun okumalari), yoksa yuzey formu (unknown/pronoun).
an_key_word(Feats, W) :-
    ( member(root:W, Feats) -> true
    ; member(surface:W, Feats) -> true
    ; member(eng:W, Feats) -> true
    ; W = ''
    ).

% --- ASCII FOLD ---
% Turkce diakritikleri (ı,ğ,ü,ş,ö,ç) sok - collocation_fact/words.tr_ascii
% alanlarinin kullandigi anahtar formatiyla eslesmek icin.
ascii_fold(In, Out) :-
    ( atom(In) -> atom_string(In, S)
    ; string(In) -> S = In
    ; atom_string(In, S0), S = S0
    ),
    string_lower(S, LowerS),
    string_chars(LowerS, Chars),
    maplist(fold_char, Chars, FoldedChars),
    string_chars(FoldedStr, FoldedChars),
    atom_string(Out, FoldedStr).

fold_char('ı', i) :- !.
fold_char('ğ', g) :- !.
fold_char('ü', u) :- !.
fold_char('ş', s) :- !.
fold_char('ö', o) :- !.
fold_char('ç', c) :- !.
fold_char(C, C).
