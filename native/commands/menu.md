---
description: Edit Claura environments, MP3 playback, previews and saved seeds
allowed-tools: Bash
argument-hint: [status|on|off|mute|set KEY VALUE|mix FAMILY CONTROL VALUE|regenerate|preview ELEMENT|save NAME|load NAME]
---
Call the executable "${CLAUDE_PLUGIN_ROOT}/bin/claura-cli.sh" with the requested command and each value as a separate quoted literal argument. Use status for empty input. Accept only single tokens of letters, digits, dots, underscores and hyphens. Reject shell syntax. Return the resulting JSON verbatim in a code block.
