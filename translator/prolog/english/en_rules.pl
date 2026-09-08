:- encoding(utf8).

:- module(en_rules, [
    conjugate_english/6,
    conjugate_verb_only/6,
    build_question/5,
    get_present_participle/2,
    get_past_simple/3,
    get_past_participle/2,
    subject_pronoun/3,
    conjugate_copula/4,
    add_article/2
]).

% DÜZELTME: [] listesini kaldırdık, her şeyi import etsin.
:- use_module('../kb/kb_dynamic').

% =============================================================================
% MAIN
% =============================================================================
conjugate_english(Verb, Tense, Person, Plurality, Negation, Result) :-
    get_verb_form(Verb, Tense, Person, Plurality, Negation, VerbForm),
    subject_pronoun(Person, Plurality, Subject),
    build_sentence(Subject, Tense, Person, Plurality, Negation, VerbForm, Result).

build_sentence(Subject, Tense, Person, Plurality, Negation, VerbForm, Result) :-
    (   kb_dynamic:auxiliary_verb(Tense, Person, Plurality, Negation, Aux),
        Aux \= ''
    ->  format(atom(Result), "~w ~w ~w", [Subject, Aux, VerbForm])
    ;   format(atom(Result), "~w ~w", [Subject, VerbForm])
    ).

% =============================================================================
% SADECE FİİL ÇEKİMİ (Explicit özne cümlede zaten var — subject eklenmez)
% =============================================================================
conjugate_verb_only(Verb, Tense, Person, Plurality, Negation, Result) :-
    get_verb_form(Verb, Tense, Person, Plurality, Negation, VerbForm),
    (   kb_dynamic:auxiliary_verb(Tense, Person, Plurality, Negation, Aux),
        Aux \= ''
    ->  format(atom(Result), "~w ~w", [Aux, VerbForm])
    ;   Result = VerbForm
    ).

% =============================================================================
% VERB FORMS
% =============================================================================
% DUZELTME (Faz 2 - Prolog Katmani Derinlestirme Plani):
% Asagidaki tanimli-tense klozlarinin HICBIRINDE cut yoktu ve son klozdaki
% catch-all (`get_verb_form(Verb,_,_,_,_,Verb):-true.`) 2-6. argumanlari hic
% kisitlamadigi icin HER tense icin AYRICA eslesip Verb'i (cip cekim
% yapilmamis hali) ikinci bir cozum olarak uretiyordu. Bugune kadar bu,
% cevir/2'nin tek-cozumlu (`!` ile kapanan) yapisi tarafindan gizleniyordu.
% Faz 3'un cumle-seviyesi aramasi (findall/beam) bu gizli nondeterminizmi
% acigi cikarip cekimsiz-fiil formlari uretebilirdi - bu yuzden burada
% ERKEN ve dogrudan cozuluyor: her TANIMLI tense klozuna cut eklendi, SADECE
% en sondaki gercekten genel fallback (optative gibi hic ele alinmayan
% zamanlar icin) cut'suz/genel kaliyor.
get_verb_form(Verb, present_continuous, _, _, _, VerbForm) :-
    get_present_participle(Verb, VerbForm), !.

get_verb_form(Verb, past_simple, Person, _, false, VerbForm) :-
    get_past_simple(Verb, Person, VerbForm), !.
get_verb_form(Verb, past_simple, _, _, true, Verb) :- !.

get_verb_form(Verb, future, _, _, _, Verb) :- !.

get_verb_form(Verb, aorist, Person, Plurality, false, VerbForm) :-
    get_present_simple(Verb, Person, Plurality, VerbForm), !.
get_verb_form(Verb, aorist, _, _, true, Verb) :- !.

get_verb_form(Verb, past_reported, _, _, _, VerbForm) :-
    get_past_participle(Verb, VerbForm), !.

get_verb_form(Verb, necessity, _, _, _, Verb) :- !.
get_verb_form(Verb, ability, _, _, _, Verb) :- !.
% Genel fallback: yukarida ELE ALINMAYAN herhangi bir tense (ör. optative) -
% kasitli olarak cut'suz degil, tek klozda oldugu icin zaten deterministik.
get_verb_form(Verb, _, _, _, _, Verb).

