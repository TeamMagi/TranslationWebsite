:- encoding(utf8).
:- module(tr_nouns, [
    analyze_noun/2,
    find_noun_root/5
]).

:- use_module('../kb/kb_dynamic').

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

analyze_noun(Word, Analysis) :-
    safe_atom_string(Word, WordStr),
    string_lower(WordStr, LowerStr),
    safe_string_atom(LowerStr, LowerWord),

    % 0) CASE AYIKLA (eve -> ev + dative)
    check_case(LowerWord, Stem0, Case),

    % 1) Çoğul
    check_plural(Stem0, Stem1, PluralSuffix),

    % 2) İyelik
    check_possessive(Stem1, Stem2, PossessiveSuffix),

    % 3) Kök bul
    find_noun_root(Stem2, Root, Eng, Type, Sem),

    Analysis = [root:Root, eng:Eng, type:Type, case:Case, plural:PluralSuffix, possessive:PossessiveSuffix, sem:Sem].

% --- CASE (DB'den) ---
check_case(Word, Stem, Case) :-
    safe_atom_string(Word, WStr),
    kb_dynamic:case_suffix(SuffixAtom, Case, _Rule),
    safe_atom_string(SuffixAtom, SufStr),
    string_concat(StemStr, SufStr, WStr),
    StemStr \= "",
    (   nonvar(StemStr)
    ->  safe_string_atom(StemStr, Stem)
    ;   Stem = Word
    ), !.
check_case(Word, Word, none).

% --- KÖK BULMA ---
find_noun_root(WordAtom, Root, Eng, Type, Sem) :-
    kb_dynamic:noun_root(WordAtom, Eng, _EnPlural, Type, Sem),
    Root = WordAtom, !.

% Yumuşama ters düzeltme (kitab -> kitap)
find_noun_root(WordAtom, Root, Eng, Type, Sem) :-
    atom_chars(WordAtom, Chars),
    append(Body, [LastChar], Chars),
    yumusama_tersi(LastChar, OrgChar),
    append(Body, [OrgChar], NewChars),
    atom_chars(Candidate, NewChars),
    kb_dynamic:noun_root(Candidate, Eng, _EnPlural, Type, Sem),
    Root = Candidate, !.

yumusama_tersi('b', 'p').
yumusama_tersi('c', 'ç').
yumusama_tersi('d', 't').
yumusama_tersi('ğ', 'k').

% --- EKLER ---
check_plural(Word, Stem, "lar/ler") :-
    safe_atom_string(Word, Str),
    (   (string_concat(StemStr, "lar", Str); string_concat(StemStr, "ler", Str)),
        nonvar(StemStr)
    ->  safe_string_atom(StemStr, Stem)
    ;   Stem = Word
    ), !.
check_plural(Word, Word, "yok").

check_possessive(Word, Stem, "1s") :-
    safe_atom_string(Word, Str),
    (   ( string_concat(StemStr, "im", Str)
        ; string_concat(StemStr, "ım", Str)
        ; string_concat(StemStr, "um", Str)
        ; string_concat(StemStr, "üm", Str)
        ),
        nonvar(StemStr)
    ->  safe_string_atom(StemStr, Stem)
    ;   Stem = Word
    ), !.
check_possessive(Word, Word, "yok").