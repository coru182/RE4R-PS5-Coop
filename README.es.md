<p align="center">
  <img src="docs/images/banner.jpg" alt="RE4R PS5 Co-op: dos jugadores, un sillón, pantalla dividida">
</p>

<p align="center">
  <b>Cooperativo local a pantalla dividida para el remake de Resident Evil 4, nativo en PS5.</b><br>
  Una consola, dos controles y ninguna PC en el medio.
</p>

<p align="center"><a href="README.md">English</a></p>

---

El jugador 1 juega la campaña como siempre y el jugador 2 entra como un segundo Leon, con su propia cámara, sus armas y su vida.

<p align="center">
  <img src="docs/images/split-screen.webp" width="880" alt="Partida a pantalla dividida capturada en PS5">
  <br><sub>Capturado en una PS5 Pro. Brillo aumentado para que se vea mejor.</sub>
</p>

> [!WARNING]
> **En desarrollo.** Se puede caminar, disparar, abrir puertas, caer y levantarse entre los dos, pero lo más nuevo, como curarse solo y guardar lo que lleva el jugador 2, todavía no se probó en la consola. Usá una partida que no te importe perder.

El estado de cada parte está en la [tabla en inglés](README.md#status).

## Requisitos

- Una PS5 que ya pueda ejecutar payloads ELF. Probado en una PS5 Pro con firmware 14.23.
- El remake de Resident Evil 4, `PPSA07411`, en la versión exacta soportada: un ejecutable descifrado con 176506 tipos. Con cualquier otra, el programa avisa y termina sin tocar el juego.
- Dos controles.

> [!CAUTION]
> No saques la comprobación de versión: leer el código de una copia cifrada puede colgar toda la consola.

## Cómo probarlo

1. Compilá `re4coop.elf` ([instrucciones, en inglés](docs/building.md)). Todavía no hay versiones publicadas.
2. Abrí el juego con los dos controles prendidos y quedate en el menú principal.
3. Mandá `re4coop.elf` a tu cargador de ELF, normalmente en el puerto 9021.
4. Cargá una partida. El jugador 2 aparece al lado del 1 y la pantalla se divide.

| Acción | Quién | Botones |
|---|---|---|
| Traer al jugador 2 y, si todavía no levantó nada, volver a llenarle el maletín | Jugador 2 | **L3 + R3** |
| Cambiar el aspecto del jugador 2 | Jugador 2 | Mantener **L3 + R3** 2 segundos |
| Curarse | Jugador 2 | Mantener **Triángulo** |
| Abrir o cerrar su maletín | Jugador 2 | Apretar **Triángulo** |
| En el maletín | Jugador 2 | **Cruz** opciones, **Cuadrado** mover (soltar un objeto sobre otro los combina, los junta o los intercambia), **L1 / R1** girar, **L3** ordenar, **R3** números y cursor originales o dibujados, **Círculo** cerrar |
| Levantar al otro jugador | Cualquiera | Mantener **X** a su lado |

El registro de cada partida queda en `/data/re4core/re4coop.txt`.

## Licencia

[GPL-3.0](LICENSE). Proyecto de fans, sin relación con Capcom ni con Sony Interactive Entertainment. No incluye archivos del juego. Las capturas pertenecen a sus dueños.