% --- Present Participle (V-ing) ---
get_present_participle(Verb, Participle) :-
    kb_dynamic:irregular_verb(Verb, _, _, Participle),
    Participle \= '',
    !.
get_present_participle(Verb, Participle) :-
    atom_string(Verb, VerbStr),
    (   string_concat(Base, "e", VerbStr),
        \+ string_concat(_, "ee", VerbStr),
        string_concat(Base, "ing", PartStr)
    ->  true
    ;   string_concat(Base, "ie", VerbStr),
        string_concat(Base, "ying", PartStr)
    ->  true
    ;   is_cvc_pattern(Verb),
        string_length(VerbStr, Len),
        LastIdx is Len - 1,
        sub_string(VerbStr, LastIdx, 1, 0, LastChar),
        string_concat(VerbStr, LastChar, Doubled),
        string_concat(Doubled, "ing", PartStr)
    ->  true
    ;   string_concat(VerbStr, "ing", PartStr)
    ),
    (   nonvar(PartStr)
    ->  atom_string(Participle, PartStr)
    ;   atom_string(Verb, DefaultStr),
        string_concat(DefaultStr, "ing", PartStr),
        atom_string(Participle, PartStr)
    ).

is_cvc_pattern(Word) :-
    atom_string(Word, WordStr),
    string_length(WordStr, Len),
    Len >= 3,
    Idx1 is Len - 3,
    Idx2 is Len - 2,
    Idx3 is Len - 1,
    sub_string(WordStr, Idx1, 1, _, C1),
    sub_string(WordStr, Idx2, 1, _, V),
    sub_string(WordStr, Idx3, 1, _, C2),
    is_consonant(C1),
    is_vowel(V),
    is_consonant(C2),
    \+ member(C2, ["w","x","y"]).

is_vowel("a"). is_vowel("e"). is_vowel("i"). is_vowel("o"). is_vowel("u").
is_consonant(C) :- \+ is_vowel(C).

% --- Past Simple (V2) ---
get_past_simple(Verb, _, Past) :-
    kb_dynamic:irregular_verb(Verb, Past, _, _),
    Past \= '',
    !.
get_past_simple(Verb, _, Past) :-
    atom_string(Verb, VerbStr),
    (   string_concat(_, "e", VerbStr),
        string_concat(VerbStr, "d", PastStr)
    ->  true
    ;   string_concat(Base, "y", VerbStr),
        string_length(Base, BL), BL > 0,
        sub_string(Base, _, 1, 0, LastOfBase),
        \+ is_vowel(LastOfBase),
        string_concat(Base, "ied", PastStr)
    ->  true
    ;   string_concat(VerbStr, "ed", PastStr)
    ),
    (   nonvar(PastStr)
    ->  atom_string(Past, PastStr)
    ;   atom_string(Verb, DefaultStr),
        string_concat(DefaultStr, "ed", PastStr),
        atom_string(Past, PastStr)
    ).

% --- Past Participle (V3) ---
get_past_participle(Verb, Participle) :-
    kb_dynamic:irregular_verb(Verb, _, Participle, _),
    Participle \= '',
    !.
get_past_participle(Verb, Participle) :-
    get_past_simple(Verb, 3, Participle).

% --- Present Simple 3rd person ---
get_present_simple(Verb, 3, singular, Conjugated) :- !,
    (   Verb = have -> Conjugated = has, !
    ;   Verb = be   -> Conjugated = is, !
    ;   Verb = do   -> Conjugated = does, !
    ;   atom_string(Verb, VerbStr),
        (   (string_concat(_, "s", VerbStr); string_concat(_, "sh", VerbStr);
             string_concat(_, "ch", VerbStr); string_concat(_, "x", VerbStr);
             string_concat(_, "o", VerbStr)),
            string_concat(VerbStr, "es", ConjStr)
        ->  true
        ;   string_concat(Base, "y", VerbStr),
            string_length(Base, BL), BL > 0,
            sub_string(Base, _, 1, 0, LastOfBase),
            \+ is_vowel(LastOfBase),
            string_concat(Base, "ies", ConjStr)
        ->  true
        ;   string_concat(VerbStr, "s", ConjStr)
        ),
        (   nonvar(ConjStr)
        ->  atom_string(Conjugated, ConjStr)
        ;   atom_string(Verb, DefaultStr),
            string_concat(DefaultStr, "s", ConjStr),
            atom_string(Conjugated, ConjStr)
        )
    ).
