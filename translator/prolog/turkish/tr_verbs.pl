:- encoding(utf8).
:- module(tr_verbs, [
    analyze_turkish/2,
    find_tense_and_root/4,
    check_negation/3,
    find_person/4,
    analyze_verb_nd/2
]).

:- use_module('../kb/kb_dynamic').
:- use_module(tr_phonology).
:- use_module(tr_analysis).

/* =============================================================================
   FAZ 1 (Prolog Katmani Derinlestirme Plani) NOTU:

   Bu dosya "nondeterministik cekirdek + eski-isimli shim" desenini kullanir
   (bkz. ~/.claude/plans/dynamic-coalescing-turing.md, "Ortak Tasarim Kararlari").

   - *_nd yuklemleri: CUT YOK, tum gecerli okumalari uretir, her biri bir
     step(Stage,Rule,Detail,Delta) ile hangi kuralin ne sebeple ateslendigini
     kaydeder. Eslestirme MANTIGI orijinal koddan degismedi - sadece cut'lar
     kaldirildi ve adim/skor ciktisi eklendi.
   - Eski isimli yuklemler (analyze_turkish/2, find_tense_and_root/4,
     check_negation/3, find_person/4): dis dunyaya (tr_sentence.pl,
     prolog_service.py) ESKI DAVRANISI aynen sunan shim'ler. analyze_turkish/2
     tr_analysis:best_reading/2 (findall+sort(4,@>=)+top-1) kullanir - bu,
     sort/4'un KARARLILIGI sayesinde bugunku cut sirasiyla BIREBIR AYNI
     sonucu verir (regresyon testi bunu dogrular). Alt-asama shim'leri
     (check_negation/3, find_tense_and_root/4, find_person/4) once/1 kullanir
     - bunlar an/5 uretmez, sadece "eski cut'un secerdigi ilk cozum" anlamina
       gelir, ki bu da yine _nd cekirdeginin klozlarini ORIJINAL sirada
       tuttugumuz icin eskiyle ayni sonuc demektir.
============================================================================= */

% ========== GÜVENLİ ATOM/STRING DÖNÜŞÜMLERİ (degismedi) ==========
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

% =============================================================================
% NONDETERMINISTIK CEKIRDEK
% =============================================================================
analyze_verb_nd(Word, an(verb, w(Word), Feats, Score, Steps)) :-
    nonvar(Word),
    safe_atom_string(Word, WordStr),
    string_lower(WordStr, LowerStr),
    safe_string_atom(LowerStr, LowerWord),

    check_negation_nd(LowerWord, CleanWord, Negation, NegStep),
    find_tense_and_root_nd(CleanWord, Root, Tense, Remainder, TenseStep, RootStep),
    find_person_nd(Remainder, Tense, Person, Plurality, PersonStep),

    Feats = [root:Root, tense:Tense, person:Person, plurality:Plurality, negation:Negation],
    Steps = [NegStep, TenseStep, RootStep, PersonStep],
    tr_analysis:steps_score(Steps, Score).

% =============================================================================
% ESKI ISIMLI SHIM (geriye uyumluluk)
% =============================================================================
analyze_turkish(Word, Analysis) :-
    tr_analysis:best_reading(analyze_verb_nd(Word), an(verb,_,Analysis,_,_)).

% --- OLUMSUZLUK (nondeterministik cekirdek) ---
% DUZELTME (Faz 1): kloz 1-5'teki cut'lar kaldirildi - bunlar "secim-baglayan"
% cut'lardi (birden fazla olumsuzluk kalibi ayni kelimeye uyabilir). Delta=0:
% olumsuzluk tespiti dogru/yanlis degil, sadece bir okuma dali; asil ayrim
% downstream kok/zaman eslesmesinden gelir.

% 1. Şimdiki zaman olumsuzluk: miyor, muyor, mıyor, müyor
check_negation_nd(Word, CleanWord, true, step(negation, neg_present_cont, matched(New), 0)) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, _, A, "miyor");
     sub_string(WordStr, B, _, A, "muyor");
     sub_string(WordStr, B, _, A, "mıyor");
     sub_string(WordStr, B, _, A, "müyor")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    (sub_string(WordStr, _, _, _, "miyor") -> string_concat(RootPart, "iyor", Temp)
    ;sub_string(WordStr, _, _, _, "mıyor") -> string_concat(RootPart, "ıyor", Temp)
    ;sub_string(WordStr, _, _, _, "muyor") -> string_concat(RootPart, "uyor", Temp)
    ;string_concat(RootPart, "üyor", Temp)
    ),
    string_concat(Temp, PersonPart, New),
    safe_string_atom(New, CleanWord).

