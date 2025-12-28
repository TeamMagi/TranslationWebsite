:- encoding(utf8).

:- module(kb_dynamic, [
    clear_kb/0,

    % =========================
    % Lexical / Stats (facts)
    % =========================
    meaning_fact/5,
    verb_root/3,
    noun_root/5,
    collocation_fact/3,
    ngram_fact/2,
    word_freq_fact/2,

    % =========================
    % Turkish morphology tables (facts)
    % =========================
    tense_suffix/3,
    person_suffix/4,
    turkish_irregular_root/2,

    % opsiyonel (DB’de var, loader basarsa hazır olsun)
    negation_suffix/2,
    copula_suffix/4,

    % =========================
    % English grammar tables (facts)
    % =========================
    auxiliary_verb/5,
    irregular_verb/4,

    % =========================
    % Syntax / case (facts)
    % =========================
    case_suffix/4,
    question_particle/1,

    % =========================
    % Backward compatibility (wrappers)
    % =========================
    tense_suffix/2,
    person_suffix/3,
    auxiliary_verb/4,
    irregular_verb/3,
    case_suffix/3
]).

% ------------------------------------------------------------
% DYNAMIC FACT DECLARATIONS
% ------------------------------------------------------------
:- dynamic meaning_fact/5.
:- dynamic verb_root/3.
:- dynamic noun_root/5.
:- dynamic collocation_fact/3.
:- dynamic ngram_fact/2.
:- dynamic word_freq_fact/2.

:- dynamic tense_suffix/3.
:- dynamic person_suffix/4.
:- dynamic turkish_irregular_root/2.

:- dynamic negation_suffix/2.
:- dynamic copula_suffix/4.

:- dynamic auxiliary_verb/5.
:- dynamic irregular_verb/4.

:- dynamic case_suffix/4.
:- dynamic question_particle/1.

% ------------------------------------------------------------
% CLEAR KB
% ------------------------------------------------------------
clear_kb :-
    retractall(meaning_fact(_,_,_,_,_)),
    retractall(verb_root(_,_,_)),
    retractall(noun_root(_,_,_,_,_)),
    retractall(collocation_fact(_,_,_)),
    retractall(ngram_fact(_,_)),
    retractall(word_freq_fact(_,_)),

    retractall(tense_suffix(_,_,_)),
    retractall(person_suffix(_,_,_,_)),
    retractall(turkish_irregular_root(_,_)),

    retractall(negation_suffix(_,_)),
    retractall(copula_suffix(_,_,_,_)),

    retractall(auxiliary_verb(_,_,_,_,_)),
    retractall(irregular_verb(_,_,_,_)),

    retractall(case_suffix(_,_,_,_)),
    retractall(question_particle(_)).

% ============================================================
% BACKWARD COMPATIBILITY WRAPPERS
% ============================================================

% tense_suffix/2: en yüksek priority’yi seç
tense_suffix(Suffix, Tense) :-
    findall(P-T,
        tense_suffix(Suffix, T, P),
        L),
    L \= [],
    sort(L, Sorted),
    reverse(Sorted, [_BestP-Tense | _]),
    !.
tense_suffix(Suffix, Tense) :-
    tense_suffix(Suffix, Tense, _),
    !.

% person_suffix/3: tense’i ignore eden wrapper
person_suffix(Suffix, Person, Plurality) :-
    person_suffix(Suffix, Person, Plurality, _),
    !.

% auxiliary_verb/4: Negation=false yoksa true dene
auxiliary_verb(Tense, Person, Plurality, Aux) :-
    auxiliary_verb(Tense, Person, Plurality, false, Aux),
    !.
auxiliary_verb(Tense, Person, Plurality, Aux) :-
    auxiliary_verb(Tense, Person, Plurality, true, Aux),
    !.

% irregular_verb/3: ING’i ignore eden wrapper
irregular_verb(Base, Past, PastParticiple) :-
    irregular_verb(Base, Past, PastParticiple, _),
    !.

% case_suffix/3: Harmony ignore eden wrapper
case_suffix(Case, Suffix, Prep) :-
    case_suffix(Case, Suffix, Prep, _),
    !.
