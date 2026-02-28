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

% 1. Şimdiki zaman olumsuzluk: miyor, muyor, mıyor, müyor
check_negation(Word, CleanWord, true) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, _, A, "miyor");
     sub_string(WordStr, B, _, A, "muyor");
     sub_string(WordStr, B, _, A, "mıyor");
     sub_string(WordStr, B, _, A, "müyor")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    % Olumsuzluk eki kaldırıldıktan sonra doğru ünlüsel yor varyantını geri koy
    (sub_string(WordStr, _, _, _, "miyor") -> string_concat(RootPart, "iyor", Temp)
    ;sub_string(WordStr, _, _, _, "mıyor") -> string_concat(RootPart, "ıyor", Temp)
    ;sub_string(WordStr, _, _, _, "muyor") -> string_concat(RootPart, "uyor", Temp)
    ;string_concat(RootPart, "üyor", Temp)
    ),
    string_concat(Temp, PersonPart, New),
    safe_string_atom(New, CleanWord), !.

% 2. Geçmiş zaman olumsuzluk: medi, madı
check_negation(Word, CleanWord, true) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, 4, A, "medi"); sub_string(WordStr, B, 4, A, "madı"); sub_string(WordStr, B, 4, A, "madi")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    string_concat(RootPart, "di", Temp), string_concat(Temp, PersonPart, New),
    safe_string_atom(New, CleanWord), !.

% 3. Gelecek zaman olumsuzluk: meyecek, mayacak
check_negation(Word, CleanWord, true) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, 7, A, "meyecek"); sub_string(WordStr, B, 7, A, "mayacak")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    ( sub_string(WordStr, _, _, _, "meyecek")
    -> string_concat(RootPart, "ecek", Temp)
    ;  string_concat(RootPart, "acak", Temp)
    ),
    string_concat(Temp, PersonPart, New), safe_string_atom(New, CleanWord), !.

% 4. Geniş zaman olumsuzluk: mez, maz
check_negation(Word, CleanWord, true) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, 3, A, "mez"); sub_string(WordStr, B, 3, A, "maz")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    ( sub_string(WordStr, _, _, _, "mez")
    -> string_concat(RootPart, "er", Temp)
    ;  string_concat(RootPart, "ar", Temp)
    ),
    string_concat(Temp, PersonPart, New), safe_string_atom(New, CleanWord), !.

% 5. Emir kipi olumsuzluk: gitme, gelme (kök + me/ma)
check_negation(Word, CleanWord, true) :-
    safe_atom_string(Word, WordStr),
    string_length(WordStr, Len), Len > 2,
    (sub_string(WordStr, _, 2, 0, "me"); sub_string(WordStr, _, 2, 0, "ma")),
    sub_string(WordStr, 0, _, 2, RootPart),
    string_length(RootPart, RL), RL > 0,
    safe_string_atom(RootPart, RootAtom),
    kb_dynamic:verb_root(RootAtom, _, _),
    CleanWord = RootAtom, !.

% 6. Olumsuzluk yok
check_negation(Word, Word, false).

% --- ZAMAN VE KÖK BULMA ---

% 1. GEÇMİŞ ZAMAN ÖNCELİKLİ (gittim, geldim, yaptım gibi)
% Geçmiş zaman ekleri: di, dı, du, dü, ti, tı, tu,tü
find_tense_and_root(Word, Root, past_simple, Remainder) :-
    safe_atom_string(Word, WordStr),
    % Önce suffix'i bul
    kb_dynamic:tense_suffix(Suffix, past_simple, _Priority),
    safe_atom_string(Suffix, SufStr),
    string_length(SufStr, L), L > 0,
    sub_string(WordStr, Before, L, After, SufStr), Before > 0,
    sub_string(WordStr, 0, Before, _, RootStr),
    nonvar(RootStr),
    % Kökü eşleştir VE geçerli fiil kökü olduğunu doğrula
    find_matching_root(RootStr, Root),
    kb_dynamic:verb_root(Root, _, _),
    % Remainder'ı al
    (   sub_string(WordStr, _, After, 0, RemStr),
        nonvar(RemStr)
    ->  safe_string_atom(RemStr, Remainder)
    ;   Remainder = ''
    ).

% 2. yor daralması (geliyorum -> gel + iyor + um)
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
    % find_matching_root kullanarak düzensiz kök eşleştirmesi de yap
    find_matching_root(RealRootStr, RealRootAtom),
    kb_dynamic:verb_root(RealRootAtom, _, _),

    Root = RealRootAtom, Tense = present_continuous,
    (   sub_string(WordStr, _, After, 0, RemStr),
        nonvar(RemStr)
    ->  safe_string_atom(RemStr, Remainder)
    ;   Remainder = ''
    ), !.

