# Claura para cualquier editor

El ZIP incluye la aplicación, el motor nativo, los presets, el mezclador, la CLI y los dos scripts de instalación. Requiere macOS 14 o posterior y, para el ZIP arm64, Apple Silicon. Funciona sin Claude Code, Xcode, cuentas ni servicios remotos. Las pistas MP3 las aporta cada usuario.

## Uso

1. Extrae el ZIP. Abre `Install.command`. Instala solo para tu usuario y crea los accesos `~/.local/bin/claura` y `~/.local/bin/claura-engine`. Las versiones anteriores compatibles quedan en `~/Library/Application Support/Claura/Backups`.
2. Abre Claura desde Aplicaciones de tu usuario o ejecuta `~/.local/bin/claura`. Escucha una vista previa de 24 segundos. Elige el modo Reactivo si prefieres silencio entre tareas.
3. Si el comando corto no está disponible, ejecuta `export PATH="$HOME/.local/bin:$PATH"` en la terminal. El instalador deja intacta la configuración del shell.
4. Selecciona una forma de enviar actividad. Evita registrar dos veces el mismo agente. El motor se inicia con el primer evento y se retira cuando terminan las sesiones y los fundidos. La ventana se puede cerrar mientras los agentes trabajan.

Esta edición es una prueba con firma ad hoc. Gatekeeper puede bloquear descargas sin notarizar. Para distribución pública se requiere una compilación firmada con Developer ID y notarizada. La comprobación local de firma valida integridad, sin certificar al distribuidor.

### Terminal, Orca, Codex y tareas de otros editores

Configura el comando de la tarea o ejecútalo en la terminal integrada.

```sh
claura run -- sleep 20
claura run -- codex
claura run -- npm test
```

El comando se ejecuta en primer plano. Conserva argumentos, entrada, salida y código de retorno. Cada ejecución crea una sesión. Para un agente interactivo cubre toda la vida del proceso, incluidas las pausas mientras espera instrucciones. Los cambios de fase requieren hooks del editor. No hay detección automática específica para Orca ni lectura de pantallas.

### Cursor

```sh
claura connect cursor
claura disconnect cursor
```

