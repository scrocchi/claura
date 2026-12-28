# Instalar Claura desde un agente de programación

**Objetivo** · Instala Claura para el usuario actual de macOS, verifica el motor sin reproducir audio y conecta solo el editor solicitado. Puedes entregar al agente esta instrucción junto con el ZIP de distribución.

> Sigue INSTALL_FOR_AGENTS.md. Instala Claura desde el ZIP adjunto y comprueba la instalación sin emitir sonido. Conserva mis ajustes, terminales y hooks. Informa qué instalaste, qué verificaste y qué integración quedó activa.

## 1. Identifica el paquete

Usa `Claura-0.6.0-macOS-arm64.zip` de una fuente de confianza. Si recibiste también el archivo `.zip.sha256`, ejecuta `shasum -a 256 -c Claura-0.6.0-macOS-arm64.zip.sha256` en la carpeta de descarga. Detente si falla. El hash comprueba la integridad frente al valor recibido. La firma ad hoc tampoco certifica al distribuidor.

Extrae el ZIP en una carpeta nueva. Si ya está extraído, ve directamente a la carpeta que contiene **Install.command** y la aplicación. Si solo recibiste el código fuente, pide el ZIP de distribución o, si se solicitó compilar y hay Swift 6 y SDK de macOS, ejecuta `tools/package.sh` desde la raíz de Claura y usa el ZIP de `Dist/`. El directorio `Distribution/` de las fuentes por sí solo carece del ejecutable.

## 2. Instala sin cambiar la sesión del usuario

Ejecuta el bloque desde la carpeta extraída, en el Mac de destino y con la cuenta del usuario. Usa Bash. No requiere acceso de administrador, cambios al perfil del shell ni reiniciar el editor. Si el usuario ya tiene la misma versión y los dos accesos funcionan, el bloque pasa directamente a la verificación.

```bash
set -euo pipefail
test "$(uname -s)" = Darwin
test "$(uname -m)" = arm64 || test "$(sysctl -n hw.optional.arm64)" = 1
version=$(sw_vers -productVersion)
test "${version%%.*}" -ge 14
test -x ./Install.command
test -d ./Claura.app
codesign --verify --deep --strict ./Claura.app

app="$HOME/Applications/Claura.app"
cli="$HOME/.local/bin/claura"
engine="$HOME/.local/bin/claura-engine"
if ! { test -x "$cli" && test -x "$engine" &&
       test "$cli" -ef "$app/Contents/Resources/claura" &&
       test "$engine" -ef "$app/Contents/MacOS/claura-engine" &&
       cmp -s ./Claura.app/Contents/_CodeSignature/CodeResources "$app/Contents/_CodeSignature/CodeResources" &&
       cmp -s ./Claura.app/Contents/MacOS/Claura "$app/Contents/MacOS/Claura" &&
       codesign --verify --deep --strict "$app"; }; then
    ./Install.command
fi
codesign --verify --deep --strict "$app"
test -x "$cli"
test -x "$engine"
"$cli" list-presets
```

Deben aparecer cinco nombres en este orden, `earth`, `water`, `air`, `fire` y `space`. Ante un conflicto de nombre o enlace, informa la ruta y conserva los archivos existentes. Si macOS bloquea la instalación, solicita una distribución notarizada. No retires la cuarentena ni desactives Gatekeeper. Si hay una actualización, registra la ruta de respaldo que imprime el instalador.

## 3. Comprueba el motor sin tocar la mezcla real

Ejecuta este bloque en una terminal local. Los datos temporales y el socket aislado evitan que la prueba modifique la sesión de audio del usuario.

```bash
(
    set -euo pipefail
    tmp=$(mktemp -d /private/tmp/claura-check.XXXXXX)
    trap 'rm -rf "$tmp"' EXIT
    export CLAURA_DATA="$tmp/data" CLAURA_SOCKET_DIR="$tmp/ipc"
    cli="$HOME/.local/bin/claura"
    "$cli" status > "$tmp/status.json"
    test "$(plutil -extract config.preset raw "$tmp/status.json")" = earth
    "$cli" render --preset earth --duration 2 --output "$tmp/test.wav"
    test -s "$tmp/test.wav"
    afinfo "$tmp/test.wav"
)
```

Espera código de salida cero y un WAV válido de unos dos segundos. Esto comprueba el render offline. La prueba de escucha es independiente y reproduce audio. Si el usuario la solicitó, abre `~/.local/bin/claura` y usa **Escuchar**. Evita `stop`, `off` o `mute` como limpieza de pruebas porque afectan a las demás sesiones.

