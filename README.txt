FUDŌ DŌJŌ MANAGER — wersja 1.0 (PWA)

Aplikacja do lokalnego zarządzania ośrodkiem karate.

Funkcje:
• kartoteka zawodników: dane, grupa, stopień, kontakt, data urodzenia, waga i archiwizacja
• szybki podgląd danych na zawody
• stały grafik tygodniowy i tworzenie treningów
• listy obecności z oznaczeniem obecny / nieobecny / usprawiedliwiony
• punkty naliczane z zapisanych list: trening ogólny +2/-5; kata/kumite +5/0; specjalny/indywidualny +5/0; event +7
• okresy punktowe: grudzień–luty, marzec–maj, czerwiec, wrzesień–listopad oraz rok
• korekty punktowe z datą i uzasadnieniem
• turnieje, startujący, kategorie, wyniki i medale; +7 pkt za udział zawodnika w turnieju
• wydarzenia i uczestnicy; +7 pkt za udział
• ręczna ewidencja miesięcznych opłat
• raporty, druk/PDF, eksport XLSX (wiele arkuszy) i CSV
• kopia zapasowa JSON i odtwarzanie
• lokalna praca offline po pierwszym załadowaniu jako PWA

Ważne ograniczenia:
• Dane przechowywane są lokalnie w przeglądarce/instalacji. Nie ma synchronizacji z innymi urządzeniami.
• Opłaty są oznaczane ręcznie. Bezpośrednia integracja bankowa nie jest włączona.
• Prototyp nie ma kont użytkowników ani szyfrowania bazy. Zabezpiecz telefon blokadą i regularnie eksportuj kopię.
• Przed wpisaniem danych osobowych nieletnich upewnij się, że klub ma właściwą podstawę i procedury ochrony danych.

BEZPŁATNA INSTALACJA PRZEZ GITHUB PAGES:
1. Pobierz i rozpakuj ZIP.
2. Załóż darmowe konto GitHub.
3. Utwórz publiczne repozytorium np. fudo-dojo-manager.
4. Wgraj do repozytorium wszystkie pliki z rozpakowanego folderu: index.html, manifest.webmanifest, sw.js i icons/.
5. Repozytorium → Settings → Pages.
6. Source: Deploy from a branch; Branch: main; Folder: /(root); Save.
7. Poczekaj, aż pojawi się adres HTTPS, zwykle https://TWOJ-LOGIN.github.io/fudo-dojo-manager/
8. Otwórz adres w Chrome na Androidzie → menu ⋮ → Install app / Zainstaluj aplikację lub Add to Home screen.
Hosting i instalacja PWA są bezpłatne. Nie trzeba Google Play.

Po aktualizacji plików w GitHub Pages odśwież aplikację; w razie utrzymującej się starej wersji zamknij ją całkowicie i uruchom ponownie. Zrób kopię JSON przed aktualizacjami.
