# Scootergame

Nekonečný runner na elektrokoloběžce. Stačí otevřít `index.html` v prohlížeči (funguje i přímo z disku, bez serveru).

## Struktura

```
index.html        kostra stránky a menu (HTML)
css/style.css     vzhled menu a překryvných obrazovek
assets/*.png      obrázky (jezdec, překážky, bonusy)
js/core.js        canvas, rozměry, perspektiva
js/sprites.js     načtení obrázků a jejich kreslení
js/state.js       stav hry, uložený postup, mise
js/audio.js       zvukové efekty, vibrace a generovaná hudba
js/game.js        herní proměnné, start / pauza / konec hry
js/input.js       klávesnice a dotyková gesta
js/logic.js       generování překážek, pohyb, kolize
js/world.js       kreslení ulice, domů a pozadí, lampy a stromy na chodnících
js/traffic.js     auta v protisměru i zezadu (výstraha, troubení, "Hovado!")
js/entities.js    kreslení překážek, lajků a powerbank
js/character.js   kreslená postava jezdce (vektorově, bez obrázku)
js/rider.js       animace jezdce (náklon, skok, pád)
js/hud.js         HUD a hlavní funkce render()
js/menu.js        menu, obchod, mise, nastavení
js/main.js        herní smyčka
```

Skripty jsou obyčejné (ne ES moduly) a sdílejí globální proměnné, proto záleží na pořadí, v jakém je `index.html` načítá.
