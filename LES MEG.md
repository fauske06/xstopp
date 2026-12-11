# XStopp

En egen iPhone-app som åpner x.com, men stopper sveiping til neste video. Videoen går i loop i stedet.

## 1. Bygg appen (på PC, én gang)

1. Lag en gratis konto på github.com hvis du ikke har en.
2. Trykk **New repository**, kall det `XStopp`, velg **Public** og trykk **Create repository**.
3. Trykk på lenken **uploading an existing file**. Dra inn **alt innholdet** i denne mappen, også mappen `.github`. Trykk **Commit changes**.
4. Gå til fanen **Actions**. Byggingen starter av seg selv og tar ca. 5 minutter. Ber den deg skru på Actions, så gjør det og trykk **Run workflow**.
5. Når det er grønn hake: gå til **Releases** (høyre side på forsiden av repoet). Der ligger `XStopp.ipa`.

## 2. Sett opp SideStore (én gang)

Følg den offisielle guiden på sidestore.io. Du trenger PC-en én gang. Etter det fornyer SideStore appene selv hver uke.

## 3. Installer på iPhonen

1. Åpne Releases-siden til repoet ditt i Safari på iPhonen og last ned `XStopp.ipa`.
2. Åpne SideStore → **My Apps** → **+** og velg filen.
3. Åpne XStopp og logg inn på X med brukernavn og passord.

## Greit å vite

- Gratis Apple-ID: maks 3 slike apper samtidig (SideStore teller som én), og de må fornyes hver 7. dag. SideStore gjør det i bakgrunnen.
- Lenker til andre nettsider åpnes i et Safari-vindu oppå appen.
- Sveip fra venstre kant for å gå tilbake.
- Ingen pushvarsler (det har bare den ekte X-appen).
- Endrer du noe i `App/noscroll.js` og laster det opp igjen, bygges en ny versjon automatisk.