get_present_simple(Verb, _, _, Verb).

% =============================================================================
% QUESTIONS
% =============================================================================
build_question(Verb, past_simple, Person, Plurality, Question) :-
    subject_pronoun(Person, Plurality, Subject),
    format(atom(Question), "Did ~w ~w?", [Subject, Verb]).

build_question(Verb, present_continuous, Person, Plurality, Question) :-
    subject_pronoun(Person, Plurality, Subject),
    kb_dynamic:auxiliary_verb(present_continuous, Person, Plurality, false, Aux),
    get_present_participle(Verb, VerbForm),
    format(atom(Question), "~w ~w ~w?", [Aux, Subject, VerbForm]).

build_question(Verb, future, Person, Plurality, Question) :-
    subject_pronoun(Person, Plurality, Subject),
    format(atom(Question), "Will ~w ~w?", [Subject, Verb]).

build_question(Verb, aorist, Person, Plurality, Question) :-
    subject_pronoun(Person, Plurality, Subject),
    (Person = 3, Plurality = singular -> Aux = 'Does' ; Aux = 'Do'),
    format(atom(Question), "~w ~w ~w?", [Aux, Subject, Verb]), !.

build_question(Verb, unknown, Person, Plurality, Question) :-
    build_question(Verb, aorist, Person, Plurality, Question).

% =============================================================================
% SUBJECT PRONOUNS
% =============================================================================
subject_pronoun(1, singular, 'I').
subject_pronoun(2, singular, you).
subject_pronoun(3, singular, 'he/she').
subject_pronoun(1, plural, we).
subject_pronoun(2, plural, you).
subject_pronoun(3, plural, they).

% =============================================================================
% KOPULA (EK-FİİL) ÇEKİMİ - FAZ 4
% =============================================================================
% conjugate_copula(+Person, +Plurality, +Negation, -Aux)
% "to be" ("am/is/are") - kaynak DB'den DEGIL, sabit bir tablodan (İngilizce
% "to be" cekimleri kapali/sonlu bir kume, kisi+cogulluktan turetilebilir -
% copula_suffix tablosundaki "english" alanina ihtiyac yok).
%
% ONEMLI KAPSAM: DB'deki copula_suffix kayitlarinin hepsi tense=present
% (bkz. gercek veri incelemesi) - bu yuzden Faz 4 SADECE simdiki zaman
% kopula uretiyor (was/were - gecmis zaman kopula - kapsam disi).
conjugate_copula(Person, Plurality, Negation, Aux) :-
    be_form(Person, Plurality, BaseForm),
    ( Negation == true
    -> format(atom(Aux), "~w not", [BaseForm])
    ;  Aux = BaseForm
    ).

be_form(1, singular, am) :- !.
be_form(3, singular, is) :- !.
be_form(_, _, are).

% add_article(+EnRoot, -NP)
% Basit a/an kurali - Turkce'de artikel sistemi yok, İngilizce'de isim
% yuklemleri icin ZORUNLU. Tam dogruluk hedeflenmiyor (bkz. plan Faz 4
% notu) - "the" ile "a/an" arasindaki ayrim (belirlilik) bu kapsamda YOK,
% her zaman belgisiz artikel (a/an) kullanilir.
add_article(EnRoot, NP) :-
    atom_string(EnRoot, S),
    string_chars(S, [First|_]),
    downcase_atom(First, FirstLower),
    ( member(FirstLower, [a,e,i,o,u]) -> Art = an ; Art = a ),
    format(atom(NP), "~w ~w", [Art, EnRoot]).