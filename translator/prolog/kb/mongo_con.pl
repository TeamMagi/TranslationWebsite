:- encoding(utf8).
:- module(mongo_con, [
    get_meaning_with_details/6,
    get_collocation_score/3,
    get_semantic_compatibility/3,
    get_ngram_score/2,
    get_word_semantic_class/3,
    get_word_frequency/2
]).

% DÜZELTME 1: Dosya yolu ../kb/kb_dynamic olmalı
:- use_module('../kb/kb_dynamic').

/* =============================================================================
   VERİ ERİŞİM PREDICATE'LERİ
   ============================================================================= */

get_meaning_with_details(Tr, En, Type, Frequency, SemanticClass, Details) :-
    % DÜZELTME 2: kb_dynamic: öneki eklendi
    kb_dynamic:meaning_fact(Tr, En, Type, Frequency, SemanticClass),
    Details = _{tr: Tr, en: En, pos: Type, freq: Frequency, sem_class: SemanticClass}.

get_word_frequency(Word, Freq) :-
    ( kb_dynamic:word_freq_fact(Word, F) -> Freq = F 
    ; kb_dynamic:meaning_fact(Word, _, _, F, _) -> Freq = F
    ; Freq = 10 
    ).

get_collocation_score(Word1, Word2, Strength) :-
    ( kb_dynamic:collocation_fact(Word1, Word2, S) -> Strength = S
    ; kb_dynamic:collocation_fact(Word2, Word1, S) -> Strength = S
    ; Strength = 0 
    ).

get_semantic_compatibility(SubjectClass, VerbClass, Score) :-
    ( SubjectClass == animate, member(VerbClass, [emotion, motion, consumption, cognitive, action]) -> Score = 90
    ; SubjectClass == inanimate, member(VerbClass, [emotion, motion, consumption]) -> Score = 20
    ; SubjectClass == food, VerbClass == consumption -> Score = 98
    ; Score = 50
    ).

get_ngram_score(WordList, Score) :-
    ( kb_dynamic:ngram_fact(WordList, F) -> Score = F ; Score = 0 ).

get_word_semantic_class(Word, _Meaning, SemanticClass) :-
    kb_dynamic:meaning_fact(Word, _, _, _, SemanticClass), !.
get_word_semantic_class(_, _, unknown).