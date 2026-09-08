:- encoding(utf8).
:- module(tr_sentence, [analyze_sentence/2]).

:- use_module('./tr_verbs.pl').
:- use_module('./tr_nouns.pl').
:- use_module('../kb/kb_dynamic.pl').

analyze_sentence([], []).

% --- SORU TESPİTİ ---
% DÜZELTME: analyze_turkish/2 hiçbir zaman question: anahtarı üretmiyor,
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

% Önce zamir mi? → pronoun_fact ile yakala
analyze_word_wrapper(Word, Result) :-
    pronoun_fact(Word, Result), !.

% Fiil analizi
analyze_word_wrapper(Word, Result) :-
    tr_verbs:analyze_turkish(Word, Res),
    !,
    Result = Res.

% İsim analizi
analyze_word_wrapper(Word, Result) :-
    tr_nouns:analyze_noun(Word, Res2),
    !,
    Result = Res2.

% Hiçbiri değilse → FAIL (cümle çevirisi AI'ya düşer)
analyze_word_wrapper(_, _) :- fail.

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