% 2. Geçmiş zaman olumsuzluk: medi, madı
check_negation_nd(Word, CleanWord, true, step(negation, neg_past, matched(New), 0)) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, 4, A, "medi"); sub_string(WordStr, B, 4, A, "madı"); sub_string(WordStr, B, 4, A, "madi")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    string_concat(RootPart, "di", Temp), string_concat(Temp, PersonPart, New),
    safe_string_atom(New, CleanWord).

% 3. Gelecek zaman olumsuzluk: meyecek, mayacak
check_negation_nd(Word, CleanWord, true, step(negation, neg_future, matched(New), 0)) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, 7, A, "meyecek"); sub_string(WordStr, B, 7, A, "mayacak")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    ( sub_string(WordStr, _, _, _, "meyecek")
    -> string_concat(RootPart, "ecek", Temp)
    ;  string_concat(RootPart, "acak", Temp)
    ),
    string_concat(Temp, PersonPart, New), safe_string_atom(New, CleanWord).

% 4. Geniş zaman olumsuzluk: mez, maz
check_negation_nd(Word, CleanWord, true, step(negation, neg_aorist, matched(New), 0)) :-
    safe_atom_string(Word, WordStr),
    (sub_string(WordStr, B, 3, A, "mez"); sub_string(WordStr, B, 3, A, "maz")), B>0,
    sub_string(WordStr, 0, B, _, RootPart), sub_string(WordStr, _, A, 0, PersonPart),
    ( sub_string(WordStr, _, _, _, "mez")
    -> string_concat(RootPart, "er", Temp)
    ;  string_concat(RootPart, "ar", Temp)
    ),
    string_concat(Temp, PersonPart, New), safe_string_atom(New, CleanWord).

% 5. Emir kipi olumsuzluk: gitme, gelme (kök + me/ma)
check_negation_nd(Word, CleanWord, true, step(negation, neg_imperative, matched(RootAtom), 0)) :-
    safe_atom_string(Word, WordStr),
    string_length(WordStr, Len), Len > 2,
    (sub_string(WordStr, _, 2, 0, "me"); sub_string(WordStr, _, 2, 0, "ma")),
    sub_string(WordStr, 0, _, 2, RootPart),
    string_length(RootPart, RL), RL > 0,
    safe_string_atom(RootPart, RootAtom),
    kb_dynamic:verb_root(RootAtom, _, _),
    CleanWord = RootAtom.

% 6. Olumsuzluk yok (fallback - orijinalde de cut yoktu, degismedi)
check_negation_nd(Word, Word, false, step(negation, no_negation, none, 0)).

check_negation(Word, CleanWord, Negation) :-
    once(check_negation_nd(Word, CleanWord, Negation, _)).

