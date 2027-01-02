<p align="center">
  <img src="docs/images/banner.jpg" alt="RE4R PS5 Co-op: dos jugadores, un sillón, pantalla dividida">
</p>

<p align="center">
  <b>Cooperativo local a pantalla dividida para el remake de Resident Evil 4, nativo en PS5.</b><br>
  Una consola, dos controles y ninguna PC en el medio.
</p>

<p align="center">
  <a href="LICENSE"><img alt="Licencia: GPL-3.0" src="https://img.shields.io/badge/licencia-GPL--3.0-b3262b"></a>
  <img alt="Plataforma: PS5" src="https://img.shields.io/badge/plataforma-PS5-2b2d33">
  <img alt="Firmware probado: 14.23" src="https://img.shields.io/badge/firmware%20probado-14.23-2b2d33">
  <img alt="Estado: alpha" src="https://img.shields.io/badge/estado-alpha-c98a1b">
</p>

<p align="center">
  <a href="#cómo-empezar">Cómo empezar</a> ·
  <a href="#controles">Controles</a> ·
  <a href="#menú-del-co-op">Menú del co-op</a> ·
  <a href="#cómo-reportar-un-problema">Reportar un problema</a> ·
  <a href="README.md">English</a>
</p>

---

Un solo Leon nunca alcanzó para ese pueblo. El jugador 1 juega la campaña como siempre y el jugador 2 entra cuando quiere, como un segundo Leon o como Ada, Ashley o Luis, con su propia cámara, sus armas, su maletín y su vida, mientras la pantalla se divide en dos.

<p align="center">
  <img src="docs/images/split-screen.webp" width="880" alt="Partida a pantalla dividida en PS5: el jugador 2 entra como Luis, los dos defienden un paso contra los aldeanos y el jugador 2 examina algo en su maletín">
  <br><sub>Capturado en una PS5 Pro mientras se hacía el mod. Brillo aumentado: la consola graba el HDR mucho más oscuro de lo que se ve en la tele.</sub>
</p>