% 3. Genel zaman ekleri (geleceğim, gelirim gibi)
find_tense_and_root(Word, Root, Tense, Remainder) :-
    safe_atom_string(Word, WordStr),
    % tense_suffix/3 kullanarak tüm suffix varyantlarını dene (backtracking ile)
    kb_dynamic:tense_suffix(Suffix, Tense, _Priority),
    Tense \= past_simple,  % Geçmiş zaman dışındakiler
    safe_atom_string(Suffix, SufStr),
    string_length(SufStr, L), L > 0,
    sub_string(WordStr, Before, L, After, SufStr), Before > 0,
    sub_string(WordStr, 0, Before, _, RootStr),
    nonvar(RootStr),
    find_matching_root(RootStr, Root),
    % Geçerli fiil kökü olduğunu doğrula
    kb_dynamic:verb_root(Root, _, _),
    (   sub_string(WordStr, _, After, 0, RemStr),
        nonvar(RemStr)
    ->  safe_string_atom(RemStr, Remainder)
    ;   Remainder = ''
    ), !.

% 4. Fallback "yor" varyantı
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

% 5. KRİTİK: Basit fiil kökü (gel, yap, al, koş)
find_tense_and_root(Word, Root, aorist, '') :-
    kb_dynamic:verb_root(Word, _, _),
    Root = Word, !.

% --- KÖK EŞLEŞTİRME ---
% Öncelik sırası:
% 1. Türkçe düzensiz kök değişimleri (örn: gid -> git)
% 2. Direkt kök eşleşmesi
% 3. Tekrarlı ünsüz kontrolü (gitt -> git)
% 4. Yumuşak ünsüz kontrolü (geld -> gel)
% 5. Sert ünsüz kontrolü (gitmiş için git)

% 1. Düzensiz kök değişimleri önce
find_matching_root(Str, Root) :-
    nonvar(Str),
    safe_string_atom(Str, StrAtom),
    kb_dynamic:turkish_irregular_root(StrAtom, Root), !.

% 2. Direkt eşleşme
find_matching_root(Str, Root) :-
    nonvar(Str),
    safe_string_atom(Str, Root),
    kb_dynamic:verb_root(Root, _, _), !.

% 3. Tekrarlı ünsüz kontrolü (gitt -> git, yapp -> yap)
% Geçmiş zaman için önemli: gittim -> gitt + i + m
find_matching_root(Str, Root) :-
    nonvar(Str),
    safe_atom_string(Str, StrS),
    string_length(StrS, Len),
    Len > 1,
    LastIdx is Len - 1,
    SecondLastIdx is Len - 2,
    sub_string(StrS, LastIdx, 1, 0, LastChar),
    sub_string(StrS, SecondLastIdx, 1, 1, SecondLastChar),
    % Son iki harf aynı mı? (tekrarlı ünsüz)
    LastChar = SecondLastChar,
    % Ünsüz mü kontrol et
    member(LastChar, ["t", "p", "k", "ç", "d", "b", "g", "c"]),
    % Bir tanesini kaldır
    sub_string(StrS, 0, LastIdx, 1, BaseStr),
    nonvar(BaseStr),
    safe_string_atom(BaseStr, BaseAtom),
    kb_dynamic:verb_root(BaseAtom, _, _),
    Root = BaseAtom, !.

% 4. Yumuşak ünsüz kontrolü (geld -> gel)
find_matching_root(Str, Root) :-
    nonvar(Str),
    safe_atom_string(Str, StrS),
    string_length(StrS, Len),
    Len > 1,
    LastIdx is Len - 1,
    sub_string(StrS, LastIdx, 1, 0, LastChar),
    member(LastChar, ["d", "b", "c", "ğ"]), % Yumuşak ünsüzler
    sub_string(StrS, 0, LastIdx, 1, BaseStr),
    nonvar(BaseStr),
    safe_string_atom(BaseStr, BaseAtom),
    kb_dynamic:verb_root(BaseAtom, _, _),
    Root = BaseAtom, !.

% 5. Sert ünsüz kontrolü (gitmiş için git)
find_matching_root(Str, Root) :-
    nonvar(Str),
    safe_atom_string(Str, StrS),
    string_length(StrS, Len),
    Len > 1,
    LastIdx is Len - 1,
    sub_string(StrS, LastIdx, 1, 0, LastChar),
    member(LastChar, ["t", "p", "ç", "k"]), % Sert ünsüzler
    sub_string(StrS, 0, LastIdx, 1, BaseStr),
    nonvar(BaseStr),
    safe_string_atom(BaseStr, BaseAtom),
    kb_dynamic:verb_root(BaseAtom, _, _),
    Root = BaseAtom, !.

% 6. Son harfi kaldırarak deneme (genel fallback)
find_matching_root(Str, Root) :-
    nonvar(Str),
    safe_atom_string(Str, StrS),
    string_length(StrS, Len),
    Len > 1,
    LastIdx is Len - 1,
    sub_string(StrS, 0, LastIdx, 1, BaseStr),
    nonvar(BaseStr),
    safe_string_atom(BaseStr, BaseAtom),
    kb_dynamic:verb_root(BaseAtom, _, _),
    Root = BaseAtom, !.

% 7. Hiçbir kural işe yaramazsa, string'i olduğu gibi döndür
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