:- encoding(utf8).
:- module(tr_clause, [
    strip_infinitive_nd/3,
    strip_adverbial_nd/4,
    strip_participle_nd/3,
    strip_nominalized_nd/5
]).

:- use_module('../kb/kb_dynamic').
:- use_module(tr_verbs).

/* =============================================================================
   FAZ 5 (Prolog Katmani Derinlestirme Plani) - YAN CÜMLE DESTEĞİ (5a-5d)

   Kok bulma icin tr_verbs:find_matching_root_nd/3 YENIDEN KULLANILIYOR
   (duzensiz kok/unsuz yumusama-sertlesme/ikizlesme kurallari zaten orada
   var, tekrar yazilmadi) - butun asagidaki yuklemler bunu paylasir.

   atom_concat(Stem, Suffix, Word) ile ek soyma - bu SEKIL kelimenin
   SONUNA sabitlidir (tr_verbs.pl'de belgelenen sub_string tabanli
   orta-kelime-eslesme hatasindan FARKLI ve ONDAN BAGISIK bir mekanizma).
============================================================================= */

% =============================================================================
% 5a: MASTAR TÜMLECİ (-mek/-mak)
% =============================================================================
% "gelmek" -> Root=gel (ör. "gelmek istiyorum" -> "I want to come")
strip_infinitive_nd(Word, Root, step(infinitive, matched, Suffix, 10)) :-
    atom(Word),
    member(Suffix, [mek, mak]),
    atom_concat(Stem, Suffix, Word),
    Stem \= '',
    tr_verbs:find_matching_root_nd(Stem, Root, _RootStep),
    kb_dynamic:verb_root(Root, _, _).

% =============================================================================
% 5b: ZARF-FİİL (-erek/-arak MANNER, -ince ailesi TEMPORAL)
% =============================================================================
% "koşarak" -> Root=koş, AdvType=manner ("came running")
strip_adverbial_nd(Word, Root, manner, step(adverbial, matched, Suffix, 10)) :-
    atom(Word),
    member(Suffix, [erek, arak]),
    atom_concat(Stem, Suffix, Word),
    Stem \= '',
    tr_verbs:find_matching_root_nd(Stem, Root, _RootStep),
    kb_dynamic:verb_root(Root, _, _).

% "gelince" -> Root=gel, AdvType=temporal ("upon coming"). -ince ailesi
% Turkce'de KISI EKI ALMAZ (gelince = ben/sen/o gelince hepsi ayni) - bu
% yuzden find_person'a ihtiyac yok, -erek ile ayni basitlikte.
strip_adverbial_nd(Word, Root, temporal, step(adverbial, matched, Suffix, 10)) :-
    atom(Word),
    member(Suffix, [ince, ınca, unca, ünce]),
    atom_concat(Stem, Suffix, Word),
    Stem \= '',
    tr_verbs:find_matching_root_nd(Stem, Root, _RootStep),
    kb_dynamic:verb_root(Root, _, _).

% =============================================================================
% 5c: SIFAT-FİİL (-en/-an) - isim oncesi katilimci ("gelen adam")
% =============================================================================
% "gelen" -> Root=gel ("the coming man" / "the man who came" - basit
% prenominal katilimci olarak, mevcut sifat-tamlamasi kalibiyla AYNI
% sekilde noun_phrase'e akar).
%
% BILINEN RISK: -en/-an 2 harfli, kisa bir ek - tr_verbs.pl'deki
% mid-word-suffix hatasindan BAGISIK olsa da (atom_concat SONA sabit),
% kisa suffix'ler yanlislikla baska bir kelimenin (ör. "kalem" -> "kal"+
% "em" DEGIL ama teorik olarak baska bir kelime icin benzer bir tesaduf
% olabilir) kokune denk gelebilir. Bu, sifat-tamlamasi bigram'inin
% (tr_sentence.pl) zaten tasidigi genel riskle AYNI kategoride - mevcut
% mimariyle tutarli, ayrica bir koruma eklenmedi.
strip_participle_nd(Word, Root, step(participle, matched, Suffix, 10)) :-
    atom(Word),
    member(Suffix, [en, an]),
    atom_concat(Stem, Suffix, Word),
    Stem \= '',
    tr_verbs:find_matching_root_nd(Stem, Root, _RootStep),
    kb_dynamic:verb_root(Root, _, _).

% =============================================================================
% 5d: İSİM-FİİL (-dığı ailesi) - GÖMÜLÜ NESNE CÜMLESİ
% =============================================================================
% "geldiğini" -> Root=gel, Person=3, Case=accusative
% ("geldiğini gördüm" -> "I saw that he/she came")
%
% KAPSAM (BILEREK DAR): SADECE 3. TEKİL ŞAHIS + BELİRTME HALİ (en yaygin
% kalip - algi/biliş fiillerinin (gördüm/bildim/duydum) nesnesi olarak
% kullanilan "biri Y yaptığını Z-di" yapisi). Diger sahislar (1./2. tekil/
% çoğul: "geldiğimi", "geldiğini"[2.tekil], vb.) ve diger haller (yalın,
% -e, -de, -den) bu turda YAPILMADI - genisletme icin ayni desen
% (suffix listesi + person/case sabiti) tekrarlanabilir, ama TAM
% morfolojik uretim (govde+dık+iyelik+tampon+hal ayri ayri BIRLESTIRME)
% degil, KALIP-TABANLI (sabit son-ek listesi) bir tanima - bu, gercek bir
% DCG'nin yapacagi tam bilesimsel uretimin bir YAKLASTIRMASIDIR.
strip_nominalized_nd(Word, Root, 3, accusative, step(nominalized, matched, Suffix, 10)) :-
    atom(Word),
    member(Suffix, [dığını, diğini, duğunu, düğünü, tığını, tiğini, tuğunu, tüğünü]),
    atom_concat(Stem, Suffix, Word),
    Stem \= '',
    tr_verbs:find_matching_root_nd(Stem, Root, _RootStep),
    kb_dynamic:verb_root(Root, _, _).