> [!WARNING]
> **Es una alpha, y sale para juntar reportes.** Los primeros capítulos se pueden jugar de a dos, pero nadie recorrió la campaña entera, y parte de lo nuevo solo se probó en un simulador. Usá una partida que no te importe perder, mirá primero [qué anda](#estado) y [contanos](#cómo-reportar-un-problema) qué no.

## Qué es

Un programa que se carga dentro del juego abierto, trae Lua 5.4 y ofrece funciones parecidas a las de [REFramework](https://github.com/praydog/REFramework), que en PS5 no existe. El cooperativo es un script original hecho sobre eso.

## Qué trae

- **Pantalla dividida de verdad**, con una cámara por jugador que frena en las paredes y ve lo mismo que la del juego
- **Entrar y salir cuando quieras** con el segundo control
- **Un segundo jugador completo:** camina, corre, da media vuelta, apunta, dispara con retroceso, recarga, patea, remata en el piso, abre y revienta puertas, junta cosas
- **Leon, Ada, Ashley o Luis** para el jugador 2, cada uno con sus proporciones, mientras ese personaje esté cargado en esa parte del juego
- **Su propio maletín**, con los modelos y paneles originales, en su mitad y sin frenar el juego: mover, girar, ordenar, equipar, combinar, fabricar, examinar, poner piezas, elegir la cruceta
- **Compartir lo que llevás:** balas, hierbas, materiales y granadas se le pueden dar al otro jugador, todo o una parte, desde cualquiera de los dos maletines
- **Su propia interfaz**, hecha con los elementos del juego: vida, balas, cruceta, mira, botones sobre puertas y objetos, vista previa de lo que tiene cerca
- **Su propio DualSense:** gatillos, vibración y parlante para lo que hace el jugador 2, y nada más que eso, y la luz con su vida
- **Caído, no muerto:** el que se queda sin vida cae y el otro lo levanta. La partida termina si caen los dos
- **Las reglas las ponés vos:** objetos y armas nuevas para los dos o cada uno lo suyo, enemigos más resistentes de a dos, ayuda para apuntar para el jugador 2, fuego amigo, daño, balas infinitas
- **La lancha, el carrito de la mina y la moto de agua** juntos: una sola pantalla y sirven los dos controles
- **Menús a pantalla completa:** el mapa, la pausa y el maletín del jugador 1 usan toda la pantalla, y después se vuelve a dividir. Cualquiera de los dos controles puede frenar el juego
- **Solo en memoria:** no modifica ningún archivo del juego; al cerrarlo no queda nada
- **Listo para reportar:** marcás un momento desde el menú y el registro dice qué estaba pasando. Si el juego se cierra, dice dónde, y la parte que se estaba usando queda afuera la próxima vez

<table>
  <tr>
    <td><img src="docs/images/chainsaw.jpg" alt="Los dos apuntan: el jugador 1 a los aldeanos, el jugador 2 al de la motosierra"></td>
    <td><img src="docs/images/characters.jpg" alt="El jugador 2 juega como Luis y ve al jugador 1 apuntando a su lado"></td>
  </tr>
  <tr>
    <td><img src="docs/images/revive.jpg" alt="El jugador 1 levanta al jugador 2, que está caído"></td>
    <td><img src="docs/images/crafting.jpg" alt="El jugador 2 combina hierbas en su maletín mientras el jugador 1 sigue jugando"></td>
  </tr>
  <tr>
    <td><img src="docs/images/ada.jpg" alt="El jugador 2 como Ada, con la vista previa de lo que dejó un enemigo, mientras el jugador 1 espera adentro de una casa"></td>
    <td><img src="docs/images/menu.jpg" alt="El menú del co-op en la mitad del jugador 2: fuego amigo, objetos que se juntan, armas nuevas para los dos, enemigos con dos jugadores, levantarse solo"></td>
  </tr>
</table>

## Estado

**Jugado en una consola:** entrar y salir, pantalla dividida y cámaras; moverse, apuntar y disparar; puertas; aturdir enemigos, patadas y remates con el botón del juego, frenar golpes con el cuchillo con los tiempos del jugador 1, daño, caer y levantarse; juntar cosas (las armas, los tesoros, las llaves y la plata van para el jugador 1); el maletín del jugador 2 entero; dar balas, hierbas, materiales y granadas de un maletín al otro; su interfaz, con sus balas también cuando recarga; vibración y luz del segundo control; Ada, Ashley y Luis, bien agarrados a su pistola, y cambiar entre ellos sin salir; la vista previa de lo que el jugador 2 tiene cerca y el brillo sobre lo que dejan los enemigos; el menú del co-op. En una PS5 Pro son 60 cuadros por segundo con dos jugadores, medidos en los primeros capítulos.

**Nuevo en esta versión, probado solo en un simulador.** Los reportes sobre esto son los que más valen, también los que digan que anda:

- La lancha, el carrito y la moto de agua
- La mano izquierda del jugador 2 en la escopeta, el rifle y las demás armas largas: con el arma baja, caminando y apuntando, igual que el jugador 1
- Miras telescópicas y de hierro del jugador 2: con la telescópica tiene su propia imagen en el vidrio, nítida, y el jugador 1 le sigue viendo el rifle entero
- Entrar lejos de la cámara del jugador 1, para que el jugador 2 se vea desde el primer momento
- High Frame Rate en una PS5 Pro: puede quedar prendido, el juego no se cierra al entrar el jugador 2
- La linterna y la luz suave de cada uno en lugares oscuros
- Zafarse de un agarre con el cartel del juego
- Lista de piezas original, y la pregunta antes de tirar algo
- El maletín del jugador 2 desde la primera vez en cualquier consola, sin que el jugador 1 abra antes el suyo
- Ada sin una segunda pistola en la cadera mientras tiene una en la mano
- Objetos y armas nuevas para los dos, enemigos más resistentes, ayuda para apuntar para el jugador 2, levantarse solo, frenar el juego con cualquiera de los dos controles
- El parlante del segundo control
- Media vuelta, volver después de caerse del mapa, y que lo que lleva quede guardado en cada partida

**Sin confirmar, sin medir o todavía no está:** el prólogo, del capítulo 3 en adelante, jefes, sesiones largas, Separate Ways y The Mercenaries; escaleras, cofres y zafarse de un agarre con el jugador 2; los cuadros por segundo en una PS5 común; apuntar moviendo el control para el jugador 2; dividir la pantalla en arriba y abajo.

La lista completa, con las pruebas que cuidan cada cosa, está en [docs/confirmed.md](docs/confirmed.md) (en inglés).

## Requisitos

| | |
|---|---|
| **Consola** | Una PS5 que ya pueda ejecutar payloads ELF. Probado en una PS5 Pro con firmware 14.23, y alguien avisó que anda en la 10.20 |
| **Juego** | El remake de Resident Evil 4 para PS5, en la versión soportada: la de **176506 tipos**. `PPSA07411` (América) es la probada. `PPSA07412` (Europa) se acepta si es la misma versión, algo que todavía nadie confirmó |
| **Controles** | Dos, cada uno con un usuario distinto (puede ser un invitado) |

Antes de escribir nada comprueba la versión, leyendo solo datos, y con cualquier otra termina sin tocar el juego. ¿La tuya es otra? [Mandá su informe](../../issues/new?template=2-game-version.yml): dice lo que hace falta para agregarla.

> [!CAUTION]
> No saques la comprobación de versión: leer el código de una copia cifrada puede colgar toda la consola.

## Cómo empezar

1. **Bajá** `re4coop.elf` de [Releases](../../releases), o [compilalo](docs/building.md).
2. **Abrí el juego** con los dos controles prendidos y quedate en el menú principal. Con la 0.1.0-alpha en una PS5 Pro, antes apagá **High Frame Rate** en sus opciones gráficas, porque si no el juego se cierra cuando entra el jugador 2 ([#1](../../issues/1)). Desde la 0.1.1-alpha puede quedar como esté.
3. **Mandá `re4coop.elf`** a tu cargador de ELF, normalmente en el puerto 9021:
   ```sh
   nc -w 3 <ip-de-la-consola> 9021 < re4coop.elf
   ```
4. **Esperá el aviso "Co-op 0.1.1 alpha is ready"** y cargá una partida que no te importe perder. El número después de `re4coop` en cada aviso es la versión de prueba (build) que está corriendo.
5. **El jugador 2 entra** manteniendo el **panel táctil** y apretando **Options** en el segundo control.

Los pasos 2 a 5 se repiten cada vez que se abre el juego. Mientras hay dos jugadores se apaga el trazado de rayos, porque dos cámaras no lo pueden usar a la vez. En una PS5 Pro, High Frame Rate sigue prendido, sin el escalador de la consola (PSSR), que solo sirve con la pantalla entera. Los dos vuelven a como estaban cuando se va el jugador 2.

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
| Frenar el juego | Cualquiera | **Options** |

En el maletín del jugador 2:

| Botones | |
|---|---|
| **X** | Lo que se puede hacer con el objeto: usar, equipar, cruceta, fabricar, piezas, examinar, dar, tirar |
| **Cuadrado** | Moverlo. Si se suelta sobre otro, los combina, los junta o los intercambia. Las balas sobre su arma la cargan, y una pieza se coloca |
| **L1 / R1** | Girar lo que se mueve |
| **L3** | Ordenar todo |
| **Círculo** | Volver o cerrar |

Para compartir balas, hierbas, materiales o granadas, cualquiera de los dos abre su maletín, elige el objeto y después **Dar a...**, con el nombre del otro. Con **izquierda / derecha** en la cruceta se cambia cuántas.

## Menú del co-op

Se abre manteniendo **L3 + R3** un segundo, en cualquiera de los dos controles. Con **L1 / R1** se cambia de página y con **Círculo** se cierra. El juego sigue mientras tanto.

| Página | Opción | Al principio |
|---|---|---|
| **Jugar** | Entra o sale el jugador 2; traer al jugador 2 con el 1 | |
| | **Fuego amigo:** los disparos y golpes de un jugador también lastiman al otro | No |
| | **Lo que se junta:** cada uno lo suyo, o lo que junta uno también lo recibe el otro | Cada uno lo suyo |
| | **Armas nuevas para los dos:** lo que el jugador 1 encuentra, compra o mejora también es para el 2, en el momento. Un maletín más grande, también | Sí |
| | **Enemigos con dos jugadores:** normales, más resistentes o el doble de resistentes | Normales |
| | **Levantarse solo:** después de 30 o 60 segundos caído, o nunca | 30 s |
| **Jugador 2** | **Aspecto:** igual al jugador 1, o un personaje cargado en esa parte del juego | Igual al 1 |
| | **Balas infinitas:** no, para el jugador 2 o para los dos | No |
| | **Daño que recibe:** normal, la mitad o nada | Normal |
| | **Copiar el maletín del jugador 1:** todo lo que lleva ahora | |
| | **Provisiones para los dos:** materiales, balas, hierbas y piezas, lo que entre. Lo que recibe el jugador 1 queda guardado en la partida | |
| | **Entrar automáticamente** al cargar una partida | No |
| **Controles** | Velocidad de cámara, velocidad al apuntar, invertir eje vertical | 100 %, 100 %, no |
| | **Ayuda para apuntar:** lleva la mira del jugador 2 a un enemigo cercano cuando empieza a apuntar, y puede seguirlo. El stick siempre manda | Igual al jugador 1 |
| | Vibración, efecto de los gatillos y parlante del segundo control | Sí |
| | Valores de fábrica | |
| **Ayuda** | Los botones del jugador 2 | |
| **Informe** | Marcar este momento, dónde está el informe y a dónde mandarlo, versión | |
| | **Mensajes de debug:** los avisos del mod arriba de la pantalla. Los problemas se muestran siempre | Sí |

## Cómo reportar un problema

1. ¿Viste algo mal? Abrí el menú del co-op, página **Informe**, y elegí **Marcar este momento**. El informe va a decir qué estaba pasando justo ahí. Se puede marcar todas las veces que haga falta.
2. Cerrá el juego y copiá `/data/re4core/re4coop.txt` de la consola, por FTP.
3. [Abrí un issue](../../issues/new/choose) y arrastrá ahí el archivo, con lo que viste, en qué capítulo y qué estaba haciendo cada uno. Una foto o un video ayudan mucho. Se puede escribir en español.

| Archivo, en `/data/re4core/` | Qué es |
|---|---|
| `re4coop.txt` | La última sesión, o la que está abierta. **Es el que hay que mandar** |
| `re4coop_crash.txt` | La última sesión que terminó con el juego cerrándose solo. Aparece la próxima vez que se manda el archivo, y las sesiones siguientes no lo pisan |
| `re4coop_prev.txt` | La sesión anterior a la última |

El informe no tiene nombres, cuentas ni direcciones de red. Si algo de lo nuevo te anduvo bien, contalo también: así pasa a la lista de lo que anda.

## Si algo falla

| Mensaje | Qué hacer |
|---|---|
| *RE4 is not open* | Abrí el juego, esperá el menú principal y mandá el archivo de nuevo |
| *the game that is open (...) is not Resident Evil 4* | Cerralo y abrí RE4 |
| *this version of RE4 is not supported yet* | No es la [versión soportada](#requisitos). [Mandá su informe](../../issues/new?template=2-game-version.yml) |
| *this is the right version of RE4, but not the supported executable* | Los números coinciden pero el ejecutable es otro. Mandá el informe también |
| *the core is already loaded* | Cerrá el juego, abrilo de nuevo y mandá el archivo una sola vez |
| *the last session ended in a crash* | Sigue como siempre. [Abrí un issue](../../issues/new?template=1-problem.yml) con `/data/re4core/re4coop_crash.txt` |
| *... is left out this time: the game closed ...* | La última vez el juego se cerró usando esa parte, así que esta vez va sin ella, y la próxima se intenta de nuevo. Si se repite, abrí un issue |
| *No hay un segundo control* | Prendelo y entrá con otro usuario o un invitado. Los del PlayStation VR2 no cuentan |
| *El jugador 2 no pudo entrar* | Avancen un poco y prueben de nuevo |
| *Apaguen el trazado de rayos en las opciones del juego* | Háganlo en las opciones gráficas y entren de nuevo |

Si hay más de dos controles prendidos, el jugador 2 es quien aprieta **panel táctil + Options**. Si algo queda trabado, el jugador 2 puede salir y volver a entrar. Para empezar de cero, borrá `/data/re4core/data` con el juego cerrado: ahí están las opciones y lo que lleva el jugador 2, nunca tus partidas.

## Licencia

[GPL-3.0](LICENSE). Proyecto de fans, sin relación con Capcom ni con Sony Interactive Entertainment. No incluye archivos del juego. Las capturas pertenecen a sus dueños. Usalo bajo tu propia responsabilidad.
