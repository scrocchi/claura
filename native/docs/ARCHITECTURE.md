# Arquitectura y ciclo de vida

La versión original de Claura arranca desde hooks de Claude Code. Conserva ficheros de sesión y PID, serializa las operaciones del reproductor con un directorio de bloqueo y usa afplay. Su monitor de actividad puede expirar sesiones sin eventos. El bootstrap detecta la instalación anterior y evita duplicarla. La edición local mantiene esa ruta para MP3. La [guía anterior](MIGRATION.md) se refiere al prototipo de shell.

## Límites entre componentes

La aplicación independiente y cualquier anfitrión que lo incruste usan el mismo `StudioView`. `ClauraClient` incluye WebKit y `ClauraTransport`. Solo el ejecutable `claura-engine` enlaza el sintetizador en producción. La interfaz local usa un puente de mensajes limitado a una petición de Studio por proceso. No se abre ningún puerto TCP. El anfitrión envía cambios de actividad por datagramas y arranca el proceso auxiliar si no hay receptor. El motor mantiene su propio reloj y ciclo de vida. Los adaptadores Cursor, Claude y JSON convierten eventos al mismo vocabulario. `ClauraScan` y el vigilante `claura watch` detectan las terminales de cualquier aplicación sin cooperación del anfitrión. Consulta el [contrato para integradores](STANDALONE.md).

## Responsabilidades

1. El editor mediante la CLI y el menú de shell validan el JSON y reemplazan el archivo de forma atómica. El editor agrupa cambios durante 90 ms. El menú admite cambios sin abrir un dispositivo. Ante un error de lectura, el motor conserva el último valor válido o permanece en silencio en el arranque.
2. `SonicEvent` separa el origen del evento de la composición. El vigilante usa `tty-<dispositivo>-<pid líder>` y añade la aplicación anfitriona. El hook usa ese mismo identificador si corre dentro de una terminal, CLAURA_SURFACE_ID si está definido, y en su defecto el identificador de sesión. El mensaje contiene solo identificación, tipo y PID opcional. La escucha puede adjuntar una configuración validada. No viajan prompts, texto de terminal ni argumentos de herramientas.
3. `AudioHub` intenta enviar un datagrama al dueño. Si no existe, el proceso de audio toma un bloqueo exclusivo sobre el directorio privado del usuario y abre `/private/tmp/claura-<uid>/audio.sock`. El bloqueo vive con el descriptor. Se rechazan directorios ajenos o accesibles por otros usuarios. El socket es local y comparte la confianza del usuario del sistema. Se procesan hasta 64 datagramas de menos de 8192 bytes por ciclo de 100 ms. Los datagramas pueden perderse bajo saturación.
4. `SessionRouter` distribuye hasta 256 sesiones entre una mezcla común y las mezclas individuales. Al editar, silenciar o restablecer un perfil, transfiere el estado del agente sin emitir un fin de turno. `SessionMixer` procesa cada grupo. Aplica máximos por parámetro y une las firmas de actividad. El nivel maestro limita el nivel relativo de cada sesión y la ganancia se reparte entre los grupos audibles. La firma selecciona uno de seis acentos con posición lateral. Dos sesiones pueden compartir acento. Una sesión en solo silencia las demás. Las terminales sin perfil propio heredan el de su aplicación (`app:<id>`). Los bucles de naturaleza grabada se reproducen sobre cada fuente audible.
5. `AudioGraph` conecta un AVAudioSourceNode estéreo por grupo audible al mezclador de un único AVAudioEngine. Cada fuente tiene su propio RenderCore y se retira tras su fundido. El actor comprueba el formato y el estado del grafo en cada ciclo y reintenta después de fallos. La recuperación de dispositivo o de suspensión puede reconstruir la escena desde su semilla. Se libera el grafo tras el fundido. La CLI espera mientras quedan sesiones o colas activas.
6. `RenderCore` posee un estado C de tamaño fijo. Una cola circular SPSC de 32 entradas publica parámetros por valor con índices atómicos. El consumidor aplica el estado más reciente. El productor reintenta si la cola está llena. El callback usa los buffers de Core Audio. El control, el JSON, los sockets y el disco quedan fuera del callback. `OfflineRenderer` usa ese mismo núcleo, AVAudioFile y vDSP para medir el pico.

## Eventos

| Fuente | Estado y consecuencia |
| --- | --- |
| SessionStart | start, presencia y entrada según el modo |
| UserPromptSubmit | prompt, activación de la base |
| PreToolUse | reading para lectura y búsqueda, writing para edición, tool para el resto |
| PostToolUse | thinking estimado, un poco más de profundidad |
| SubagentStart y SubagentStop | enriquecimiento acotado mientras haya hijos |
| StopFailure y PostToolUseFailure | error, simplificación breve |
| Stop | complete, resolución breve y liberación |
| AskUserQuestion y elicitation_dialog | input, aviso de pregunta |
| PermissionRequest y permission_prompt | permission, salvo herramientas de pregunta |
| Otras notificaciones | idle, pausa sin aviso |
| SessionEnd | end, retirada de esa sesión |
| Vigilante de terminales | active mientras el agente usa CPU, waiting en reposo y end al cerrarse la terminal |

La lectura resalta el aire, la escritura enriquece el campo y otras herramientas añaden movimiento. Hay un intervalo de 240 ms entre cambios rápidos de herramienta y una retención de 1.5 s frente a un PostToolUse inmediato. El retorno a reposo usa una cola de 0.35 a 1.2 s y los fundidos configurados. El reloj es monotónico. Las terminales vigiladas renuevan presencia y caducan en 9 s. Para otros emisores se comprueba el PID si está disponible y se aplica max_stale a la actividad.

Pensar y terminar una tarea son inferencias. Una notificación puede llegar sin que el agente haya parado. Los hooks aportan las fases cuando existen. La actividad de proceso del vigilante es un indicador binario para agentes sin integración. Tokens, carga y número de herramientas no controlan la ganancia. Los eventos nuevos de otras aplicaciones pueden adaptarse a SonicEvent sin cambiar la síntesis. Quedan fuera de esta edición MIDI y biofeedback.
