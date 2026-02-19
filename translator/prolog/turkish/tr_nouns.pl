:- encoding(utf8).
:- module(tr_nouns, [
    analyze_noun/2,
    find_noun_root/6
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

    % 0) CASE AYIKLA (Sıra önemli: Dıştan içe)
    check_case(LowerWord, Stem0, Case),

    % 1) Çoğul
    check_plural(Stem0, Stem1, PluralSuffix),

    % 2) İyelik
    check_possessive(Stem1, Stem2, PossessiveSuffix),

    % 3) Kök bul
    find_noun_root(Stem2, Root, EnSing, EnPlural, Type, Sem),

    % İngilizce Çıktıyı Belirle (Çoğulsa plural halini al)
    ( PluralSuffix \= "yok" -> FinalEng = EnPlural ; FinalEng = EnSing ),

    Analysis = [root:Root, eng:FinalEng, type:Type, case:Case, plural:PluralSuffix, possessive:PossessiveSuffix, sem:Sem].

% --- CASE (DB'den) ---
check_case(Word, Stem, Case) :-
    safe_atom_string(Word, WStr),
    kb_dynamic:case_suffix(Case, SuffixAtom, _Prep, _Rule),
    safe_atom_string(SuffixAtom, SufStr),
    string_concat(StemStr, SufStr, WStr),
    StemStr \= "",
    safe_string_atom(StemStr, Stem), 
    !. % Eşleşme varsa kes, başka case arama

check_case(Word, Word, none). % Eşleşme yoksa none

% --- EKLER (MANUEL KONTROLLER) ---

% ÇOĞUL
check_plural(Word, Stem, "lar/ler") :-
    safe_atom_string(Word, Str),
    ( string_concat(StemStr, "lar", Str) ; string_concat(StemStr, "ler", Str) ),
    nonvar(StemStr),
    StemStr \= "",
    safe_string_atom(StemStr, Stem),
    !.
check_plural(Word, Word, "yok").

% İYELİK (1. Tekil - Benim)
check_possessive(Word, Stem, "1s") :-
    safe_atom_string(Word, Str),
    ( string_concat(StemStr, "im", Str)
    ; string_concat(StemStr, "ım", Str)
    ; string_concat(StemStr, "um", Str)
    ; string_concat(StemStr, "üm", Str)
    ),
    nonvar(StemStr),
    StemStr \= "",
    safe_string_atom(StemStr, Stem),
    !. 

% İYELİK (2. Tekil - Senin) - Ekleyelim, eksikti
check_possessive(Word, Stem, "2s") :-
    safe_atom_string(Word, Str),
    ( string_concat(StemStr, "in", Str)
    ; string_concat(StemStr, "ın", Str)
    ; string_concat(StemStr, "un", Str)
    ; string_concat(StemStr, "ün", Str)
    ),
    nonvar(StemStr),
    StemStr \= "",
    safe_string_atom(StemStr, Stem),
    !.

check_possessive(Word, Word, "yok").

% --- KÖK BULMA ---
find_noun_root(WordAtom, Root, EnSing, EnPlural, Type, Sem) :-
    kb_dynamic:noun_root(WordAtom, EnSing, EnPlural, Type, Sem),
    Root = WordAtom, !.

% Yumuşama tersi (kitab -> kitap)
find_noun_root(WordAtom, Root, EnSing, EnPlural, Type, Sem) :-
    atom_chars(WordAtom, Chars),
    append(Body, [LastChar], Chars),
    yumusama_tersi(LastChar, OrgChar),
    append(Body, [OrgChar], NewChars),
    atom_chars(Candidate, NewChars),
    kb_dynamic:noun_root(Candidate, EnSing, EnPlural, Type, Sem),
    Root = Candidate, !.

yumusama_tersi('b', 'p').
yumusama_tersi('c', 'ç').
yumusama_tersi('d', 't').
yumusama_tersi('ğ', 'k').