Usa el primer comando para activar los [hooks de Cursor](https://cursor.com/docs/agent/hooks) y el segundo para retirarlos. Se modifica solo la configuración de usuario `~/.cursor/hooks.json` de versión 1. Si ya existe se conserva una copia inicial `hooks.json.before-claura`. Se rechazan JSON inválido y archivos enlazados. La aplicación debe admitir los eventos registrados. El adaptador lee el tipo de evento, el nombre de herramienta, el resultado y un identificador para asociar la sesión. Solo envía el tipo normalizado y una huella de sesión local. Los hooks no necesitan permisos para enviar contenido fuera del Mac. Los eventos sin identificación se ignoran.

### Claude Code

Puedes mantener el plugin incluido en el código fuente con el menú `/claura:menu`. Para configuraciones propias, registra `"$HOME/.local/bin/claura-engine" hook claude` como comando de los hooks de sesión, envío de petición, herramienta y finalización que admita tu versión. Selecciona una sola vía por agente.

### Cualquier host con hooks

Una ejecución por evento. Usa el mismo identificador para toda la sesión y uno diferente por agente. Se admiten letras ASCII, dígitos, punto, guion, guion bajo y dos puntos, hasta 128 bytes. Se normaliza a minúsculas. Evita datos personales y rutas.

```sh
claura emit start task-7
claura emit planning task-7
printf '%s\n' '{"kind":"writing","id":"task-7"}' | claura hook generic
claura emit complete task-7
claura emit end task-7
```

Los eventos son `start prompt planning thinking reading writing tool subagentStart subagentStop input permission complete idle error end`. Envía `complete` al concluir un turno y `end` al cerrar. Si no hay PID, renueva la actividad antes de `max_stale` (75 s por defecto) en tareas largas. El adaptador genérico descarta parámetros extra y rechaza órdenes administrativas. No requiere un servidor HTTP.

### Mezcla desde scripts

```sh
claura on
claura set engine generative
claura preset water
claura set mode reactive
claura set frequency 136.10
claura mix strings voice violin
claura mix ocean level 26
claura set stopVoice harp
claura save brisa
claura load brisa
claura status
claura off
```

La CLI responde en JSON a las operaciones de ajuste. El motor vuelve a leer el archivo al recibir cambios. `claura studio` procesa una única solicitud JSON por stdin. `{"op":"status"}` devuelve configuración, escenas, referencias, pistas y familias. Para editar varios parámetros en un paso envía `{"op":"update","config":...}` con la configuración completa obtenida de status. La última escritura válida prevalece.

## Sesiones y perfiles

### Terminales de cualquier aplicación

Claura detecta por sí mismo las terminales abiertas en cualquier programa: Terminal, iTerm2, Ghostty, VS Code, Warp, tmux o SSH. Lee solo la tabla de procesos del kernel. Agrupa los procesos por pseudoterminal y sube por los procesos padre hasta la aplicación que la contiene. Reconoce el agente en primer plano (Claude Code, Codex, Gemini, Aider, OpenCode y otros) y el proyecto y la rama git del directorio de trabajo. No lee la pantalla ni necesita la cooperación del programa anfitrión. Dentro de Documentos, Escritorio, Descargas, iCloud o discos externos, Claura no lee archivos: muestra el nombre de la carpeta sin la rama, para que macOS no pida permiso. Para ver también la rama allí, añade `"protectedFolders": true` a `terminals.json` y concede el acceso cuando macOS lo pida.

```sh
claura terminals                 # lo que detecta ahora, en JSON
claura connect terminals         # sigue las terminales en segundo plano (LaunchAgent)
claura disconnect terminals
claura follow com.googlecode.iterm2 commands   # agents | commands | off por aplicación
claura follow default agents
```

`claura watch` revisa las terminales cada 2 segundos. Una terminal suena mientras su agente usa CPU y vuelve al reposo unos segundos después. Con `commands` vale cualquier orden en primer plano, y con `off` se ignora la aplicación. Las reglas se guardan en `terminals.json`, y el Studio las muestra junto al nombre de cada aplicación. Los hooks de Claude Code y Cursor ejecutados en una terminal usan el mismo identificador (`tty-<dispositivo>-<pid líder>`). Así una terminal con hooks es una única sesión, con el detalle de fases de los hooks.

`claura sessions` combina esas terminales con los eventos vigentes del motor. Cada fila muestra el proyecto, el agente y la rama. La lista se actualiza cada 2,5 segundos con el editor visible.

El motor publica ID y fase en un archivo temporal privado, junto con su PID. Los títulos de terminal y espacio de trabajo solo se añaden al consultar la lista. Los perfiles persisten en `sessions/s-<id>.json` dentro de la carpeta de datos. Un ID nuevo empieza con los ajustes globales. Los clientes que reutilicen un ID recuperan su perfil. Las siguientes solicitudes editan solo `tarea-42`.

```sh
printf '%s\n' '{"op":"preset","session":"tarea-42","name":"water"}' | claura studio
printf '%s\n' '{"op":"muteSession","session":"tarea-42","muted":true}' | claura studio
printf '%s\n' '{"op":"resetSession","session":"tarea-42"}' | claura studio
```

La sesión hereda activación, silencio general y motor. El nivel individual multiplica el volumen general. Las sesiones sin perfil comparten una fuente y cada mezcla personalizada audible añade una fuente al mismo mezclador de AVAudioEngine. El motor divide la ganancia entre grupos audibles. La escucha previa sustituye temporalmente la mezcla. Un cambio de perfil conserva la fase de trabajo del agente y evita un aviso de fin espurio.

En el sidebar, cada sesión tiene botones **M** (silencio) y **S** (solo). El solo deja audible una única sesión e ignora su silencio. Al pulsar el nombre de una aplicación se edita el sonido que heredan todas sus terminales sin perfil propio (perfil `app:<id>`). La sección **Naturaleza grabada** añade pájaros, lluvia, olas, fogata y viento con volumen propio, en la mezcla global, en una aplicación o en una sesión. El visualizador dibuja en un color cada fuente audible y en blanco su suma, con los parciales en un eje logarítmico. El reproductor MP3 independiente conserva una sola pista compartida.

## Mantenimiento

Para desinstalar, apaga el sonido con `claura off`, cierra la aplicación y abre `Uninstall.command`. Retira los hooks de Cursor de Claura y sus accesos directos, y mueve la aplicación a la Papelera. Conserva la biblioteca y copias previas. El plugin opcional de Claude Code tiene su propio proceso de desinstalación.

El proyecto SwiftPM es autocontenido. Desde esta carpeta de proyecto, con Swift 6 y SDK de macOS:

```sh
swift test -c release
tools/package.sh
python3 tools/test_distribution.py
tools/test_studio.sh
```

El empaquetado usa la arquitectura del equipo y produce ZIP y SHA-256 en `Dist/`. Una identidad explícita en `CLAURA_SIGN_IDENTITY` activa la firma con hardened runtime y sello de tiempo. La notarización es un paso de publicación separado. Ningún script sube el paquete.

Una aplicación anfitriona puede enlazar ClauraClient para incrustar el Studio. Para probar la interfaz, copia los cuatro archivos de `Studio/` a `~/Library/Application Support/Claura/Studio/` y vuelve a abrir el editor. La carpeta local tiene prioridad sobre el contenido firmado. Usa solo archivos de confianza y retira esa carpeta para volver a la versión instalada.
