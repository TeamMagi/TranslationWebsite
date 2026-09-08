:- encoding(utf8).
:- module(tr_clause, [
    strip_infinitive_nd/3,
    strip_adverbial_nd/4
]).

:- use_module('../kb/kb_dynamic').
:- use_module(tr_verbs).

/* =============================================================================
   FAZ 5 (Prolog Katmani Derinlestirme Plani) - AŞAMA 5a/5b: MASTAR TÜMLECİ
   VE ZARF-FİİL (basit, ana cumle yapisini bozmayan ekler)

   KAPSAM (bilerek sinirli): Bu dosya SADECE 5a (-mek/-mak mastar tumleci,
   ör. "gelmek istiyorum") ve 5b'nin MANNER (durum) kismini (-erek/-arak,
   ör. "koşarak geldi") kapsar. 5b'nin TEMPORAL kismi (-ince/-ınca/vb,
   "gelince" = "when he/she came") ve 5c/5d (sifat-fiil, isim-fiil TAM yan
   cumle gomme, ör. "geldiğini gördüm") bu turda YAPILMADI - plan'in kendi
   tahminine gore (5d) tek basina 1-4. fazlarin toplami kadar is cikarabilir;
   tam bir DCG tabanli gomme-cumle grameri gerektirir. Kapsam disi, ayri
   bir tur.

   Kok bulma icin tr_verbs:find_matching_root_nd/3 YENIDEN KULLANILIYOR
   (duzensiz kok/unsuz yumusama-sertlesme/ikizlesme kurallari zaten orada
   var, tekrar yazilmadi).
============================================================================= */

% strip_infinitive_nd(+Word, -Root, -Step)
% "gelmek" -> Root=gel (mastar eki -mek/-mak soyulur, kok tr_verbs'in
% genel-amacli kok-eslestirmesiyle dogrulanir).
strip_infinitive_nd(Word, Root, step(infinitive, matched, Suffix, 10)) :-
    atom(Word),
    member(Suffix, [mek, mak]),
    atom_concat(Stem, Suffix, Word),
    Stem \= '',
    tr_verbs:find_matching_root_nd(Stem, Root, _RootStep),
    kb_dynamic:verb_root(Root, _, _).

% strip_adverbial_nd(+Word, -Root, -AdvType, -Step)
% "koşarak" -> Root=koş, AdvType=manner ("by running" / "running").
% NOT: sadece MANNER (-erek/-arak) kapsaniyor - TEMPORAL (-ince ailesi)
% bilerek disarida birakildi (bkz. modul basi NOT).
strip_adverbial_nd(Word, Root, manner, step(adverbial, matched, Suffix, 10)) :-
    atom(Word),
    member(Suffix, [erek, arak]),
    atom_concat(Stem, Suffix, Word),
    Stem \= '',
    tr_verbs:find_matching_root_nd(Stem, Root, _RootStep),
    kb_dynamic:verb_root(Root, _, _).
