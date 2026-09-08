:- encoding(utf8).
:- module(tr_nouns, [
    analyze_noun/2,
    find_noun_root/6,
    analyze_noun_nd/2
]).

:- use_module('../kb/kb_dynamic').
:- use_module(tr_analysis).

/* =============================================================================
   FAZ 1 NOTU: bkz. tr_verbs.pl basindaki aciklama - ayni desen (nondeterministik
   cekirdek + eski-isimli shim) burada da uygulaniyor. Eslestirme MANTIGI
   degismedi, sadece cut'lar kaldirildi ve adim/skor ciktisi eklendi.

   BILINEN ONCEDEN VAR OLAN SIRA SORUNU (bu turda DUZELTILMEDI - kapsam disi):
   check_case -> check_plural -> check_possessive sirasi, Turkce'nin gercek
   ek sirasina (kok+cogul+iyelik+hal, ör. "ev-ler-im-de") gore SOYULMASI
   gereken sirayla (hal->iyelik->cogul) ORTUSMUYOR - kodun sirasi hal->cogul->
   iyelik. "evlerimde" gibi UC ekin BIRDEN bulundugu kelimelerde yanlis kok
   uretebilir. Davranis-koruma (regresyon) hedefi geregi bu sira BURADA
   DEGISTIRILMEDI; ayrica incelenecek.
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
analyze_noun_nd(Word, an(noun, w(Word), Feats, Score, Steps)) :-
    safe_atom_string(Word, WordStr),
    string_lower(WordStr, LowerStr),
    safe_string_atom(LowerStr, LowerWord),

    % 0) CASE AYIKLA (Sıra önemli: Dıştan içe - bkz. yukaridaki NOT)
    check_case_nd(LowerWord, Stem0, Case, CaseStep),

    % 1) Çoğul
    check_plural_nd(Stem0, Stem1, PluralSuffix, PluralStep),

    % 2) İyelik
    check_possessive_nd(Stem1, Stem2, PossessiveSuffix, PossStep),

    % 3) Kök bul
    find_noun_root_nd(Stem2, Root, EnSing, EnPlural, Type, Sem, RootStep),

    ( PluralSuffix \= "yok" -> FinalEng = EnPlural ; FinalEng = EnSing ),

    Feats = [root:Root, eng:FinalEng, type:Type, case:Case, plural:PluralSuffix, possessive:PossessiveSuffix, sem:Sem],
    Steps = [CaseStep, PluralStep, PossStep, RootStep],
    tr_analysis:steps_score(Steps, Score).

% =============================================================================
% ESKI ISIMLI SHIM (geriye uyumluluk)
% =============================================================================
analyze_noun(Word, Analysis) :-
    tr_analysis:best_reading(analyze_noun_nd(Word), an(noun,_,Analysis,_,_)).

% --- CASE (DB'den, nondeterministik cekirdek) ---
% DUZELTME (Faz 1): cut kaldirildi - birden fazla case_suffix ayni kelimeye
% uyabilir (ozellikle kisa eklerde). Delta: gercek eslesme +10, "case yok"
% (nominatif/cıplak - en yaygin durum) NOTR (0), ceza degil.
check_case_nd(Word, Stem, Case, step(case, matched, Case, 10)) :-
    safe_atom_string(Word, WStr),
    kb_dynamic:case_suffix(Case, SuffixAtom, _Prep, _Rule),
    safe_atom_string(SuffixAtom, SufStr),
    string_concat(StemStr, SufStr, WStr),
    StemStr \= "",
    safe_string_atom(StemStr, Stem).

check_case_nd(Word, Word, none, step(case, no_case, none, 0)).

check_case(Word, Stem, Case) :-
    once(check_case_nd(Word, Stem, Case, _)).

% --- EKLER (MANUEL KONTROLLER, nondeterministik cekirdek) ---

% ÇOĞUL
check_plural_nd(Word, Stem, "lar/ler", step(plural, matched, Stem, 5)) :-
    safe_atom_string(Word, Str),
    ( string_concat(StemStr, "lar", Str) ; string_concat(StemStr, "ler", Str) ),
    nonvar(StemStr),
    StemStr \= "",
    safe_string_atom(StemStr, Stem).
check_plural_nd(Word, Word, "yok", step(plural, no_plural, none, 0)).

check_plural(Word, Stem, Suf) :-
    once(check_plural_nd(Word, Stem, Suf, _)).

% İYELİK (1. Tekil - Benim)
check_possessive_nd(Word, Stem, "1s", step(possessive, matched_1s, Stem, 5)) :-
    safe_atom_string(Word, Str),
    ( string_concat(StemStr, "im", Str)
    ; string_concat(StemStr, "ım", Str)
    ; string_concat(StemStr, "um", Str)
    ; string_concat(StemStr, "üm", Str)
    ),
    nonvar(StemStr),
    StemStr \= "",
    safe_string_atom(StemStr, Stem).

% İYELİK (2. Tekil - Senin)
check_possessive_nd(Word, Stem, "2s", step(possessive, matched_2s, Stem, 5)) :-
    safe_atom_string(Word, Str),
    ( string_concat(StemStr, "in", Str)
    ; string_concat(StemStr, "ın", Str)
    ; string_concat(StemStr, "un", Str)
    ; string_concat(StemStr, "ün", Str)
    ),
    nonvar(StemStr),
    StemStr \= "",
    safe_string_atom(StemStr, Stem).

check_possessive_nd(Word, Word, "yok", step(possessive, no_possessive, none, 0)).

check_possessive(Word, Stem, Suf) :-
    once(check_possessive_nd(Word, Stem, Suf, _)).

% --- KÖK BULMA (nondeterministik cekirdek) ---
% DUZELTME (Faz 1): cut kaldirildi. Her iki kloz da DB'de dogrulanmis bir kok
% gerektirdigi icin fallback/cezali bir "hicbir sey bulunamazsa" klozu YOK -
% orijinalde de yoktu (bulunamazsa find_noun_root_nd bastan fail eder,
% analyze_noun_nd de fail eder - unknown/kismi analiz Faz 2'nin isi).
find_noun_root_nd(WordAtom, Root, EnSing, EnPlural, Type, Sem, step(root, direct_match, Root, 10)) :-
    kb_dynamic:noun_root(WordAtom, EnSing, EnPlural, Type, Sem),
    Root = WordAtom.

% Yumuşama tersi (kitab -> kitap)
find_noun_root_nd(WordAtom, Root, EnSing, EnPlural, Type, Sem, step(root, softening_reversal, Root, 5)) :-
    atom_chars(WordAtom, Chars),
    append(Body, [LastChar], Chars),
    yumusama_tersi(LastChar, OrgChar),
    append(Body, [OrgChar], NewChars),
    atom_chars(Candidate, NewChars),
    kb_dynamic:noun_root(Candidate, EnSing, EnPlural, Type, Sem),
    Root = Candidate.

find_noun_root(WordAtom, Root, EnSing, EnPlural, Type, Sem) :-
    once(find_noun_root_nd(WordAtom, Root, EnSing, EnPlural, Type, Sem, _)).

yumusama_tersi('b', 'p').
yumusama_tersi('c', 'ç').
yumusama_tersi('d', 't').
yumusama_tersi('ğ', 'k').