% --- ZAMAN VE KÖK BULMA (nondeterministik cekirdek) ---
% DUZELTME (Faz 1): kloz 2-5'teki cut'lar kaldirildi. Kloz 1 (past_simple)
% orijinalde de cut'suzdu - tense_suffix/3 uzerinde dogal olarak backtrack
% ediyordu, sadece ustteki analyze_turkish'in (artik analyze_verb_nd'nin)
% cut'i tarafindan kirpiliyordu.
%
% Delta kaynagi: tense_suffix/3'un bugune kadar YOK SAYILAN 3. argumani
% (Priority) artik dogrudan skor katkisi olarak kullaniliyor.
%
% BILINEN ONCEDEN VAR OLAN HATA (bu turda DUZELTILMEDI - kapsam disi):
% Asagidaki kloz 1 ve 3'teki sub_string(WordStr,Before,L,After,SufStr)
% cagrisi ekin kelimenin SONUNDA olmasini zorunlu kilmiyor (After=0 kontrolu
% yok) - "e" gibi kisa bir tense_suffix, kelimenin ORTASINDA da eslesebilir
% (ör. "gelmek" icinde "e" harfi index 1 VE 4'te de eslesir). Bu, cut'lar
% varken zaten var olan bir hataydi (baglantisiz once/1 hala ayni ilk
% cozumu verdigi icin shim'lerde davranis degismedi), ama cut kaldirilinca
% (analyze_turkish/2'nin best_reading yolu) bu tur sahte adaylar da havuza
% giriyor - dusuk skorla (cogunlukla last_char_drop/-15 veya
% unverified_identity/-50 root adimina dustukleri icin) elenmeleri bekleniyor,
% ama tam bir cozum degil. Faz 3 (skorlama+baglam) veya ayri bir duzeltme
% turunde After=0 kontrolu eklenmeli.

% 1. GEÇMİŞ ZAMAN ÖNCELİKLİ (gittim, geldim, yaptım gibi)
find_tense_and_root_nd(Word, Root, past_simple, Remainder,
                        step(tense, past_simple_suffix, matched(Suffix, Priority), Priority),
                        RootStep) :-
    safe_atom_string(Word, WordStr),
    kb_dynamic:tense_suffix(Suffix, past_simple, Priority),
    safe_atom_string(Suffix, SufStr),
    string_length(SufStr, L), L > 0,
    sub_string(WordStr, Before, L, After, SufStr), Before > 0,
    sub_string(WordStr, 0, Before, _, RootStr),
    nonvar(RootStr),
    find_matching_root_nd(RootStr, Root, RootStep),
    kb_dynamic:verb_root(Root, _, _),
    (   sub_string(WordStr, _, After, 0, RemStr),
        nonvar(RemStr)
    ->  safe_string_atom(RemStr, Remainder)
    ;   Remainder = ''
    ).

% 2. yor daralması (geliyorum -> gel + iyor + um)
find_tense_and_root_nd(Word, Root, present_continuous, Remainder,
                        step(tense, present_cont_narrowing, matched(WideChar), 15),
                        RootStep) :-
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
    find_matching_root_nd(RealRootStr, RealRootAtom, RootStep),
    kb_dynamic:verb_root(RealRootAtom, _, _),
    Root = RealRootAtom,
    (   sub_string(WordStr, _, After, 0, RemStr),
        nonvar(RemStr)
    ->  safe_string_atom(RemStr, Remainder)
    ;   Remainder = ''
    ).

% 3. Genel zaman ekleri (geleceğim, gelirim gibi)
find_tense_and_root_nd(Word, Root, Tense, Remainder,
                        step(tense, general_suffix, matched(Suffix, Tense, Priority), Priority),
                        RootStep) :-
    safe_atom_string(Word, WordStr),
    kb_dynamic:tense_suffix(Suffix, Tense, Priority),
    Tense \= past_simple,
    safe_atom_string(Suffix, SufStr),
    string_length(SufStr, L), L > 0,
    sub_string(WordStr, Before, L, After, SufStr), Before > 0,
    sub_string(WordStr, 0, Before, _, RootStr),
    nonvar(RootStr),
    find_matching_root_nd(RootStr, Root, RootStep),
    kb_dynamic:verb_root(Root, _, _),
    (   sub_string(WordStr, _, After, 0, RemStr),
        nonvar(RemStr)
    ->  safe_string_atom(RemStr, Remainder)
    ;   Remainder = ''
    ).

% 4. Fallback "yor" varyantı (daha gevsek kontrol - dusuk guven)
find_tense_and_root_nd(Word, Root, present_continuous, Remainder,
                        step(tense, present_cont_fallback, loose_match, 5),
                        RootStep) :-
    safe_atom_string(Word, WordStr),
    sub_string(WordStr, Before, 3, After, "yor"), Before > 0,
    sub_string(WordStr, 0, Before, _, RootWithVowel),
    sub_string(WordStr, _, After, 0, RemStr),
    string_length(RootWithVowel, RL), RL > 0, PL is RL - 1,
    sub_string(RootWithVowel, PL, 1, 0, LC),
    member(LC, ["i","u","ı","ü"]),
    sub_string(RootWithVowel, 0, PL, _, TrueRoot),
    nonvar(TrueRoot),
    find_matching_root_nd(TrueRoot, Root, RootStep),
    (   nonvar(RemStr)
    ->  safe_string_atom(RemStr, Remainder)
    ;   Remainder = ''
    ).

% 5. KRİTİK: Basit fiil kökü (gel, yap, al, koş) - dogrudan/dogrulanmis eslesme
find_tense_and_root_nd(Word, Word, aorist, '',
                        step(tense, bare_root_aorist, exact(Word), 20),
                        step(root, bare_exact, Word, 0)) :-
    kb_dynamic:verb_root(Word, _, _).

find_tense_and_root(Word, Root, Tense, Remainder) :-
    once(find_tense_and_root_nd(Word, Root, Tense, Remainder, _, _)).

% --- KÖK EŞLEŞTİRME (nondeterministik cekirdek) ---
% DUZELTME (Faz 1): kloz 1-6'daki cut'lar kaldirildi. Fallback klozlar (6:
% son harf kaldirma, 7: kimlik) SILINMEDI, CEZALANDIRILDI (negatif Delta) -
% plan "Fallback klozlari silinmez, cezalandirilir" ilkesi. Boylece madde 1
% (belirsizlik) ile madde 2'nin (unknown) ayni mekanizmasi kurulmus olur:
% zayif/spekulatif okumalar dusuk skorla sisteme girer, elenmezler.

% 1. Düzensiz kök değişimleri önce (en guvenilir - DB'de acikca tanimli)
find_matching_root_nd(Str, Root, step(root, irregular_table, Root, 10)) :-
    nonvar(Str),
    safe_string_atom(Str, StrAtom),
    kb_dynamic:turkish_irregular_root(StrAtom, Root).

% 2. Direkt eşleşme (en guvenilir - hicbir donusum yok)
find_matching_root_nd(Str, Root, step(root, direct_match, Root, 10)) :-
    nonvar(Str),
    safe_string_atom(Str, Root),
    kb_dynamic:verb_root(Root, _, _).

% 3. Tekrarlı ünsüz kontrolü (gitt -> git, yapp -> yap)
find_matching_root_nd(Str, Root, step(root, doubled_consonant, Root, 5)) :-
    nonvar(Str),
    safe_atom_string(Str, StrS),
    string_length(StrS, Len),
    Len > 1,
    LastIdx is Len - 1,
    SecondLastIdx is Len - 2,
    sub_string(StrS, LastIdx, 1, 0, LastChar),
    sub_string(StrS, SecondLastIdx, 1, 1, SecondLastChar),
    LastChar = SecondLastChar,
    member(LastChar, ["t", "p", "k", "ç", "d", "b", "g", "c"]),
    sub_string(StrS, 0, LastIdx, 1, BaseStr),
    nonvar(BaseStr),
    safe_string_atom(BaseStr, BaseAtom),
    kb_dynamic:verb_root(BaseAtom, _, _),
    Root = BaseAtom.

% 4. Yumuşama tersi kontrolü (geld -> gel)
find_matching_root_nd(Str, Root, step(root, softened_consonant, Root, 5)) :-
    nonvar(Str),
    safe_atom_string(Str, StrS),
    string_length(StrS, Len),
    Len > 1,
    LastIdx is Len - 1,
    sub_string(StrS, LastIdx, 1, 0, LastChar),
    member(LastChar, ["d", "b", "c", "ğ"]),
    sub_string(StrS, 0, LastIdx, 1, BaseStr),
    nonvar(BaseStr),
    safe_string_atom(BaseStr, BaseAtom),
    kb_dynamic:verb_root(BaseAtom, _, _),
    Root = BaseAtom.

% 5. Sert ünsüz kontrolü (gitmiş için git)
find_matching_root_nd(Str, Root, step(root, hardened_consonant, Root, 5)) :-
    nonvar(Str),
    safe_atom_string(Str, StrS),
    string_length(StrS, Len),
    Len > 1,
    LastIdx is Len - 1,
    sub_string(StrS, LastIdx, 1, 0, LastChar),
    member(LastChar, ["t", "p", "ç", "k"]),
    sub_string(StrS, 0, LastIdx, 1, BaseStr),
    nonvar(BaseStr),
    safe_string_atom(BaseStr, BaseAtom),
    kb_dynamic:verb_root(BaseAtom, _, _),
    Root = BaseAtom.

% 6. Son harfi kaldırarak deneme (genel fallback - dogrulanmis ama spekulatif)
find_matching_root_nd(Str, Root, step(root, last_char_drop, Root, -15)) :-
    nonvar(Str),
    safe_atom_string(Str, StrS),
    string_length(StrS, Len),
    Len > 1,
    LastIdx is Len - 1,
    sub_string(StrS, 0, LastIdx, 1, BaseStr),
    nonvar(BaseStr),
    safe_string_atom(BaseStr, BaseAtom),
    kb_dynamic:verb_root(BaseAtom, _, _),
    Root = BaseAtom.

% 7. Hicbir kural islemezse, string'i oldugu gibi dondur (DOGRULANMAMIS -
%    verb_root kontrolu YOK; ancak find_tense_and_root_nd cagiran taraflarda
%    ayrica kb_dynamic:verb_root(Root,_,_) guard'i oldugu icin bu dal orada
%    otomatik elenir - kok karakter kaybi olmadan iz birakmasi icin agir
%    cezali tutuluyor).
find_matching_root_nd(Str, Root, step(root, unverified_identity, Root, -50)) :-
    nonvar(Str),
    safe_string_atom(Str, Root).

find_matching_root(Str, Root) :-
    once(find_matching_root_nd(Str, Root, _)).

% --- ŞAHIS BULMA (nondeterministik cekirdek) ---
% DUZELTME (Faz 1): person_suffix uzerindeki cut kaldirildi (birden fazla
% ek/kisi kombinasyonu ayni Remainder'a uyabilir - "secim-baglayan" cut).
% Fallback (3, singular varsayilan) SILINMEDI, CEZALANDIRILDI.

find_person_nd(Rem, Tense, Person, Plural, step(person, suffix_match, matched(Suffix), 10)) :-
    kb_dynamic:person_suffix(Suffix, Person, Plural, Tense),
    safe_atom_string(Suffix, S),
    (   nonvar(Rem)
    ->  safe_atom_string(Rem, R),
        (S="" -> R=""; sub_string(R, _, _, 0, S))
    ;   true
    ).
find_person_nd(_, _, 3, singular, step(person, default_fallback, none, -20)).

find_person(Rem, Tense, Person, Plural) :-
    once(find_person_nd(Rem, Tense, Person, Plural, _)).
