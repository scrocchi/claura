# Cómo instalar Claura en tu Mac

**Necesitas un Mac con Apple Silicon y macOS 14 o posterior.** En el menú Apple abre **Acerca de esta Mac** para comprobar el chip y la versión. Claura genera el sonido en el equipo. Puedes usarla sin Claude Code, Xcode ni una cuenta, con la terminal que prefieras.

Si un agente de programación va a hacer la instalación, entrégale [la guía para agentes](INSTALL_FOR_AGENTS.md) junto con el ZIP.

## 1. Instala la aplicación

1. Descarga `Claura-0.6.0-macOS-arm64.zip`. El archivo que termina en `-source.zip` contiene el código para desarrolladores.
2. Haz doble clic en el ZIP. Abre la carpeta **Claura** y deja juntos todos sus archivos.
3. Haz doble clic en **Install.command**. Se abrirá Terminal. Espera el mensaje **Claura installed**. La instalación es solo para tu usuario y no requiere `sudo`.
4. Conserva la carpeta extraída. Contiene el desinstalador.

> Esta edición de prueba tiene firma ad hoc y aún no está notarizada por Apple. Si macOS bloquea la instalación, solicita al distribuidor una versión firmada y notarizada. Mantén activas las protecciones del sistema.

## 2. Comprueba que suena

En Finder pulsa **⌘ ⇧ G**, escribe `~/Applications` y abre **Claura**. También puedes abrirla desde Terminal con `~/.local/bin/claura`.

Selecciona **Generativo**, elige **Earth** y pulsa **Escuchar**. La prueba dura 24 segundos. Puedes terminarla antes con **Detener**. Si no oyes nada, comprueba que **Activado** esté marcado, **Silenciar todo** esté desmarcado y **Volumen** sea mayor que cero.

Elige **Reactivo** si quieres silencio entre tareas. **Adaptativo** conserva un fondo suave durante las pausas de una sesión. **Continuo** mantiene el ambiente mientras dure la sesión.

## 3. Vincula tu forma de trabajar

Abrir el mezclador por sí solo no inicia el seguimiento. Elige una de estas opciones por agente para evitar eventos duplicados.

### Terminal, Codex, Claude Code u Orca

Prueba primero esta tarea de 20 segundos desde una terminal, incluida la de tu editor.

```sh
~/.local/bin/claura run -- sleep 20
```

Después, sustituye `sleep 20` por el comando que usas habitualmente. Por ejemplo, si ya tienes Codex instalado, ejecuta `~/.local/bin/claura run -- codex`. Para Claude Code puedes usar `~/.local/bin/claura run -- claude`.

Este método acompaña al proceso hasta que sales de él, incluidas las esperas entre mensajes. En Orca necesitas una terminal integrada o una tarea que permita ejecutar comandos. Para reaccionar a fases como lectura o escritura, el editor debe enviar eventos.

### Cursor

Para que Cursor envíe eventos automáticamente, ejecuta una vez el siguiente comando y abre una conversación nueva.

```sh
~/.local/bin/claura connect cursor
```

Claura añade sus reglas a `~/.cursor/hooks.json` y conserva una copia inicial si el archivo ya existía. Para retirar sus reglas, ejecuta `~/.local/bin/claura disconnect cursor`.

### Ajusta una sesión sin cambiar las demás

Abre **Sesiones** y elige una terminal por su proyecto, agente y rama. Usa los botones **M** y **S** de cada fila para silenciarla o dejarla sola. Usa el motor **Generativo** para mezclar instrumentos y avisos.

- **Todas las sesiones** controla la mezcla compartida y el volumen general.
- El primer cambio de sonido en una sesión crea una mezcla propia. Su nivel es un porcentaje del volumen general.
- **Silenciar sesión** conserva la mezcla. **Usar ajustes globales** elimina la personalización y el silencio de esa sesión.
- **Silenciar todo** y `claura mute` tienen prioridad sobre las sesiones.

Puedes configurar una terminal abierta antes de que trabaje un agente. Las terminales de cualquier aplicación aparecen solas; ejecuta `claura connect terminals` para seguirlas con la ventana cerrada. Al cerrar Claura el sonido se pausa y al abrirla se reanuda. Al actualizar, vuelve a abrir Claura.

## 4. Elige los avisos musicales

En **Generativo → Avisos**, elige un sonido y un volumen para cada situación. Pulsa el botón de prueba de la fila para escucharlo. Un volumen de cero silencia solo ese aviso.

| Evento | Sonido inicial |
| --- | --- |
| El agente termina un turno | Campanas descendentes |
| El agente hace una pregunta | Gotas ascendentes |
| El agente solicita autorización | Campana de bronce |

Las tres filas permiten intercambiar sonidos, elegir láminas de madera o usar los cuatro timbres anteriores. Si actualizas Claura, se conserva el sonido de finalización que ya tenías. Para escuchar las notas nuevas, selecciona **Campanas descendentes** en la primera fila.

Las preguntas y los permisos requieren eventos explícitos. Una pausa en la terminal por sí sola no los identifica.

## 5. Apaga, actualiza o desinstala

- **Apagar el sonido**. Desmarca **Activado** en el mezclador. Vuelve a marcarlo para reactivar la escucha.
- **Actualizar**. Cierra Claura y abre `Install.command` en la carpeta de la nueva versión. Las versiones anteriores compatibles se guardan en `~/Library/Application Support/Claura/Backups/`.
- **Desinstalar**. Cierra Claura y abre `Uninstall.command`. Se retiran los accesos de Terminal y las reglas de Claura en Cursor. La aplicación se mueve a la Papelera. Tus escenas, pistas y ajustes se conservan.

Si Terminal muestra `command not found: claura`, usa la ruta completa `~/.local/bin/claura` como en esta guía. Para comprobar la instalación sin reproducir audio, ejecuta `~/.local/bin/claura list-presets`. Deben aparecer `earth`, `water`, `air`, `fire` y `space`.
