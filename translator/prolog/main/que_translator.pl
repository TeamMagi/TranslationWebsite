:- encoding(utf8).
:- module(que_translator, [cevir/2]).

:- discontiguous tokenize_sentence/2.

:- use_module('../turkish/tr_sentence').
:- use_module('../english/en_rules').
:- use_module('../kb/kb_dynamic', []).

% Ana çeviri yüklemi
cevir(Sentence, Output) :-
    tokenize_sentence(Sentence, Words),
    tr_sentence:analyze_sentence(Words, Analyses), % Eğer kelime yoksa burası fail verecek
    build_english_sentence(Analyses, OutAtom),
    Output = OutAtom, 
    !. 

% FAIL Yakalayıcı: Yukarıdaki adım fail verirse buraya düşer.
% Python kodu "Translation failed" metnini görünce AI'ya geçecek.
cevir(_, 'Translation failed').

% --- TOKENIZER ---
tokenize_sentence(Sentence, Words) :-
    nonvar(Sentence),
    ( atom(Sentence) -> AtomSent = Sentence ; atom_string(AtomSent, Sentence) ),
    atom_string(AtomSent, StrSent),
    split_string(StrSent, " ", " ", StringWords),
    maplist(string_to_lower_atom, StringWords, Words).

string_to_lower_atom(Str, LowerAtom) :-
    string_lower(Str, LowerStr),
    atom_string(LowerAtom, LowerStr).
tokenize_sentence(Sentence, []) :- var(Sentence).
tokenize_sentence('', []).

% --- CÜMLE İNŞASI ---
build_english_sentence(Analyses, Out) :-
    extract_verb(Analyses, VerbChunk, OtherAnalyses),
    partition_roles(OtherAnalyses, VerbChunk, Subject, Object, Indirects),
    
    ( Subject \= '' -> Parts1 = [Subject, VerbChunk] ; Parts1 = [VerbChunk] ),
    ( Object \= ''  -> append(Parts1, [Object], Parts2) ; Parts2 = Parts1 ),
    ( Indirects \= [] -> append(Parts2, Indirects, FinalParts) ; FinalParts = Parts2 ),
    
    atomic_list_concat(FinalParts, ' ', Out).

% --- FİİL İŞLEME ---
extract_verb(Analyses, VP, Others) :-
    select(A, Analyses, Others),
    member(root:TrRoot, A),
    kb_dynamic:verb_root(TrRoot, EnRoot, _),
    translate_verb_phrase(A, EnRoot, VP), !.

% DÜZELTME BURADA: 'is' fallback'ini kaldırdık. 
% Fiil bulamazsa fail versin ki cevir/2 'Translation failed' desin.
% extract_verb(Analyses, 'is', Analyses) :- !.  <-- BU SATIR SİLİNDİ

translate_verb_phrase(A, EnRoot, VP) :-
    member(tense:Tense, A),
    member(person:Person, A),
    member(plurality:Plurality, A),
    ( member(negation:Neg, A) -> true ; Neg = false ),
    
    ( member(question:true, A) 
    -> en_rules:build_question(EnRoot, Tense, Person, Plurality, VP)
    ;  en_rules:conjugate_english(EnRoot, Tense, Person, Plurality, Neg, VP)
    ).

% --- ÖGE AYIRISTIRMA (PARTITIONING) ---
partition_roles([], _, '', '', []).

partition_roles([A|Rest], VerbInfo, Subj, Obj, [Ind|RestInd]) :-
    member(case:Case, A),
    member(Case, [dative, locative, ablative]),
    noun_phrase(A, Ind),
    partition_roles(Rest, VerbInfo, Subj, Obj, RestInd), !.

partition_roles([A|Rest], VerbInfo, Subj, Obj, Indirects) :-
    member(case:accusative, A),
    noun_phrase(A, Obj),
    partition_roles(Rest, VerbInfo, Subj, '', Indirects), !.

partition_roles([A|Rest], VerbInfo, Subj, Obj, Indirects) :-
    (member(case:nominative, A); \+ member(case:_, A)),
    noun_phrase(A, Subj),
    partition_roles(Rest, VerbInfo, '', Obj, Indirects), !.
    
partition_roles([_|Rest], VerbInfo, Subj, Obj, Ind) :-
    partition_roles(Rest, VerbInfo, Subj, Obj, Ind).

% --- NOUN PHRASE ---
noun_phrase(A, Phrase) :-
    member(eng:Eng, A),
    \+ member(type:pronoun, A),
    ( member(possessive:Poss, A), Poss \= "yok"
    -> possessive_pronoun(Poss, MyYour),
       format(atom(BasePhrase), "~w ~w", [MyYour, Eng])
    ;  BasePhrase = Eng
    ),
    ( member(case:Case, A)
    -> case_preposition(Case, Prep),
       ( Prep == '' -> Phrase = BasePhrase
       ; format(atom(Phrase), "~w ~w", [Prep, BasePhrase])
       )
    ; Phrase = BasePhrase
    ).

possessive_pronoun("1s", my).
possessive_pronoun("2s", your).
possessive_pronoun("3s", "his/her").
possessive_pronoun("1p", our).
possessive_pronoun("2p", your).
possessive_pronoun("3p", their).
possessive_pronoun(_, '').

case_preposition(dative, to) :- !.
case_preposition(ablative, from) :- !.
case_preposition(locative, in) :- !.
case_preposition(genitive, of) :- !.
case_preposition(accusative, '') :- !.
case_preposition(none, '') :- !.
case_preposition(_, '').