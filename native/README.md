# CLAURA — Generative Sonic Environments

Un ambiente procedural que responde al trabajo de los agentes en macOS. El motor funciona localmente y respeta el volumen del sistema. Las frecuencias y sus asociaciones son decisiones artísticas.

Esta edición local de [Claura de scrocchi](https://github.com/scrocchi/claura) parte de `c1622d73d1a3478dd9956497470b209b41d14b9e`. Conserva la [licencia MIT](LICENSE), el [README original](docs/UPSTREAM.md), el controlador y el reproductor MP3. La aplicación usa este directorio como paquete Swift local. El plugin puede utilizarse por separado.

## Aplicación independiente para macOS

[Cómo instalar Claura](HOW_TO_INSTALL.md) · [Instalación para agentes](INSTALL_FOR_AGENTS.md) · [Integraciones y distribución](docs/STANDALONE.md)

Abre `Install.command` en la distribución y después `~/.local/bin/claura`. El motor acompaña cualquier comando con `claura run -- comando`. Cursor se conecta opcionalmente con `claura connect cursor`. Para otras aplicaciones se incluyen eventos JSON y un cliente Swift. Los cambios del mezclador, la CLI y la síntesis se distribuyen con Claura.

## Mezcla por sesión

En **Sesiones**, elige **Todas las sesiones** para ajustar los valores compartidos o selecciona una sola terminal. El listado se actualiza mientras el editor está visible. Muestra el espacio de trabajo, la actividad, el origen de la mezcla y una **M** para el silencio individual. La primera edición de sonido guarda una copia de la mezcla bajo el ID de la sesión. Puedes personalizar ambiente, modo, frecuencia, ensamble, texturas y avisos.

El nivel de sesión al 100 % conserva el volumen general antes de repartir la ganancia entre mezclas activas. **Silenciar sesión** conserva los demás ajustes. **Usar ajustes globales** elimina el perfil individual. El interruptor de activación y **Silenciar todo** siempre actúan sobre el conjunto. Consulta el inventario con `claura sessions`.

## En cualquier terminal

Claura detecta las terminales abiertas en cualquier aplicación (Terminal, iTerm2, Ghostty, VS Code, Warp, tmux o SSH) leyendo la tabla de procesos del kernel. Cada fila del sidebar muestra el proyecto, el agente y la rama, con botones **M** (silencio) y **S** (solo). Junto al nombre de cada aplicación eliges cuándo suenan sus terminales: con un agente, con cualquier comando o nunca. Activa el seguimiento en segundo plano con `claura connect terminals`. La sección **Naturaleza grabada** añade pájaros, lluvia, olas, fogata y viento con volumen propio.

El mezclador permite elegir el ambiente común o el de una terminal. Los cambios se guardan automáticamente. El botón de escucha sustituye temporalmente la mezcla generativa durante 24 segundos. Pulsa Detener para finalizarla antes. Elige un nombre y guarda para conservar los parámetros y la semilla. Para recuperarlos, selecciona la escena y pulsa cargar.

| Ambiente | Hz | Carácter |
| --- | ---: | --- |
| Earth | 136.10 | Base cálida, poco movimiento, evolución lenta |
| Water | 210.42 | Desplazamiento lateral y granos suaves |
| Air | 272.20 | Campo abierto, texturas altas y pocos graves |
| Fire | 126.22 | Armónicos más móviles y partículas frecuentes |
| Space | 68.05 | Fondo grave, reflexiones largas y pausas amplias |

Una instalación nueva comienza en Earth, volumen 15 y modo adaptativo. El modo adaptativo reduce la ganancia al 25 % durante las pausas. El continuo conserva la intensidad mientras haya sesión y el reactivo se desvanece al dejar de trabajar. Las terminales automáticas destacan parciales dentro de un mismo ambiente. Los modos se aplican a la síntesis. Las pistas MP3 y los sonidos individuales siguen la actividad.

## Ensamble y naturaleza

En **Agent Work Sound**, elige el motor generativo y abre **Ensamble y naturaleza**. Las terminales en Automático comparten la mezcla hasta que personalices una sesión. Los paneles silenciados o con sonido individual quedan fuera del ensamble. Cada elemento trae su propia combinación de canales. Guarda una escena antes de cambiar de elemento si quieres recuperar la mezcla exacta. Una configuración antigua sin canales hereda los del elemento seleccionado.

| Canal | Timbres | Qué resalta |
| --- | --- | --- |
| Cuerdas | Violonchelo o violín | Planificación y edición |
| Vientos | Flauta o clarinete | Lectura y búsqueda |
| Metales | Trompa o fliscorno | Ejecución de herramientas |
| Sintetizadores | Colchón cálido o cristal | Planificación y trabajo en paralelo |
| Lluvia, olas y viento | Tres texturas independientes | Cambios lentos en el entorno |

Pulsa el nombre del canal para ajustar brillo, crecimiento, posición estéreo, reacción al agente y, para instrumentos, octava. Una reacción de 0 mantiene la expresión del canal independiente de la fase de trabajo. El control de silencio conserva el nivel elegido. Los presets cargan sus propios instrumentos y conservan la preferencia de aviso.

## Avisos del agente

En **Generativo → Avisos**, asigna timbre y volumen a cada evento. El nivel cero silencia una fila. Las escenas anteriores conservan su aviso de cierre. La mezcla MP3 mantiene su funcionamiento anterior.

| Evento | Parámetros | Timbre inicial | Escucha |
| --- | --- | --- | --- |
| Fin de turno | `stopVoice`, `stopLevel` | `bells` | `claura audition complete` |
| Pregunta | `inputVoice`, `inputLevel` | `droplets` | `claura audition input` |
| Permiso | `permissionVoice`, `permissionLevel` | `bronze` | `claura audition permission` |

Puedes asignar también `wood`, `bloom`, `chime`, `harp` y `halo`. Ejemplo de configuración individual, `claura set permissionVoice wood`. Para exportar una muestra aislada, usa `claura render-cue bells --output bells.wav`. El render utiliza la afinación elegida y niveles de demostración.

La integración clasifica preguntas explícitas y solicitudes de autorización. Los estados genéricos de espera quedan en silencio. Un proceso lanzado con `claura run` solo informa del resultado al salir. El monitor espera 600 ms antes de confirmar que terminó la actividad de un panel. Las peticiones de atención cancelan esa resolución pendiente.

```text
/claura:menu mix strings voice violin
/claura:menu mix winds voice clarinet
/claura:menu mix brass level 18
/claura:menu mix synth response 75
/claura:menu mix rain level 20
/claura:menu mix ocean level 36
/claura:menu mix wind pan -30
/claura:menu set stopVoice harp
/claura:menu set stopLevel 24
/claura:menu save brisa
```

Los controles level, color, swell y response van de 0 a 100. Pan admite de -100 a 100. Octave permite -1, 0 y 1 para instrumentos. Muted acepta true y false. Los timbres son cello, violin, flute, clarinet, horn, flugelhorn, pad y glass. Los tres avisos admiten los mismos ocho timbres.

## Plugin opcional de Claude Code

macOS 14 o posterior, Bash, jq y Claude Code para los hooks. El emisor Perl de macOS permite enviar eventos a un motor ya abierto. Para iniciar el motor o exportar WAV hace falta instalar la CLI nativa. Los hooks ejecutados dentro de una terminal comparten el identificador de esa terminal, así que no duplican la sesión que ya detecta Claura.

Desde esta carpeta, con el plugin original desactivado para evitar hooks duplicados, registra la copia local una sola vez.

```sh
claude plugin marketplace add . --scope local
claude plugin install claura@claura-local --scope local
```

Inicia una sesión nueva de Claude Code para cargar los hooks. El plugin contiene una copia en caché. Tras editarlo, actualiza esa copia antes de probar cambios en Claude Code.

**Paso de compilación separado.** Ejecutar solo cuando se autorice compilar, con Swift 6 y las herramientas de Xcode disponibles. El instalador escribe el ejecutable y su paquete de recursos en `~/.local/bin`. Los hooks nunca compilan.

```sh
cd Packages/macOS/Claura
./tools/install-engine.sh
export PATH="$HOME/.local/bin:$PATH"
```

## Menú y ajustes

```text
/claura:menu status
/claura:menu set engine generative
/claura:menu set preset water
/claura:menu set mode adaptive
/claura:menu set frequency 136.10
/claura:menu set volume 15
/claura:menu set seed 13610
/claura:menu save my-atmosphere
/claura:menu regenerate
/claura:menu load my-atmosphere
/claura:menu preview earth
/claura:menu set engine mp3
/claura:menu set sound birds
/claura:menu mute
/claura:menu off
/claura:menu on
```

Desde Bash usa `bin/claura-cli.sh` con los mismos argumentos después de `menu`. La respuesta JSON incluye el directorio efectivo de datos y las pistas disponibles. `on` reactiva la reproducción y quita el silencio. Una semilla explícita o restaurada se conserva. `regenerate` crea otra y permite que el siguiente grupo de sesiones elija una nueva. Los nombres de escenas aceptan de 1 a 64 letras ASCII, dígitos, guiones y guiones bajos.

- `preset` acepta earth, water, air, fire o space. `mode` acepta adaptive, continuous o reactive.
- `frequency` admite 34–600 Hz y `maxVoices` admite 2–6. La semilla es un entero de 0 a 9007199254740991.
- En escala de 0 a 100 se ajustan volume, warmth, depth, movement, space, complexity, particles, breath, noise (pinkNoise), brownNoise, foundation, field, width, brightness y subbass.
- `breathPeriodSeconds` admite 8–16, `evolutionSeconds` 120–300 y ambos fundidos 0.1–60 segundos. `adaptiveIdleGain` es una fracción de 0 a 1. `schumannModulation` y `limiterEnabled` son booleanos.
- Consulta el [JSON completo de Earth](Sources/ClauraKit/Presets/earth.json). Para editar las relaciones desde Bash usa por ejemplo `bin/claura-cli.sh set harmonics '[0.5,1,1.5,2,3,4]'`.

Las instalaciones nuevas usan `~/Library/Application Support/Claura/`. Si no hay configuración allí se reutiliza `~/.claude/plugins/data/claura-claura-marketplace/`. Se respeta el directorio anterior `claura/` si solo allí existe configuración. `CLAURA_DATA` permite aislar archivos y `CLAUDE_CONFIG_DIR` cambia la raíz de Claude. El socket sigue siendo único por usuario. `config.json` sin campo engine conserva MP3. Los ajustes incompletos heredan el preset indicado. Copia tus pistas a `sounds/<nombre>.mp3`. Las escenas se guardan en `saved/<nombre>.json`.

La procedencia de birds.mp3 está pendiente de confirmación en [SOURCES](docs/SOURCES.md). Se puede utilizar la pista de la instalación original si existe. Esta edición no redistribuye ese archivo. En una instalación independiente sin pistas, añade un MP3 propio antes de seleccionar el reproductor.

## CLI independiente

```sh
claura-engine list-presets
claura-engine play --preset space --seed 13610
claura-engine play --frequency 136.10
claura-engine stop
claura-engine render --preset earth --duration 120 --output earth.wav
```

Para escuchar, usa un comando play y ejecuta stop desde otra terminal. El primer proceso puede quedar en primer plano como dueño del audio. Si ya hay un motor recibe el evento por socket. Play dura como máximo 24 horas, preview dura 24 segundos y stop-preview vuelve a la sesión. Stop termina la mezcla actual. Para mantener el silencio cuando lleguen nuevos eventos, usa off. El render offline requiere un destino WAV nuevo.

## Desinstalación del plugin opcional

Desde esta carpeta, desactiva primero el audio si quieres detener la reproducción. Guarda una copia de tus datos antes de retirar el plugin.

```sh
bin/claura-cli.sh off
claude plugin uninstall claura@claura-local --scope local
claude plugin marketplace remove claura-local --scope local
```

Si instalaste solo la CLI con install-engine.sh, retira únicamente `~/.local/bin/claura-engine` y su recurso `Claura_ClauraKit.bundle` o `Claura_ClauraKit.resources`. Para volver al plugin original, habilítalo en el proyecto y selecciona MP3. Para la distribución de escritorio usa Uninstall.command.

## Detalles técnicos

- [Arquitectura, eventos y ciclo de vida](docs/ARCHITECTURE.md)
- [Síntesis y procesamiento de señal](docs/DSP.md)
- [Mediciones, pruebas y limitaciones](docs/REPORT.md)
- Las demos de referencia se distribuyen por separado.
