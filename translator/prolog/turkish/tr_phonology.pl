:- encoding(utf8).
:- module(tr_phonology, [
    is_vowel/1,
    is_consonant/1,
    reverse_narrowing/2
]).

is_vowel("a"). is_vowel("e"). is_vowel("i"). is_vowel("o"). is_vowel("u").
is_vowel("ı"). is_vowel("ö"). is_vowel("ü").

is_consonant(Char) :-
    \+ is_vowel(Char),
    string_length(Char, 1).

% --- DARALMA TERSİNE ÇEVİRME (Fiiller için) ---
reverse_narrowing("i", "e").  % bekli -> bekle
reverse_narrowing("i", "a").  % basli -> basla
reverse_narrowing("i", "i").  % gidi -> gid (identity, düzensiz kök olarak çözülecek)
reverse_narrowing("ı", "a").  % ağlı -> ağla
reverse_narrowing("ı", "ı").  % identity for back vowel
reverse_narrowing("u", "a").  % oynu -> oyna
reverse_narrowing("u", "e").  % soylu -> soyle
reverse_narrowing("u", "u").  % identity for round vowel
reverse_narrowing("ü", "e").  % özlü -> özle
reverse_narrowing("ü", "ü").  % identity for round-front vowel
