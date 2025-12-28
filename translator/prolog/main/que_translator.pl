:- encoding(utf8).
:- module(que_translator, [cevir/2]).

:- discontiguous tokenize_sentence/2.  % Warning'i kapat

:- use_module('../turkish/tr_sentence').
:- use_module('../english/en_rules').
:- use_module('../kb/kb_dynamic', []).

% Ana çeviri yüklemi
cevir(Sentence, Output) :-
    % 1. Adım: Cümleyi güvenli bir şekilde parçala
    tokenize_sentence(Sentence, Words),
    % 2. Adım: Türkçe analiz (tr_sentence modülünden)
    tr_sentence:analyze_sentence(Words, Analyses),
    % 3. Adım: İngilizce cümleyi inşa et
    build_english_sentence(Analyses, OutAtom),
    Output = OutAtom, 
    !. % Backtracking'i engelle, tek sonuç dön.

% Hata yakalama: Eğer analiz başarısız olursa
cevir(_, 'Translation failed (Analysis error)').

% --- TAMAMEN DÜZELTİLMİŞ tokenize_sentence ---
tokenize_sentence(Sentence, Words) :-
    nonvar(Sentence),  % Boş değişken değilse
    
    % Önce atom'a çevir (String veya Atom olabilir)
    ( atom(Sentence) 
    -> AtomSent = Sentence
    ; atom_string(AtomSent, Sentence)  % String ise atom'a çevir
    ),
    
    % Boşlukları temizle ve normalize et
    atom_string(AtomSent, StrSent),
    split_string(StrSent, " ", " ", StringWords),  % Boşluklardan böl
    
    % String'leri atom'a çevir ve küçük harfe çevir
    maplist(string_to_lower_atom, StringWords, Words).

% String'i atom'a çevir ve küçült
string_to_lower_atom(Str, LowerAtom) :-
    string_lower(Str, LowerStr),
    atom_string(LowerAtom, LowerStr).

% Fallback: Boş input
tokenize_sentence(Sentence, []) :- var(Sentence).
tokenize_sentence('', []).

% --- Geri kalan kod aynı ---

build_english_sentence(Analyses, Out) :-
    verb_phrase(Analyses, VP),
    findall(NP, noun_phrase(Analyses, NP), NPs),
    ( NPs == []
    -> Out = VP
    ;  atomic_list_concat([VP|NPs], ' ', Out)
    ).

verb_phrase(Analyses, VP) :-
    member(A, Analyses),
    is_list(A),
    member(root:TrRoot, A),
    member(tense:Tense, A),
    member(person:Person, A),
    member(plurality:Plurality, A),
    ( member(negation:Neg, A) -> true ; Neg = false ),
    kb_dynamic:verb_root(TrRoot, EnRoot, _),
    en_rules:conjugate_english(EnRoot, Tense, Person, Plurality, Neg, VP),
    !.
verb_phrase(_, 'Verb_Translation_Failed').

noun_phrase(Analyses, Phrase) :-
    member(A, Analyses),
    is_list(A),
    member(eng:Eng, A),
    \+ member(type:pronoun, A),
    ( member(case:Case, A)
    -> case_preposition(Case, Prep),
       ( Prep == '' -> Phrase = Eng
       ; format(atom(Phrase), "~w ~w", [Prep, Eng])
       )
    ; Phrase = Eng
    ).

case_preposition(dative, to).
case_preposition(ablative, from).
case_preposition(locative, in).
case_preposition(genitive, of).
case_preposition(accusative, '').
case_preposition(none, '').
case_preposition(_, '').