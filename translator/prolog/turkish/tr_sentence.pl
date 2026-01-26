:- encoding(utf8).
:- module(tr_sentence, [analyze_sentence/2]).

:- use_module('./tr_verbs.pl').
:- use_module('./tr_nouns.pl').
:- use_module('../kb/kb_dynamic.pl').

analyze_sentence([], []).

% --- SORU TESPİTİ ---
analyze_sentence([Word, Particle | Rest], [Analysis | RestAnalysis]) :-
    is_question_particle(Particle),
    tr_verbs:analyze_turkish(Word, VerbAnalysis),
    select(question:_, VerbAnalysis, Temp),
    Analysis = [question:true | Temp],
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

% DÜZELTME BURADA: Bilinmeyen kelime için 'unknown' döndürme, direkt FAIL ver.
analyze_word_wrapper(Word, Result) :-
    ( tr_verbs:analyze_turkish(Word, Res)
    -> Result = Res
    ;  tr_nouns:analyze_noun(Word, Res2)
    -> Result = Res2
    ;  fail  % <--- KRİTİK HAMLE: Tanımıyorsan başarısız ol!
    ).

is_question_particle(P) :- kb_dynamic:question_particle(P).
is_adjective(Word, Eng) :- kb_dynamic:meaning_fact(Word, Eng, adj, _, _).