:- encoding(utf8).
:- module(tr_sentence, [analyze_sentence/2]).

:- use_module(tr_verbs).
:- use_module(tr_nouns).

analyze_sentence([], []).
analyze_sentence([Word|Rest], [Analysis|RestAnalysis]) :-
    analyze_word_wrapper(Word, Analysis),
    analyze_sentence(Rest, RestAnalysis).

analyze_word_wrapper(Word, Result) :-
    ( tr_verbs:analyze_turkish(Word, Res)
    -> Result = Res
    ;  ( tr_nouns:analyze_noun(Word, Res2)
       -> Result = Res2
       ;  Result = unknown(Word)
       )
    ).
