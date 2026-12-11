# playwright-cli defaults to Google Chrome, which this setup does not install: point it at
# the system Chromium. OpenCode's shell inherits this; Claude Code gets it from settings.json.
set -gx PLAYWRIGHT_MCP_EXECUTABLE_PATH /usr/bin/chromium
