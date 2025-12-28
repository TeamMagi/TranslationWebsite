:- encoding(utf8).
:- module(tr_verbs, [
    analyze_turkish/2,
    find_tense_and_root/4,
    check_negation/3,
    find_person/4
]).

:- use_module('../kb/kb_dynamic').
:- use_module(tr_phonology).

% ========== GÜVENLİ ATOM/STRING DÖNÜŞÜMLERİ ==========
safe_atom_string(Input, Str) :-
    ( var(Input) -> Str = ""
    ; atom(Input) -> atom_string(Input, Str)
    ; string(Input) -> Str = Input
    ; Str = ""
    ).

safe_string_atom(Input, Atom) :-
    ( var(Input) -> Atom = ''
    ; string(Input) -> atom_string(Atom, Input)
    ; atom(Input) -> Atom = Input
    ; Atom = ''
    ).

analyze_turkish(Word, Analysis) :-
    nonvar(Word),
    safe_atom_string(Word, WordStr),
    string_lower(WordStr, LowerStr),
    safe_string_atom(LowerStr, LowerWord),

    check_negation(LowerWord, CleanWord, Negation),
    find_tense_and_root(CleanWord, Root, Tense, Remainder),
    find_person(Remainder, Tense, Person, Plurality),

    Analysis = [root:Root, tense:Tense, person:Person, plurality:Plurality, negation:Negation].

% --- OLUMSUZLUK ---
check_negation(Word, CleanWord, true) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, _, A, "miyor"); sub_string(WordStr, B, _, A, "muyor")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    string_concat(RootPart, "iyor", Temp), string_concat(Temp, PersonPart, New),
    safe_string_atom(New, CleanWord), !.

check_negation(Word, CleanWord, true) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, 4, A, "medi"); sub_string(WordStr, B, 4, A, "madı"); sub_string(WordStr, B, 4, A, "madi")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    string_concat(RootPart, "di", Temp), string_concat(Temp, PersonPart, New),
    safe_string_atom(New, CleanWord), !.

check_negation(Word, CleanWord, true) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, 7, A, "meyecek"); sub_string(WordStr, B, 7, A, "mayacak")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    ( sub_string(WordStr, _, _, _, "meyecek")
    -> string_concat(RootPart, "ecek", Temp)
    ;  string_concat(RootPart, "acak", Temp)
    ),
    string_concat(Temp, PersonPart, New), safe_string_atom(New, CleanWord), !.

check_negation(Word, CleanWord, true) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, 3, A, "mez"); sub_string(WordStr, B, 3, A, "maz")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    ( sub_string(WordStr, _, _, _, "mez")
    -> string_concat(RootPart, "er", Temp)
    ;  string_concat(RootPart, "ar", Temp)
    ),
    string_concat(Temp, PersonPart, New), safe_string_atom(New, CleanWord), !.

check_negation(Word, Word, false).

% --- ZAMAN VE KÖK BULMA ---

% 1. yor daralması (geliyorum -> gel + iyor + um)
find_tense_and_root(Word, Root, Tense, Remainder) :-
    safe_atom_string(Word, WordStr),
    sub_string(WordStr, Before, 3, After, "yor"), Before > 0,
    sub_string(WordStr, 0, Before, _, RootNarrowStr),
    string_length(RootNarrowStr, Len), Last is Len - 1,
    sub_string(RootNarrowStr, Last, 1, 0, LastChar),
    reverse_narrowing(LastChar, WideChar),
    sub_string(RootNarrowStr, 0, Last, 1, Base),
    nonvar(Base),
    string_concat(Base, WideChar, RealRootStr),
    nonvar(RealRootStr),
    safe_string_atom(RealRootStr, RealRootAtom),

    kb_dynamic:verb_root(RealRootAtom, _, _),

    Root = RealRootAtom, Tense = present_continuous,
    (   sub_string(WordStr, _, After, 0, RemStr),
        nonvar(RemStr)
    ->  safe_string_atom(RemStr, Remainder)
    ;   Remainder = ''
    ), !.

% 2. Genel zaman ekleri (geldim, geleceğim, geldi)
find_tense_and_root(Word, Root, Tense, Remainder) :-
    safe_atom_string(Word, WordStr),
    kb_dynamic:tense_suffix(Suffix, Tense),
    safe_atom_string(Suffix, SufStr),
    string_length(SufStr, L), L > 0,
    sub_string(WordStr, Before, L, After, SufStr), Before > 0,
    sub_string(WordStr, 0, Before, _, RootStr),
    nonvar(RootStr),
    (   sub_string(WordStr, _, After, 0, RemStr),
        nonvar(RemStr)
    ->  find_matching_root(RootStr, Root),
        safe_string_atom(RemStr, Remainder)
    ;   find_matching_root(RootStr, Root),
        Remainder = ''
    ), !.

% 3. Fallback "yor" varyantı
find_tense_and_root(Word, Root, present_continuous, Remainder) :-
    safe_atom_string(Word, WordStr),
    sub_string(WordStr, Before, 3, After, "yor"), Before > 0,
    sub_string(WordStr, 0, Before, _, RootWithVowel),
    sub_string(WordStr, _, After, 0, RemStr),
    string_length(RootWithVowel, RL), RL > 0, PL is RL - 1,
    sub_string(RootWithVowel, PL, 1, 0, LC),
    member(LC, ["i","u","ı","ü"]),
    sub_string(RootWithVowel, 0, PL, _, TrueRoot),
    nonvar(TrueRoot),
    find_matching_root(TrueRoot, Root),
    (   nonvar(RemStr)
    ->  safe_string_atom(RemStr, Remainder)
    ;   Remainder = ''
    ), !.

% 4. KRİTİK: Basit fiil kökü (gel, yap, al, koş)
find_tense_and_root(Word, Root, aorist, '') :-
    kb_dynamic:verb_root(Word, _, _),
    Root = Word, !.

% --- KÖK EŞLEŞTİRME ---
find_matching_root(Str, Root) :-
    nonvar(Str),
    kb_dynamic:turkish_irregular_root(Str, Root), !.
find_matching_root(Str, Root) :-
    nonvar(Str),
    safe_string_atom(Str, Root),
    kb_dynamic:verb_root(Root, _, _), !.
find_matching_root(Str, Root) :-
    nonvar(Str),
    safe_string_atom(Str, Root).

% --- ŞAHIS BULMA ---
find_person(Rem, Tense, Person, Plural) :-
    kb_dynamic:person_suffix(Suffix, Person, Plural, Tense),
    safe_atom_string(Suffix, S),
    (   nonvar(Rem)
    ->  safe_atom_string(Rem, R),
        (S="" -> R=""; sub_string(R, _, _, 0, S))
    ;   true
    ), !.
find_person(_, _, 3, singular).