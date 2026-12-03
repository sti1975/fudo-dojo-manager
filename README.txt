# FUDŌ DŌJŌ Manager

PWA do zarządzania klubem karate Kyokushin. Aplikacja jest publikowana przez GitHub Pages, korzysta z Supabase Auth i synchronizuje dane klubu z bazą Supabase.

## Aktualny stan aplikacji

- Aplikacja jest jednostronicową PWA; główna logika interfejsu znajduje się w `index.html`.
- `config.js` zawiera wyłącznie publiczny adres projektu i klucz publishable/anon przeznaczony do użycia w przeglądarce.
- Uwierzytelnianie i sesje obsługuje Supabase Auth.
- Dane klubu są przechowywane w tabeli `dojo_data` w Supabase. Przeglądarka zachowuje lokalną kopię/cache, a zmiany kierownika są zapisywane do chmury z krótkim opóźnieniem.
- Synchronizacja realtime odświeża dane, gdy zmieni je inne urządzenie. Przy braku sieci aplikacja może otworzyć zapisany shell i lokalne dane; zmiany offline nie powinny być traktowane jako potwierdzone w chmurze, dopóki status nie pokaże synchronizacji.
- Konta dodatkowe (wiceprezes, opiekun, zawodnik) korzystają z kontrolowanego dostępu przez role, powiązania profili i funkcje SQL/RLS.
- Zaproszenia kont wykonuje Edge Function `invite-club-account`.

## Pliki główne

| Plik | Rola |
|---|---|
| `index.html` | Interfejs i logika aplikacji |
| `config.js` | Publiczna konfiguracja Supabase |
| `sw.js` | Cache PWA i obsługa offline |
| `manifest.webmanifest` | Metadane instalacji PWA |
| `supabase/functions/invite-club-account/index.ts` | Kod źródłowy funkcji zaproszeń |
| `supabase/*.sql` | Skrypty zmian i konfiguracji bazy |

## Konfiguracja Supabase

W `config.js` ustaw wartości projektu:

```js
window.SUPABASE_URL = 'https://YOUR_PROJECT.supabase.co';
window.SUPABASE_ANON_KEY = 'YOUR_PUBLISHABLE_OR_ANON_KEY';
```

Nie umieszczaj w repozytorium klucza `service_role`, sekretów SMTP ani innych sekretów serwerowych. Repozytorium jest publiczne, a klucz publishable/anon jest publiczny z założenia — bezpieczeństwo danych musi wynikać z RLS, uprawnień funkcji i walidacji po stronie serwera.

Dla Edge Function `invite-club-account` ustaw w Supabase secrets:
- `SUPABASE_URL`
- `SUPABASE_SERVICE_ROLE_KEY` (zalecana nazwa; aktualna funkcja obsługuje też starszą nazwę `SERVICE_ROLE_KEY`)
- `SUPABASE_ANON_KEY` (używany do walidacji JWT osoby wywołującej)

Funkcja zaproszeń wymaga aktywnego konta kierownika. Nie wysyłaj klucza service role do przeglądarki.

## Publikacja

1. W GitHub: **Settings → Pages**, źródło `Deploy from a branch`, branch `main`, katalog `/(root)`.
2. Wypchnij zmianę do `main` po sprawdzeniu PR.
3. Poczekaj na publikację GitHub Pages.
4. Uruchom aplikację online przynajmniej raz. Service worker pobierze aktualny HTML i konfigurację, a potem zachowa je jako fallback offline.
5. Po zmianie `config.js` sprawdź status połączenia i zaloguj się ponownie, jeśli sesja wymaga odświeżenia.

## Bezpieczny sposób pracy nad projektem

- Nie pracuj bezpośrednio na `main`. Każdą naprawę wykonuj na osobnym branchu i otwieraj Pull Request.
- Przed zmianą sprawdź aktualny kod w GitHub oraz wersję wdrożoną w Supabase. Nie zakładaj, że repozytorium i produkcyjna Edge Function są identyczne.
- Nie wykonuj automatycznie migracji SQL na produkcji. Najpierw sprawdź SQL, polityki RLS i wpływ na istniejące dane.
- Po każdej zmianie uruchom kontrolę `node scripts/validate-app.mjs` (jest też uruchamiana przez GitHub Actions).
- Przed większą zmianą danych zrób kopię zapasową z aplikacji i sprawdź, czy status synchronizacji potwierdza zapis w chmurze.

## Dane i prywatność

Aplikacja może przechowywać dane zawodników, w tym dane osób nieletnich. Ogranicz dostęp do kont i urządzeń, utrzymuj właściwe polityki RLS, nie udostępniaj publicznie eksportów ani zrzutów bazy i przechowuj kopie zapasowe w bezpiecznym miejscu. Publiczny kod aplikacji nie powinien zawierać danych osobowych ani sekretów serwerowych.

## Diagnostyka

- **Stara wersja na telefonie:** zamknij aplikację całkowicie, otwórz ją online i odśwież. `sw.js` używa strategii network-first dla dokumentu i `config.js`.
- **Błąd synchronizacji:** sprawdź status aplikacji, sesję Auth, logi Postgres/API i polityki RLS w Supabase.
- **Błąd zaproszenia:** sprawdź logi Edge Function `invite-club-account`, sekret service role i uprawnienia kierownika.
- **„Error in message stream” w ChatGPT:** to komunikat transportu odpowiedzi ChatGPT, nie kod aplikacji. Jeśli pojawia się równocześnie z błędem aplikacji, porównaj go z konsolą przeglądarki i logami Supabase; sam komunikat nie dowodzi awarii połączenia GitHub–Supabase.


## E-maile i przekierowania Auth

Docelowy adres aplikacji w Supabase Auth:
- Site URL: https://sti1975.github.io/fudo-dojo-manager/
- Redirect URL: https://sti1975.github.io/fudo-dojo-manager/

Edge Function `invite-club-account` przekazuje jawny redirectTo do zaproszenia. Opcjonalny sekret `APP_URL` powinien wskazywać ten sam adres (funkcja ma bezpieczną wartość domyślną dla GitHub Pages).

Treści wiadomości Auth (potwierdzenie adresu, zaproszenie i reset hasła) konfiguruje się w Supabase Dashboard → Authentication → Email Templates. Używaj `{{ .ConfirmationURL }}` jako linku, aby Supabase zachował swój bezpieczny przepływ potwierdzenia. Wiadomości trzeba ustawić osobno dla szablonów Confirmation, Invite i Reset Password.
