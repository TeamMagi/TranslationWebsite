:- encoding(utf8).
:- module(tr_sentence, [analyze_sentence/2]).

:- use_module('./tr_verbs.pl').
:- use_module('./tr_nouns.pl').
:- use_module('../kb/kb_dynamic.pl').
:- use_module(tr_analysis).

analyze_sentence([], []).

% --- SORU TESPİTİ ---
% DUZELTME (Faz 0): analyze_turkish/2 hiçbir zaman question: anahtarı üretmiyor,
% bu yüzden select/3 her zaman fail edip bu klozu düşürüyordu (soru tespiti
% hiç çalışmıyordu). question:true doğrudan eklenir, select/3 gerekmez.
analyze_sentence([Word, Particle | Rest], [Analysis | RestAnalysis]) :-
    is_question_particle(Particle),
    tr_verbs:analyze_turkish(Word, VerbAnalysis),
    Analysis = [question:true | VerbAnalysis],
    analyze_sentence(Rest, RestAnalysis), !.

% --- SIFAT TAMLAMASI ---
analyze_sentence([Adj, Noun | Rest], [CombinedAnalysis | RestAnalysis]) :-
    is_adjective(Adj, AdjEng),
    tr_nouns:analyze_noun(Noun, NounAnalysis),
    member(eng:NounEng, NounAnalysis),
    format(atom(NewEng), "~w ~w", [AdjEng, NounEng]),
    select(eng:_, NounAnalysis, Temp),
    CombinedAnalysis = [eng:NewEng | Temp],
    analyze_sentence(Rest, RestAnalysis), !.

% --- NORMAL ANALİZ ---
analyze_sentence([Word|Rest], [Analysis|RestAnalysis]) :-
    analyze_word_wrapper(Word, Analysis),
    analyze_sentence(Rest, RestAnalysis).

/* =============================================================================
   FAZ 2 NOTU (Prolog Katmani Derinlestirme Plani):

   analyze_word_wrapper/2 artik dogrudan tr_verbs/tr_nouns'un _nd
   cekirdeklerini tr_analysis:best_reading/2 uzerinden cagiriyor - bu,
   Faz 1'deki analyze_turkish/2 / analyze_noun/2 shim'lerinin ICINDE zaten
   yaptigi AYNI cagri (davranis/secim degismedi), sadece Score+Steps'i de
   yakalayip Feats listesine EK anahtar olarak (score:, steps:, cat:) ekliyor.
   Bu, mevcut hicbir tuketiciyi (extract_verb, partition_roles, noun_phrase -
   hepsi member(key:Val,A) ile calisiyor) BOZMAZ (Desen B - "Feats acik
   liste, genisleme bedava").

   Son kloz artik fail ETMIYOR: kelime hicbir sekilde cozulemezse
   cat:unknown + surface: ile YUZEY FORMU KORUNARAK devam ediliyor
   (score:0 - en dusuk guven). Bu, "ya hep ya hic" mimarisinin (bir kelime
   cozulemezse TUM cumle cokuyordu) kirildigi nokta.
============================================================================= */

% Önce zamir mi? → pronoun_fact ile yakala
analyze_word_wrapper(Word, Result) :-
    pronoun_fact(Word, Result0), !,
    Result = [cat:pronoun, score:100, steps:[step(lexicon, pronoun_fact, Word, 0)] | Result0].

% Fiil analizi (Faz 1 cekirdegi dogrudan - skor/adim yakalanir)
analyze_word_wrapper(Word, Result) :-
    tr_analysis:best_reading(tr_verbs:analyze_verb_nd(Word), an(verb,_,Feats,Score,Steps)), !,
    Result = [cat:verb, score:Score, steps:Steps | Feats].

% İsim analizi (Faz 1 cekirdegi dogrudan - skor/adim yakalanir)
analyze_word_wrapper(Word, Result) :-
    tr_analysis:best_reading(tr_nouns:analyze_noun_nd(Word), an(noun,_,Feats,Score,Steps)), !,
    Result = [cat:noun, score:Score, steps:Steps | Feats].

% Hiçbiri değilse → artik FAIL ETMEZ (Faz 2): yuzey formu korunarak dusuk
% guvenle devam edilir. Cumlenin tamami AI'ya dusmez sadece bu kelime
% yuzunden; cevir/4'un guven skoru bunu yansitir.
analyze_word_wrapper(Word, [cat:unknown, surface:Word, score:0, steps:[step(lexicon, unresolved, Word, 0)]]).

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
