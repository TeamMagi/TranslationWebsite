:- encoding(utf8).

:- module(morphology, [
    translate_word/2,     % <-- GERİ UYUMLULUK (çok kritik)
    translate_word/3,
    translate_verb/3,
    translate_noun/3
]).

% kb_dynamic modül ismiyle yüklüyse bu yeterli.
% Dosya yolu sorun çıkartıyorsa bunu ./kb_dynamic yapacağız (aşağıda açıklıyorum).
:- use_module('../kb/kb_dynamic').

/* =============================================================================
   NORMALIZATION (string/atom + lowercase)
============================================================================= */
normalize_token(In, OutAtomLower) :-
    (   string(In)
    ->  atom_string(A0, In)
    ;   A0 = In
    ),
    downcase_atom(A0, OutAtomLower).

/* =============================================================================
   GENEL ÇEVİRİ
============================================================================= */
% Eski kodların büyük ihtimalle çağırdığı arity:
translate_word(Word, Translation) :-
    translate_word(Word, Translation, _).

% Yeni arity:
translate_word(Word, Translation, Root) :-
    normalize_token(Word, W),
    ( translate_verb(W, Translation, Details) ->
        member(root:Root, Details)
    ; translate_noun(W, Translation, Details) ->
        member(root:Root, Details)
    ;
        Translation = W, Root = W
    ).

/* =============================================================================
   DETAYLI FİİL ANALİZİ
============================================================================= */
translate_verb(SurfaceIn, English, Details) :-
    normalize_token(SurfaceIn, Surface),

    % NOT: Bu "prefix match" mantığı şimdilik. Sonraki adımda en uzun kökü seçtireceğiz.
    verb_root(Root, EnRoot, _),
    atom_concat(Root, Suffixes, Surface),

    analyze_complex_tense(Suffixes, TenseInfo),
    TenseInfo = tense(TenseName, Aux, VSuffix, PersonID),

    get_pronoun(PersonID, Subject),
    apply_english_morphology(EnRoot, VSuffix, FinalVerb),

    ( Aux == '' ->
        atomic_list_concat([Subject, FinalVerb], ' ', English)
    ;
        atomic_list_concat([Subject, Aux, FinalVerb], ' ', English)
    ),
    Details = [root:Root, tense:TenseName, person:PersonID].

/* --- Zaman Analiz Kuralları (Şimdilik hardcoded; sonra DB’den çekeceğiz) --- */

analyze_complex_tense(S, tense(present_cont, 'am', 'ing', 1)) :- sub_atom(S, _, _, _, 'iyorum'), !.
analyze_complex_tense(S, tense(present_cont, 'are', 'ing', 2)) :- sub_atom(S, _, _, _, 'iyorsun'), !.
analyze_complex_tense(S, tense(present_cont, 'is', 'ing', 3)) :- sub_atom(S, _, _, _, 'iyor'), !.

analyze_complex_tense(S, tense(past_simple, '', 'ed', 1)) :- sub_atom(S, _, _, _, 'dim'), !.
analyze_complex_tense(S, tense(past_simple, '', 'ed', 2)) :- sub_atom(S, _, _, _, 'din'), !.
analyze_complex_tense(S, tense(past_simple, '', 'ed', 3)) :- sub_atom(S, _, _, _, 'di'), !.

analyze_complex_tense(S, tense(future, 'will', 'base', 1)) :-
    (sub_atom(S, _, _, _, 'eceğim'); sub_atom(S, _, _, _, 'acağım')), !.
analyze_complex_tense(S, tense(future, 'will', 'base', 3)) :-
    (sub_atom(S, _, _, _, 'ecek'); sub_atom(S, _, _, _, 'acak')), !.

analyze_complex_tense(S, tense(present_simple, '', 'base', 1)) :-
    (sub_atom(S, _, _, _, 'irim'); sub_atom(S, _, _, _, 'arim')), !.
analyze_complex_tense(S, tense(present_simple, '', 's', 3)) :-
    (sub_atom(S, _, _, _, 'ir'); sub_atom(S, _, _, _, 'ar')), !.

analyze_complex_tense(_, tense(unknown, '', 'base', 1)).

get_pronoun(1, 'I').
get_pronoun(2, 'you').
get_pronoun(3, 'he/she').

apply_english_morphology(Root, 'base', Root).
apply_english_morphology(Root, 'ing', Res) :- atom_concat(Root, 'ing', Res).
apply_english_morphology(Root, 's',   Res) :- atom_concat(Root, 's',   Res).
apply_english_morphology(Root, 'ed',  Res) :- atom_concat(Root, 'ed',  Res).

/* =============================================================================
   İSİM ANALİZİ
============================================================================= */
translate_noun(Surface, English, Details) :-
    noun_root(Root, EnSing, EnPlural, _, _),

    % 1) Case suffix yakala (eve -> ev + e)
    (   atom_concat(Root, Suf, Surface),
        kb_dynamic:case_suffix(_, Suf, Prep, _),
        Prep \= ''
    ->  % 2) plural kontrolü
        ( (sub_atom(Surface, _, _, _, 'lar'); sub_atom(Surface, _, _, _, 'ler')) ->
            format(atom(English), "~w the ~w", [Prep, EnPlural])
        ;
            format(atom(English), "~w the ~w", [Prep, EnSing])
        ),
        Details = [root:Root, case_suffix:Suf, prep:Prep]
    ;   % case yoksa normal noun
        atom_concat(Root, Suffixes, Surface),
        ( (sub_atom(Suffixes, _, _, _, 'lar'); sub_atom(Suffixes, _, _, _, 'ler')) ->
            English = EnPlural
        ;   English = EnSing
        ),
        Details = [root:Root]
    ).
