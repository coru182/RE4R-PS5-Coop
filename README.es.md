<p align="center">
  <img src="docs/images/banner.jpg" alt="RE4R PS5 Co-op: dos jugadores, un sillón, pantalla dividida">
</p>

<p align="center">
  <b>Cooperativo local a pantalla dividida para el remake de Resident Evil 4, nativo en PS5.</b><br>
  Una consola, dos controles y ninguna PC en el medio.
</p>

<p align="center">
  <a href="#cómo-empezar">Cómo empezar</a> ·
  <a href="#controles">Controles</a> ·
  <a href="#menú-del-co-op">Menú del co-op</a> ·
  <a href="CHANGELOG.md">Cambios</a> ·
  <a href="README.md">English</a>
</p>

---

El jugador 1 juega la campaña como siempre y el jugador 2 entra cuando quiere como un segundo Leon, con su propia cámara, sus armas, su maletín y su vida, mientras la pantalla se divide en dos.

<p align="center">
  <img src="docs/images/split-screen.webp" width="880" alt="Partida a pantalla dividida capturada en PS5">
  <br><sub>Capturado en una PS5 Pro. Brillo aumentado para que se vea mejor.</sub>
</p>

> [!WARNING]
> **Es una alpha.** Los primeros capítulos se pueden jugar de a dos, pero nadie la recorrió entera, y parte de lo nuevo de esta versión solo se probó en un simulador. Usá una partida que no te importe perder.

<p align="center">
  <img src="docs/images/case-player2.jpg" width="880" alt="El jugador 2 mueve un arma en su maletín mientras el jugador 1 sigue jugando">
</p>

El estado de cada parte está en la [tabla en inglés](README.md#status).

## Requisitos

- Una PS5 que ya pueda ejecutar payloads ELF. Probado en una PS5 Pro con firmware 14.23.
- El remake de Resident Evil 4, `PPSA07411`, en la versión exacta soportada: un ejecutable descifrado con 176506 tipos. Con cualquier otra, el programa avisa y termina sin tocar el juego.
- Dos controles, cada uno con un usuario distinto (puede ser un invitado). Los del PlayStation VR2 pueden estar prendidos, pero no se puede jugar con ellos.

> [!CAUTION]
> No saques la comprobación de versión: leer el código de una copia cifrada puede colgar toda la consola.

## Cómo empezar

1. Bajá `re4coop.elf` de [Releases](../../releases), o [compilalo](docs/building.md).
2. Abrí el juego con los dos controles prendidos y quedate en el menú principal.
3. Mandá `re4coop.elf` a tu cargador de ELF, normalmente en el puerto 9021.
4. Esperá el aviso "Co-op 0.1.0 alpha is ready" y cargá una partida que no te importe perder.
5. El jugador 2 entra manteniendo el **panel táctil** y apretando **Options** en el segundo control.
6. La primera vez, el jugador 1 tiene que abrir su maletín. Así el mod aprende cómo tiene que ser el del jugador 2, y después queda guardado.

Los pasos 2 a 5 se repiten cada vez que se abre el juego. Mientras hay dos jugadores se apaga el trazado de rayos del juego, porque dos cámaras no lo pueden usar a la vez.

`re4coop_test.elf` es lo mismo, con un rifle con mira telescópica, una escopeta, una ametralladora y balas infinitas para el jugador 2, para probar cosas rápido. Con ese no se guarda lo que lleva el jugador 2.

## Controles

El jugador 2 usa los controles del juego, y además:

| Acción | Quién | Botones |
|---|---|---|
| Entrar o salir | Jugador 2 | Mantener el **panel táctil** y apretar **Options** |
| Menú del co-op | Cualquiera | Mantener **L3 + R3** un segundo |
| Ir al lado del jugador 1 | Jugador 2 | Toque corto de **L3 + R3** |
| Levantar al otro jugador | Cualquiera | Mantener **X** a su lado |
| Curarse | Jugador 2 | Mantener **Triángulo** |
| Abrir o cerrar su maletín | Jugador 2 | **Triángulo** |

En el maletín del jugador 2:

| Botones | |
|---|---|
| **X** | Lo que se puede hacer con el objeto: usar, equipar, cruceta, fabricar, piezas, examinar, tirar |
| **Cuadrado** | Moverlo. Si se suelta sobre otro, los combina, los junta o los intercambia. Las balas sobre su arma la cargan, y una pieza se coloca |
| **L1 / R1** | Girar lo que se mueve |
| **L3** | Ordenar todo |
| **R3** | Cambiar entre los paneles del juego y otros más simples, por si algo se ve mal |
| **Círculo** | Volver o cerrar |

## Menú del co-op

Con **L1 / R1** se cambia de página y con **Círculo** se cierra. El juego sigue mientras tanto.

| Página | Opción | Al principio |
|---|---|---|
| Jugar | Entra o sale el jugador 2 | |
| | Traer al jugador 2 con el 1 | |
| | Fuego amigo: los disparos y golpes de un jugador también lastiman al otro | No |
| Jugador 2 | Aspecto: igual al jugador 1, o un personaje cargado en esa parte del juego | Igual al 1 |
| | Balas infinitas: no, para el jugador 2 o para los dos | No |
| | Daño que recibe: normal, la mitad o nada | Normal |
| | Copiar el maletín del jugador 1: todo lo que lleva ahora, también las armas nuevas | |
| | Provisiones para los dos: materiales, balas, hierbas y piezas para sus armas, lo que entre. Lo que recibe el jugador 1 queda guardado en la partida | |
| | Entrar automáticamente al cargar una partida | No |
| Controles | Velocidad de cámara, velocidad al apuntar, invertir eje vertical | 100 %, 100 %, no |
| | Vibración, efecto de los gatillos y parlante del segundo control | Sí |
| | Valores de fábrica | |

## Si algo falla

El registro de cada partida queda en `/data/re4core/re4coop.txt`, y el de la anterior al lado, en `re4coop_prev.txt`. Adjuntalo si abrís un issue.

| Mensaje | Qué hacer |
|---|---|
| *supported version of RE4 not found* | Abrí el juego y esperá el menú principal antes de mandar el archivo. Si ya estaba abierto, no es la [versión soportada](#requisitos) o es una copia cifrada |
| *the core is already loaded* | Cerrá el juego, abrilo de nuevo y mandá el archivo una sola vez |
| *No hay un segundo control* | Prendelo y entrá con otro usuario o un invitado. Los del PlayStation VR2 no cuentan |
| *El jugador 2 no pudo entrar* | Caminen a un lugar más abierto y prueben de nuevo |
| *Apaguen el trazado de rayos en las opciones del juego* | Háganlo en las opciones gráficas y entren de nuevo |
| *... is left out this time: the game closed while ...* | La última vez el juego se cerró usando esa parte, así que esta vez va sin ella. La próxima se intenta de nuevo |
| *the game crashed* | Abrí un issue con el registro |

Si hay más de dos controles prendidos, el jugador 2 es quien aprieta **panel táctil + Options**. Si algo queda trabado, el jugador 2 puede salir y volver a entrar. Para empezar de cero, borrá `/data/re4core/data` con el juego cerrado: ahí están las opciones y lo que lleva el jugador 2, nunca tus partidas.

## Licencia

[GPL-3.0](LICENSE). Proyecto de fans, sin relación con Capcom ni con Sony Interactive Entertainment. No incluye archivos del juego. Las capturas pertenecen a sus dueños.