## 4. Conecta el agente elegido

Usa una sola vía por sesión. La instalación básica no registra hooks.

| Entorno | Acción | Alcance |
| --- | --- | --- |
| Cursor | `~/.local/bin/claura connect cursor` | Añade reglas al archivo de usuario `~/.cursor/hooks.json`. Comprueba que se conservaron las demás reglas. |
| Codex en terminal | `~/.local/bin/claura run -- codex` | Inicia otra sesión interactiva. Úsalo en el próximo arranque, fuera del agente actual. |
| Claude Code | `~/.local/bin/claura run -- claude` | Sigue el proceso. Si ya hay plugin de Claura, conserva esa integración y omite el envoltorio. |
| Orca o cualquier terminal | `~/.local/bin/claura run -- npm test` | Ejemplo para una tarea de proyecto. Sustituye `npm test` por el comando autorizado. |
| Editor con eventos propios | `~/.local/bin/claura hook generic` | Acepta un objeto JSON por ejecución a través de stdin. |

El modo `run` conserva argumentos y código de salida. Detecta inicio y resultado del proceso, incluidas sus esperas. No identifica fases internas. Para Claude Code con hooks propios, el adaptador `"$HOME/.local/bin/claura-engine" hook claude` acepta eventos de Claude por stdin. Solo Cursor dispone de `connect` automático en esta versión.

### Eventos de una integración personalizada

Este ejemplo genera audio si está activado. Usa un ID opaco distinto por sesión. Reutilízalo durante todos sus turnos. Envía solo el evento y el ID, sin prompts, rutas, secretos ni contenido de archivos.

```bash
cli="$HOME/.local/bin/claura"
"$cli" emit start tarea-42
"$cli" emit planning tarea-42
printf '%s\n' '{"kind":"writing","id":"tarea-42"}' | "$cli" hook generic
"$cli" emit complete tarea-42
"$cli" emit end tarea-42
```

Emite `complete` al terminar un turno, `error` si falla y `end` al cerrar la sesión, también si se cancela. Otros eventos admitidos son `prompt`, `thinking`, `reading`, `tool`, `subagentStart`, `subagentStop` e `idle`. Sin PID, renueva la actividad antes de que transcurra `max_stale` (75 segundos por defecto). Para los ID usa hasta 128 caracteres ASCII entre letras, números, punto, guion, guion bajo y dos puntos.

### Verifica las sesiones conectadas

Ejecuta `claura sessions` para obtener el inventario local. Los títulos pueden contener información privada. Informa solo del número de sesiones salvo que el usuario solicite detalles. Las terminales se identifican como `tty-<dispositivo>-<pid líder>`. Los hosts que envían eventos propios deben mantener un ID estable. Una lista vacía es válida si no hay sesiones detectables.

`printf '%s\n' '{"op":"status","session":"tarea-42"}' | claura studio` consulta la mezcla de una sesión sin crear un perfil. Los campos `custom`, `sessionMuted` y `master.muted` distinguen personalización, silencio local y silencio global. Conserva los ajustes del usuario al instalar.

### Avisos de actividad

Envía `input` ante una pregunta explícita y `permission` cuando deba autorizarse una acción. No deduzcas estas categorías de pausas, del texto del agente ni del consumo de recursos. Una pregunta de la herramienta AskUserQuestion se clasifica como `input` aunque la plataforma la comunique por PermissionRequest. Usa `complete` al finalizar el turno. No lo envíes para señalar esperas.

En la integración genérica puedes usar `claura emit input tarea-42` o `claura emit permission tarea-42`. Usa el ID de la sesión actual. Cada evento tiene su par de parámetros, `stopVoice/stopLevel`, `inputVoice/inputLevel` y `permissionVoice/permissionLevel`. Respeta la configuración existente durante la instalación.

## 5. Entrega y retirada

Informa la versión instalada, el resultado de la verificación, la ruta del respaldo si existe y qué editor quedó conectado. Distingue entre haber escrito los hooks y haber observado eventos de una sesión real. Para abrir el mezclador, indica al usuario `~/.local/bin/claura`.

Para desconectar solo Cursor, ejecuta `~/.local/bin/claura disconnect cursor`. Si el usuario solicita desinstalar, cierra Claura y ejecuta `./Uninstall.command` desde el paquete extraído. Conserva ajustes, pistas, escenas y respaldos. Retira por separado solo los hooks manuales que hayas añadido. No restaures un archivo completo de hooks sobre cambios posteriores del usuario.
